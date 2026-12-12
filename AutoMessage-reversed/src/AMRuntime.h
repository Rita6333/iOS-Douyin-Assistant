// AMRuntime.h — 最小运行时声明层
//
// 反编译产物不依赖 iOS SDK 头文件，这份头把手写还原代码需要的
// Objective-C 运行时 / Foundation / UIKit 声明补齐，编译时用
// -fobjc-arc -target aarch64-macos 交叉编译成 arm64 Mach-O，
// 再把 LC_BUILD_VERSION 的 platform 改成 iOS(2)。
//
// 只声明用得到的部分，不做完整 SDK 复刻。

#ifndef AM_RUNTIME_H
#define AM_RUNTIME_H

#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>

typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO  ((BOOL)0)
#ifndef nil
#define nil ((id)0)
#endif
#ifndef Nil
#define Nil ((Class)0)
#endif

@class NSString, NSArray, NSData, NSDictionary, NSSet, NSError;

// ── Objective-C 运行时 ────────────────────────────────────────────────
typedef struct objc_object *id;
typedef struct objc_selector *SEL;
typedef struct objc_class *Class;
typedef struct objc_method *Method;
typedef id (*IMP)(id, SEL, ...);
typedef struct { unsigned long location, length; } NSRange;
typedef unsigned short unichar;
typedef long NSInteger;
typedef unsigned long NSUInteger;

extern id objc_getClass(const char *name);
extern id objc_getMetaClass(const char *name);
extern SEL sel_registerName(const char *name);
extern const char *sel_getName(SEL sel);
extern Class class_getSuperclass(Class cls);
extern const char *class_getName(Class cls);
extern Method *class_copyMethodList(Class cls, unsigned int *outCount);
extern SEL method_getName(Method m);
extern IMP method_getImplementation(Method m);
extern IMP method_setImplementation(Method m, IMP imp);
extern const char *method_getTypeEncoding(Method m);
extern BOOL class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern BOOL class_respondsToSelector(Class cls, SEL sel);
extern id objc_msgSend(id self, SEL op, ...);
extern void objc_setAssociatedObject(id object, const void *key, id value, int policy);
extern id objc_getAssociatedObject(id object, const void *key);
extern void objc_storeStrong(id *location, id obj);


#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1

// ── libc ────────────────────────────────────────────────────────────
extern void NSLog(NSString *fmt, ...);
extern unsigned int arc4random(void);
extern int usleep(unsigned int usec);
extern void *malloc(size_t);
extern void free(void *);

// ── dispatch ────────────────────────────────────────────────────────
typedef void *dispatch_queue_t;
typedef void (^dispatch_block_t)(void);
typedef uint64_t dispatch_time_t;
extern dispatch_queue_t dispatch_get_main_queue(void);
extern dispatch_queue_t dispatch_get_global_queue(long identifier, unsigned long flags);
extern void dispatch_async(dispatch_queue_t q, dispatch_block_t block);
extern void dispatch_after(dispatch_time_t when, dispatch_queue_t q, dispatch_block_t block);
extern dispatch_time_t dispatch_time(dispatch_time_t when, int64_t delta);
extern void dispatch_once(void *predicate, dispatch_block_t block);

#define DISPATCH_TIME_NOW 0ull
#define NSEC_PER_SEC 1000000000ull

// ── NSObject ────────────────────────────────────────────────────────
@class NSString, NSArray;
__attribute__((objc_root_class))
@interface NSObject
+ (instancetype)alloc;
+ (instancetype)new;
+ (Class)class;
- (instancetype)init;
- (id)copy;
- (id)mutableCopy;
- (Class)class;
- (BOOL)respondsToSelector:(SEL)sel;
- (BOOL)isKindOfClass:(Class)cls;
- (BOOL)conformsToProtocol:(id)proto;
- (id)performSelector:(SEL)sel;
- (id)performSelector:(SEL)sel withObject:(id)obj;
- (id)valueForKey:(NSString *)key;
- (void)setValue:(id)value forKey:(NSString *)key;
- (void)addObserver:(id)observer forKeyPath:(NSString *)kp options:(unsigned long)opt context:(void *)ctx;
- (void)removeObserver:(id)observer forKeyPath:(NSString *)kp;
@end

// ── NSString ────────────────────────────────────────────────────────
@interface NSString : NSObject
+ (instancetype)stringWithUTF8String:(const char *)s;
+ (instancetype)stringWithFormat:(NSString *)fmt, ...;
+ (instancetype)stringWithContentsOfFile:(NSString *)path encoding:(unsigned long)enc error:(id *)err;
- (instancetype)initWithFormat:(NSString *)fmt, ...;
- (instancetype)initWithFormat:(NSString *)fmt arguments:(va_list)ap;
- (instancetype)initWithData:(NSData *)data encoding:(unsigned long)enc;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)flag encoding:(unsigned long)enc error:(id *)err;
- (unichar)characterAtIndex:(unsigned long)i;
- (const char *)UTF8String;
- (unsigned long)length;
- (id)dataUsingEncoding:(unsigned long)enc;
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement;
- (NSArray *)componentsSeparatedByString:(NSString *)sep;
- (BOOL)isEqualToString:(NSString *)other;
- (BOOL)hasPrefix:(NSString *)pfx;
- (BOOL)containsString:(NSString *)s;
- (NSString *)stringByAppendingString:(NSString *)s;
- (NSString *)stringByAppendingPathComponent:(NSString *)s;
- (NSString *)substringFromIndex:(unsigned long)i;
- (NSString *)substringWithRange:(NSRange)r;
- (double)doubleValue;
- (long long)longLongValue;
- (NSInteger)integerValue;
@end

@interface NSMutableString : NSString
+ (instancetype)string;
- (void)appendString:(NSString *)s;
- (void)appendFormat:(NSString *)fmt, ...;
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s;
- (void)setString:(NSString *)s;
@end

// ── 集合 ────────────────────────────────────────────────────────────
typedef struct { unsigned long state; __unsafe_unretained id *itemsPtr; unsigned long *mutationsPtr; unsigned long extra[5]; } NSFastEnumerationState;

@interface NSArray : NSObject
+ (instancetype)array;
+ (instancetype)arrayWithObjects:(const id [])objects count:(unsigned long)cnt;
- (unsigned long)count;
- (id)objectAtIndex:(unsigned long)i;
- (id)firstObject;
- (id)lastObject;
- (BOOL)containsObject:(id)o;
- (unsigned long)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(unsigned long)len;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)flag;
@end

@interface NSMutableArray : NSArray
+ (instancetype)arrayWithCapacity:(unsigned long)n;
- (void)addObject:(id)o;
- (void)insertObject:(id)o atIndex:(unsigned long)i;
- (void)removeObject:(id)o;
- (void)removeObjectAtIndex:(unsigned long)i;
- (void)removeAllObjects;
- (void)setDictionary:(NSDictionary *)d;
- (void)addObjectsFromArray:(NSArray *)a;
@end

@interface NSDictionary : NSObject
+ (instancetype)dictionary;
+ (instancetype)dictionaryWithObjects:(const id [])objects forKeys:(const id [])keys count:(unsigned long)cnt;
- (id)objectForKey:(id)key;
- (id)objectForKeyedSubscript:(id)key;
- (NSArray *)allKeys;
- (unsigned long)count;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)flag;
@end

@interface NSMutableDictionary : NSDictionary
+ (instancetype)dictionaryWithCapacity:(unsigned long)n;
- (void)setObject:(id)o forKey:(id)key;
- (void)setObject:(id)o forKeyedSubscript:(id)key;
- (void)removeObjectForKey:(id)key;
- (void)removeAllObjects;
- (void)setDictionary:(NSDictionary *)d;
@end

@interface NSNumber : NSObject
+ (instancetype)numberWithBool:(BOOL)v;
+ (instancetype)numberWithInt:(int)v;
+ (instancetype)numberWithLongLong:(long long)v;
+ (instancetype)numberWithDouble:(double)v;
- (BOOL)boolValue;
- (int)intValue;
- (long long)longLongValue;
- (double)doubleValue;
@end

@interface NSData : NSObject
+ (instancetype)dataWithContentsOfFile:(NSString *)path;
+ (instancetype)dataWithBytes:(const void *)bytes length:(unsigned long)len;
- (unsigned long)length;
- (const void *)bytes;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)flag;
@end

// ── 日期 / 存储 / 文件 ───────────────────────────────────────────────
@interface NSDate : NSObject
+ (instancetype)date;
+ (instancetype)dateWithTimeIntervalSince1970:(double)t;
- (double)timeIntervalSince1970;
- (NSString *)description;
@end

@interface NSDateFormatter : NSObject
- (void)setDateFormat:(NSString *)fmt;
- (void)setLocale:(id)locale;
- (void)setTimeZone:(id)tz;
- (NSString *)stringFromDate:(NSDate *)d;
- (NSDate *)dateFromString:(NSString *)s;
@end

@interface NSUserDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (id)objectForKey:(id)key;
- (void)setObject:(id)value forKey:(id)key;
- (BOOL)boolForKey:(id)key;
- (void)setBool:(BOOL)v forKey:(id)key;
- (long long)integerForKey:(id)key;
- (void)setInteger:(long long)v forKey:(id)key;
- (void)removeObjectForKey:(id)key;
- (NSArray *)arrayForKey:(id)key;
- (NSDictionary *)dictionaryForKey:(id)key;
- (void)synchronize;
@end

@interface NSFileManager : NSObject
+ (instancetype)defaultManager;
- (BOOL)fileExistsAtPath:(NSString *)path;
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)create attributes:(id)attr error:(id *)err;
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(id *)err;
- (BOOL)removeItemAtPath:(NSString *)path error:(id *)err;
@end

@interface NSTimer : NSObject
+ (instancetype)scheduledTimerWithTimeInterval:(double)ti target:(id)t selector:(SEL)s userInfo:(id)u repeats:(BOOL)r;
- (void)invalidate;
@end

@interface NSNotificationCenter : NSObject
+ (instancetype)defaultCenter;
- (void)addObserver:(id)observer selector:(SEL)sel name:(NSString *)name object:(id)obj;
@end

// 通知常量（dyld 绑定的外部符号，声明即可，符号由 UIKit 提供）
extern NSString *const UIApplicationDidBecomeActiveNotification;
extern NSString *const UIApplicationSignificantTimeChangeNotification;
extern NSString *const NSCalendarDayChangedNotification;

// ── UIKit 子集 ──────────────────────────────────────────────────────
typedef struct { double x, y, width, height; } CGRect;
typedef struct { double width, height; } CGSize;
typedef struct { double x, y; } CGPoint;
typedef struct { double top, left, bottom, right; } UIEdgeInsets;

@interface UIColor : NSObject
+ (instancetype)colorWithRed:(double)r green:(double)g blue:(double)b alpha:(double)a;
+ (instancetype)whiteColor;
+ (instancetype)systemBlueColor;
+ (instancetype)systemBackgroundColor;
@end

@interface UIFont : NSObject
+ (instancetype)systemFontOfSize:(double)size;
+ (instancetype)boldSystemFontOfSize:(double)size;
+ (instancetype)monospacedSystemFontOfSize:(double)size weight:(double)w;
@end

@interface UIView : NSObject
- (instancetype)initWithFrame:(CGRect)frame;
- (void)addSubview:(UIView *)v;
- (void)setBackgroundColor:(UIColor *)c;
- (void)setFrame:(CGRect)r;
- (CGRect)frame;
- (void)setHidden:(BOOL)h;
- (void)layoutIfNeeded;
- (void)setAccessibilityIdentifier:(NSString *)s;
@end

@interface UILabel : UIView
- (void)setText:(NSString *)s;
- (void)setFont:(UIFont *)f;
- (void)setTextColor:(UIColor *)c;
- (void)setNumberOfLines:(long)n;
@end

@interface UIButton : UIView
+ (instancetype)buttonWithType:(long)type;
- (void)setTitle:(NSString *)t forState:(unsigned long)state;
- (void)addTarget:(id)target action:(SEL)a forControlEvents:(unsigned long)events;
- (void)setTitleColor:(UIColor *)c forState:(unsigned long)state;
@end

@interface UISwitch : UIView
- (void)setOn:(BOOL)on;
- (BOOL)isOn;
@end

@interface UIViewController : NSObject
- (instancetype)init;
- (void)loadView;
- (void)viewDidLoad;
- (void)viewWillAppear:(BOOL)animated;
- (void)viewDidAppear:(BOOL)animated;
- (void)viewWillDisappear:(BOOL)animated;
- (UIView *)view;
- (void)setTitle:(NSString *)t;
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(dispatch_block_t)completion;
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(dispatch_block_t)completion;
- (UIViewController *)presentedViewController;
- (id)navigationItem;
@end

@interface UINavigationController : UIViewController
- (instancetype)initWithRootViewController:(UIViewController *)vc;
@end

@interface UIWindow : UIView
- (UIViewController *)rootViewController;
@end

@interface UIApplication : NSObject
+ (instancetype)sharedApplication;
- (NSArray *)windows;
- (id)keyWindow;
- (id)delegate;
@end

@interface NSIndexPath : NSObject
+ (instancetype)indexPathForRow:(long)row inSection:(long)section;
- (long)row;
- (long)section;
@end

@interface UITableViewCell : UIView
- (instancetype)initWithStyle:(long)style reuseIdentifier:(NSString *)rid;
- (UILabel *)textLabel;
- (UILabel *)detailTextLabel;
- (void)setAccessoryType:(long)t;
@end

@interface UITableView : UIView
- (instancetype)initWithFrame:(CGRect)f style:(long)style;
- (void)setDataSource:(id)ds;
- (void)setDelegate:(id)dl;
- (void)reloadData;
- (void)registerClass:(Class)c forCellReuseIdentifier:(NSString *)rid;
- (id)dequeueReusableCellWithIdentifier:(NSString *)rid;
@end

#endif
