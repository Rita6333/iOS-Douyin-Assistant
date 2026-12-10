#import <Foundation/Foundation.h>
#import <stdio.h>
#import <stdlib.h>
#import "DKShareRuntimeMetadata.h"

static NSUInteger gBusinessGetterCalls;

@protocol DKMetadataFixtureProtocol <NSObject>
- (void)sendFixture:(id)value;
@end

@interface DKMetadataFixtureParent : NSObject
+ (instancetype)sharedFixture;
- (void)inheritedOrdinaryMethod;
@end
@implementation DKMetadataFixtureParent
+ (instancetype)sharedFixture { return [self new]; }
- (void)inheritedOrdinaryMethod {}
@end

@interface DKMetadataFixture : DKMetadataFixtureParent <DKMetadataFixtureProtocol> {
    NSUInteger _hiddenScalar;
}
@property(nonatomic, copy) NSString *ordinaryValue;
@property(nonatomic, readonly) id businessGetter;
- (void)sendFixture:(id)value;
- (BOOL)ordinaryMethod:(NSInteger)value;
@end
@implementation DKMetadataFixture
- (id)businessGetter { gBusinessGetterCalls++; return @"must not read"; }
- (void)sendFixture:(id)value { gBusinessGetterCalls++; }
- (BOOL)ordinaryMethod:(NSInteger)value { return value > 0; }
@end

static void Check(BOOL passed, NSString *message) {
    if (!passed) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}

static BOOL HasEntry(NSArray<NSDictionary *> *pages, NSString *kind, NSString *name) {
    for (NSDictionary *page in pages) {
        if (![page[@"kind"] isEqual:kind]) continue;
        for (NSUInteger index = 0; index < [page[@"row_count"] unsignedIntegerValue]; index++) {
            if ([page[[NSString stringWithFormat:@"entry_%lu_name", (unsigned long)index]] isEqual:name]) return YES;
        }
    }
    return NO;
}

static void CheckPageLimits(NSArray<NSDictionary *> *pages) {
    for (NSDictionary *page in pages) {
        Check(page.count <= 23, @"pages leave a logger field for role");
        Check([page[@"row_count"] unsignedIntegerValue] <= 8, @"metadata pages contain at most eight entries");
        for (id value in page.allValues) if ([value isKindOfClass:NSString.class]) Check([value length] <= 256, @"metadata strings fit logger limit");
    }
}

static NSString *JoinRows(NSArray<NSDictionary *> *pages, NSString *className, NSString *kind, BOOL names) {
    NSMutableString *joined = [NSMutableString string];
    for (NSDictionary *page in pages) {
        if (![page[@"class"] isEqual:className] || ![page[@"kind"] isEqual:kind]) continue;
        for (NSUInteger index = 0; index < [page[@"row_count"] unsignedIntegerValue]; index++) {
            NSString *key = [NSString stringWithFormat:@"entry_%lu_%@", (unsigned long)index, names ? @"name" : @"types"];
            NSString *part = page[key];
            if (!names) part = [part substringFromIndex:NSMaxRange([part rangeOfString:@" "])];
            [joined appendString:part];
        }
    }
    return joined;
}

static void DKMetadataNoop(id self, SEL command) {}

int main(void) {
    @autoreleasepool {
        NSArray *pages = DKShareRuntimeClassMetadata(DKMetadataFixture.class, 3);
        Check(HasEntry(pages, @"instance_methods", @"ordinaryMethod:"), @"unfiltered ordinary methods must be present");
        Check(HasEntry(pages, @"instance_methods", @"inheritedOrdinaryMethod"), @"non-system superclass methods must be present");
        Check(HasEntry(pages, @"class_methods", @"sharedFixture"), @"class factories must be present");
        Check(HasEntry(pages, @"properties", @"ordinaryValue"), @"property declarations must be present");
        Check(HasEntry(pages, @"ivars", @"_hiddenScalar"), @"ivar encodings must be present without reading values");
        Check(HasEntry(pages, @"protocols", @"DKMetadataFixtureProtocol"), @"protocol declarations must be present");
        CheckPageLimits(pages);
        for (NSDictionary *page in pages) {
            Check(![page[@"class"] isEqual:@"NSObject"], @"system superclass methods must be excluded");
        }
        DKMetadataFixture *fixture = [DKMetadataFixture new];
        NSDictionary *object = DKShareRuntimeObjectMetadata(fixture);
        Check([object[@"class"] isEqual:NSStringFromClass(fixture.class)] && !object[@"ordinaryValue"], @"only actual class, never business values");
        NSDictionary *array = DKShareRuntimeObjectMetadata(@[fixture, @1, @"value", @4]);
        Check([array[@"count"] unsignedIntegerValue] == 4 && array[@"element_2_class"] && !array[@"element_3_class"], @"arrays disclose count and first three classes only");
        NSArray<Class> *elementClasses;
        DKShareRuntimeObjectMetadataWithElementClasses(@[fixture, fixture, @1, @"not inspected"], &elementClasses);
        Check(elementClasses.count == 2 && elementClasses[0] == DKMetadataFixture.class && elementClasses[1] == object_getClass(@1), @"array snapshots retain deduplicated element classes, never recipient objects");
        DKShareRuntimeObjectMetadataWithElementClasses(fixture, &elementClasses);
        Check(elementClasses.count == 0, @"ordinary objects have no collection elements");
        Check([DKShareRuntimeObjectMetadata(nil)[@"present"] boolValue] == NO, @"nil object is supported");
        Check(![DKShareRuntimeBlockMetadata(fixture)[@"is_block"] boolValue], @"ordinary objects must never be interpreted as block memory");
        Check(![DKShareRuntimeBlockMetadata(nil)[@"is_block"] boolValue], @"nil callback is supported");
        __block NSUInteger invoked = 0;
        void (^callback)(id, NSError *) = ^(id result, NSError *error) { invoked++; };
        NSDictionary *block = DKShareRuntimeBlockMetadata(callback);
        Check([block[@"is_block"] boolValue] && [block[@"has_signature"] boolValue] && [block[@"signature"] length] > 0, @"real captured block signature must be readable");
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:[block[@"signature"] UTF8String]];
        Check(signature.numberOfArguments == 3 && signature.methodReturnType[0] == 'v', @"block signature includes block and two callback objects");
        void (^globalCallback)(void) = ^{};
        Check([DKShareRuntimeBlockMetadata(globalCallback)[@"has_signature"] boolValue], @"global block descriptors support signature inspection");
        id (^copiedCallback)(void) = [^id(void) { return fixture; } copy];
        Check([DKShareRuntimeBlockMetadata(copiedCallback)[@"has_signature"] boolValue], @"copied object-capturing blocks support copy/dispose descriptor layout");

        NSString *longSuffix = [@"X" stringByPaddingToLength:600 withString:@"X" startingAtIndex:0];
        NSString *longClassName = [@"DKLongMetadataFixture" stringByAppendingString:longSuffix];
        Class longClass = objc_allocateClassPair(DKMetadataFixture.class, longClassName.UTF8String, 0);
        Check(longClass != Nil, @"long runtime fixture can be allocated");
        NSString *longMethodName = [@"ordinary" stringByAppendingString:longSuffix];
        Check(class_addMethod(longClass, NSSelectorFromString(longMethodName), (IMP)DKMetadataNoop, "v@:"), @"long selector can be declared");
        NSString *longPropertyName = [@"property" stringByAppendingString:longSuffix];
        NSString *longType = [NSString stringWithFormat:@"@\"%@\"", longClassName];
        objc_property_attribute_t attributes[] = {{"T", longType.UTF8String}, {"N", ""}};
        Check(class_addProperty(longClass, longPropertyName.UTF8String, attributes, 2), @"long property attributes can be declared");
        for (NSUInteger index = 0; index < 20; index++) {
            NSString *selector = [NSString stringWithFormat:@"fixturePage%02lu", (unsigned long)index];
            Check(class_addMethod(longClass, NSSelectorFromString(selector), (IMP)DKMetadataNoop, "v@:"), @"pagination fixture method can be declared");
        }
        objc_registerClassPair(longClass);
        NSArray *longPages = DKShareRuntimeClassMetadata(longClass, 0);
        CheckPageLimits(longPages);
        NSString *longLabel = longPages[0][@"class"];
        Check([JoinRows(longPages, longLabel, @"instance_methods", YES) containsString:longMethodName], @"long selectors survive pagination without truncation");
        NSUInteger methodPageCount = 0;
        for (NSDictionary *page in longPages) if ([page[@"kind"] isEqual:@"instance_methods"]) methodPageCount++;
        Check(methodPageCount >= 3 && HasEntry(longPages, @"instance_methods", @"fixturePage19"), @"large method declarations span complete eight-entry pages");
        Check([JoinRows(longPages, longLabel, @"properties", YES) isEqual:longPropertyName], @"long property names survive pagination without truncation");
        Check([JoinRows(longPages, longLabel, @"properties", NO) containsString:longType], @"long property attributes survive pagination without truncation");
        Check([JoinRows(longPages, longLabel, @"class_names", YES) isEqual:longClassName], @"full long class name survives bounded logger labels");
        Check(gBusinessGetterCalls == 0 && invoked == 0, @"metadata inspection never calls getters, sends or callbacks");
        puts("Share runtime metadata tests passed");
    }
    return 0;
}
