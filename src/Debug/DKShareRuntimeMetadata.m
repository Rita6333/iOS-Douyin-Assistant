#import "DKShareRuntimeMetadata.h"
#import <dlfcn.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>

static NSString *DKMetadataString(const char *value) {
    return value ? [NSString stringWithUTF8String:value] ?: @"" : @"";
}

static NSString *DKMetadataLabel(NSString *value) {
    if (value.length <= 240) return value;
    // 长类名仍完整出现在 class_names 页；短标签带稳定后缀，避免分页去重碰撞。
    uint64_t hash = UINT64_C(14695981039346656037);
    for (NSUInteger index = 0; index < value.length; index++) {
        hash ^= [value characterAtIndex:index];
        hash *= UINT64_C(1099511628211);
    }
    return [NSString stringWithFormat:@"%@#%016llx", [value substringToIndex:220], (unsigned long long)hash];
}

static NSArray<NSString *> *DKMetadataParts(NSString *value) {
    if (!value.length) return @[@""];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger offset = 0; offset < value.length;) {
        NSRange range = NSMakeRange(offset, MIN((NSUInteger)200, value.length - offset));
        [parts addObject:[value substringWithRange:range]];
        offset = NSMaxRange(range);
    }
    return parts;
}

static void DKMetadataAppendPages(NSMutableArray *pages, NSString *className, NSUInteger depth,
                                  NSString *kind, NSArray<NSDictionary *> *entries) {
    if (!entries.count) return;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        NSArray *names = DKMetadataParts(entry[@"name"] ?: @"");
        NSArray *types = DKMetadataParts(entry[@"types"] ?: @"");
        NSUInteger count = MAX(names.count, types.count);
        for (NSUInteger part = 0; part < count; part++) {
            [rows addObject:@{@"name": part < names.count ? names[part] : @"",
                @"types": part < types.count ? types[part] : @"", @"part": @(part), @"parts": @(count)}];
        }
    }
    for (NSUInteger offset = 0; offset < rows.count; offset += 8) {
        NSMutableDictionary *page = [@{@"class": className, @"depth": @(depth), @"kind": kind,
            @"page": @(offset / 8), @"total_entries": @(entries.count), @"row_count": @(MIN((NSUInteger)8, rows.count - offset))} mutableCopy];
        for (NSUInteger index = offset; index < MIN(offset + 8, rows.count); index++) {
            NSDictionary *row = rows[index];
            NSString *prefix = [NSString stringWithFormat:@"entry_%lu", (unsigned long)(index - offset)];
            page[[prefix stringByAppendingString:@"_name"]] = row[@"name"];
            NSString *part = [NSString stringWithFormat:@"%@/%@ %@", row[@"part"], row[@"parts"], row[@"types"]];
            page[[prefix stringByAppendingString:@"_types"]] = part;
        }
        [pages addObject:page];
    }
}

static NSArray *DKMetadataMethods(Class cls) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    NSMutableArray *result = [NSMutableArray array];
    for (unsigned int index = 0; index < count; index++) {
        [result addObject:@{@"name": NSStringFromSelector(method_getName(methods[index])),
            @"types": DKMetadataString(method_getTypeEncoding(methods[index]))}];
    }
    free(methods);
    return [result sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        BOOL leftConstructor = [left[@"name"] hasPrefix:@"init"], rightConstructor = [right[@"name"] hasPrefix:@"init"];
        if (leftConstructor != rightConstructor) return leftConstructor ? NSOrderedAscending : NSOrderedDescending;
        return [left[@"name"] compare:right[@"name"]];
    }];
}

static NSArray *DKMetadataProperties(Class cls) {
    unsigned int count = 0;
    objc_property_t *properties = class_copyPropertyList(cls, &count);
    NSMutableArray *result = [NSMutableArray array];
    for (unsigned int index = 0; index < count; index++) {
        [result addObject:@{@"name": DKMetadataString(property_getName(properties[index])),
            @"types": DKMetadataString(property_getAttributes(properties[index]))}];
    }
    free(properties);
    return result;
}

static NSArray *DKMetadataIvars(Class cls) {
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList(cls, &count);
    NSMutableArray *result = [NSMutableArray array];
    for (unsigned int index = 0; index < count; index++) {
        [result addObject:@{@"name": DKMetadataString(ivar_getName(ivars[index])),
            @"types": DKMetadataString(ivar_getTypeEncoding(ivars[index]))}];
    }
    free(ivars);
    return result;
}

static NSArray *DKMetadataProtocols(Class cls) {
    unsigned int count = 0;
    Protocol *__unsafe_unretained *protocols = class_copyProtocolList(cls, &count);
    NSMutableArray *result = [NSMutableArray array];
    for (unsigned int index = 0; index < count; index++) {
        [result addObject:@{@"name": DKMetadataString(protocol_getName(protocols[index])), @"types": @"protocol"}];
    }
    free(protocols);
    return result;
}

static BOOL DKMetadataSystemClass(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if ([name isEqualToString:@"NSObject"] || [name isEqualToString:@"NSProxy"] || [name hasPrefix:@"_TtCs"]) return YES;
    NSString *image = DKMetadataString(class_getImageName(cls));
    return [image hasPrefix:@"/System/Library/"] || [image hasPrefix:@"/usr/lib/"];
}

NSArray<NSDictionary *> *DKShareRuntimeClassMetadata(Class cls, NSUInteger superclassDepth) {
    NSMutableArray *pages = [NSMutableArray array];
    for (NSUInteger depth = 0; cls && depth <= MIN(superclassDepth, (NSUInteger)3); depth++, cls = class_getSuperclass(cls)) {
        if (depth && DKMetadataSystemClass(cls)) break;
        NSString *fullName = NSStringFromClass(cls);
        NSString *name = DKMetadataLabel(fullName);
        Class meta = object_getClass(cls);
        NSArray *methods = DKMetadataMethods(cls), *classMethods = DKMetadataMethods(meta);
        NSArray *properties = DKMetadataProperties(cls), *classProperties = DKMetadataProperties(meta);
        NSArray *ivars = DKMetadataIvars(cls), *protocols = DKMetadataProtocols(cls);
        Class parent = class_getSuperclass(cls);
        NSString *parentName = parent ? NSStringFromClass(parent) : @"";
        [pages addObject:@{@"class": name, @"depth": @(depth), @"kind": @"class_summary", @"page": @0,
            @"superclass": DKMetadataLabel(parentName), @"instance_methods": @(methods.count),
            @"class_methods": @(classMethods.count), @"properties": @(properties.count),
            @"class_properties": @(classProperties.count), @"ivars": @(ivars.count), @"protocols": @(protocols.count)}];
        NSMutableArray *longNames = [NSMutableArray array];
        if (fullName.length > 240) [longNames addObject:@{@"name": fullName, @"types": @"actual_class"}];
        if (parentName.length > 240) [longNames addObject:@{@"name": parentName, @"types": @"superclass"}];
        DKMetadataAppendPages(pages, name, depth, @"class_names", longNames);
        DKMetadataAppendPages(pages, name, depth, @"class_methods", classMethods);
        DKMetadataAppendPages(pages, name, depth, @"properties", properties);
        DKMetadataAppendPages(pages, name, depth, @"class_properties", classProperties);
        DKMetadataAppendPages(pages, name, depth, @"ivars", ivars);
        DKMetadataAppendPages(pages, name, depth, @"protocols", protocols);
        DKMetadataAppendPages(pages, name, depth, @"instance_methods", methods);
    }
    return pages;
}

NSDictionary *DKShareRuntimeObjectMetadata(id object) {
    return DKShareRuntimeObjectMetadataWithElementClasses(object, NULL);
}

NSDictionary *DKShareRuntimeObjectMetadataWithElementClasses(id object, NSArray<Class> *__autoreleasing *elementClasses) {
    if (elementClasses) *elementClasses = @[];
    if (!object) return @{@"class": @"", @"present": @NO};
    Class actualClass = object_getClass(object);
    NSMutableDictionary *metadata = [@{@"class": DKMetadataLabel(NSStringFromClass(actualClass)), @"present": @YES} mutableCopy];
    BOOL isArray = NO;
    for (Class cls = actualClass; cls; cls = class_getSuperclass(cls)) {
        if (cls == NSArray.class) { isArray = YES; break; }
    }
    if (isArray) {
        NSArray *array = object;
        NSUInteger count = array.count;
        metadata[@"count"] = @(count);
        NSMutableArray<Class> *classes = [NSMutableArray array];
        for (NSUInteger index = 0; index < MIN(count, (NSUInteger)3); index++) {
            Class elementClass = object_getClass(array[index]);
            metadata[[NSString stringWithFormat:@"element_%lu_class", (unsigned long)index]] = DKMetadataLabel(NSStringFromClass(elementClass));
            if (![classes containsObject:elementClass]) [classes addObject:elementClass];
        }
        if (elementClasses) *elementClasses = [classes copy];
    }
    return metadata;
}

NSDictionary *DKShareRuntimeBlockMetadata(id callback) {
    if (!callback) return @{@"is_block": @NO, @"reason": @"missing"};
    Class blockClass = NSClassFromString(@"NSBlock");
    BOOL realBlock = NO;
    for (Class cls = object_getClass(callback); cls; cls = class_getSuperclass(cls)) {
        if (cls == blockClass && blockClass) { realBlock = YES; break; }
    }
    if (!realBlock) return @{@"is_block": @NO, @"class": DKMetadataLabel(NSStringFromClass(object_getClass(callback))), @"reason": @"not_NSBlock"};
    // libclosure 负责解析当前系统的 Block 描述符及 arm64e 指针签名。
    typedef const char *(*BlockSignatureFunction)(void *);
    static BlockSignatureFunction readSignature;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        readSignature = (BlockSignatureFunction)dlsym(RTLD_DEFAULT, "_Block_signature");
    });
    if (!readSignature) return @{@"is_block": @YES, @"reason": @"system_signature_api_unavailable"};
    const char *signature = readSignature((__bridge void *)callback);
    if (!signature) return @{@"is_block": @YES, @"has_signature": @NO};
    if (strnlen(signature, 4096) == 4096) return @{@"is_block": @YES, @"has_signature": @YES, @"reason": @"invalid_signature"};
    return @{@"is_block": @YES, @"has_signature": @YES, @"signature": DKMetadataString(signature)};
}
