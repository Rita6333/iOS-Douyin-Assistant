// DKCompat.h — 最小运行时声明层（不依赖 iOS SDK，靠 objc_msgSend 驱动 UIKit）
#ifndef DKCOMPAT_H
#define DKCOMPAT_H

#include <stddef.h>
#include <string.h>

typedef signed char DKBOOL;
typedef unsigned long DKUInteger;
typedef long DKInteger;
typedef double CGFloat;
typedef struct { CGFloat x, y; } DKPoint;
typedef struct { CGFloat width, height; } DKSize;
typedef struct { DKPoint origin; DKSize size; } DKRect;

typedef struct objc_class *Class;
typedef struct objc_object { Class isa; } *id;
typedef struct objc_selector *SEL;
typedef struct objc_method *Method;
typedef struct objc_ivar *Ivar;
typedef id (*IMP);

extern id objc_msgSend(id, SEL, ...);
extern id objc_msgSendSuper2(void *, SEL, ...);
extern SEL sel_registerName(const char *);
extern const char *sel_getName(SEL);
extern Class objc_getClass(const char *);
extern Class objc_allocateClassPair(Class, const char *, size_t);
extern void objc_registerClassPair(Class);
extern Class class_getSuperclass(Class);
extern Method *class_copyMethodList(Class, unsigned int *);
extern SEL method_getName(Method);
extern IMP method_getImplementation(Method);
extern IMP method_setImplementation(Method, IMP);
extern const char *method_getTypeEncoding(Method);
extern DKBOOL class_addMethod(Class, SEL, IMP, const char *);
extern Method class_getInstanceMethod(Class, SEL);
extern void objc_enumerationMutation(id);
extern void objc_retainAutoreleasedReturnValue(id);

extern id objc_alloc(Class);
extern id objc_opt_new(Class);
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *);
extern void NSLog(id, ...);

// ---- Foundation / UIKit 类的外部声明（只用名字，不实现）----
@interface NSObject
+ (id)alloc;
+ (Class)class;
- (id)init;
- (id)retain;
- (void)release;
- (id)autorelease;
- (DKBOOL)respondsToSelector:(SEL)s;
- (DKBOOL)isKindOfClass:(Class)c;
- (id)performSelector:(SEL)s;
- (id)performSelector:(SEL)s withObject:(id)o;
- (id)performSelector:(SEL)s withObject:(id)o withObject:(id)o2;
- (void)doesNotRecognizeSelector:(SEL)s;
@end

@interface NSString : NSObject
+ (id)stringWithUTF8String:(const char *)s;
+ (id)stringWithFormat:(id)fmt, ...;
- (const char *)UTF8String;
- (DKBOOL)boolValue;
- (DKInteger)integerValue;
- (double)doubleValue;
@end

@interface NSNumber : NSObject
+ (id)numberWithBool:(DKBOOL)v;
+ (id)numberWithInt:(int)v;
+ (id)numberWithDouble:(double)v;
@end

@interface NSArray : NSObject
+ (id)array;
+ (id)arrayWithObjects:(const id *)objs count:(DKUInteger)n;
- (DKUInteger)count;
- (id)objectAtIndex:(DKUInteger)i;
- (void)addObject:(id)o;
@end

@interface NSMutableArray : NSArray
@end

@interface NSDictionary : NSObject
+ (id)dictionary;
+ (id)dictionaryWithObjects:(const id *)objs forKeys:(const id *)keys count:(DKUInteger)n;
- (id)objectForKey:(id)k;
@end

@interface NSUserDefaults : NSObject
+ (id)standardUserDefaults;
- (id)objectForKey:(id)k;
- (DKBOOL)boolForKey:(id)k;
- (DKInteger)integerForKey:(id)k;
- (double)doubleForKey:(id)k;
- (void)setObject:(id)v forKey:(id)k;
- (void)setBool:(DKBOOL)v forKey:(id)k;
- (void)setInteger:(DKInteger)v forKey:(id)k;
- (void)setDouble:(double)v forKey:(id)k;
- (void)synchronize;
@end

@interface NSNotificationCenter : NSObject
+ (id)defaultCenter;
- (void)addObserver:(id)o selector:(SEL)s name:(id)n object:(id)obj;
- (void)postNotificationName:(id)n object:(id)o;
@end

@interface UIView : NSObject
- (void)dealloc;
- (id)initWithFrame:(DKRect)r;
- (void)addSubview:(id)v;
- (void)removeFromSuperview;
- (void)setHidden:(DKBOOL)v;
- (DKBOOL)isHidden;
- (void)setAlpha:(CGFloat)a;
- (CGFloat)alpha;
- (void)setTag:(DKInteger)t;
- (DKInteger)tag;
- (id)superview;
- (id)subviews;
- (void)layoutIfNeeded;
- (void)setNeedsLayout;
- (void)setClipsToBounds:(DKBOOL)v;
- (void)setUserInteractionEnabled:(DKBOOL)v;
- (void)setBackgroundColor:(id)c;
- (DKRect)frame;
- (void)setFrame:(DKRect)r;
- (DKRect)bounds;
@end

@interface UIColor : NSObject
+ (id)whiteColor;
+ (id)colorWithWhite:(CGFloat)w alpha:(CGFloat)a;
+ (id)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
@end

@interface UIFont : NSObject
+ (id)systemFontOfSize:(CGFloat)s;
+ (id)monospacedDigitSystemFontOfSize:(CGFloat)s weight:(CGFloat)w;
@end

@interface UILabel : UIView
- (void)setText:(id)t;
- (id)text;
- (void)setFont:(id)f;
- (void)setTextColor:(id)c;
- (void)setTextAlignment:(DKInteger)a;
- (void)sizeToFit;
- (DKSize)intrinsicContentSize;
@end

@interface UIWindow : UIView
- (void)makeKeyAndVisible;
- (void)becomeKeyWindow;
- (id)rootViewController;
@end

@interface UIViewController : NSObject
- (id)initWithNibName:(id)n bundle:(id)b;
- (void)presentViewController:(id)vc animated:(DKBOOL)a completion:(id)c;
- (void)dismissViewControllerAnimated:(DKBOOL)a completion:(id)c;
@end

@interface UIAlertController : UIViewController
+ (id)alertControllerWithTitle:(id)t message:(id)m preferredStyle:(DKInteger)s;
- (void)addAction:(id)a;
@end

@interface UIAlertAction : NSObject
+ (id)actionWithTitle:(id)t style:(DKInteger)s handler:(id)h;
@end

@interface UIApplication : NSObject
+ (id)sharedApplication;
- (id)keyWindow;
- (id)windows;
@end

// ---- 便捷调用宏 ----
#define DK_SEL(s) sel_registerName(s)
#define DK_CALL0(ret, obj, name) ((ret(*)(id, SEL))objc_msgSend)((id)(obj), DK_SEL(name))
#define DK_CALL1(ret, obj, name, a) ((ret(*)(id, SEL, id))objc_msgSend)((id)(obj), DK_SEL(name), (id)(a))
#define DK_CALL2(ret, obj, name, a, b) ((ret(*)(id, SEL, id, id))objc_msgSend)((id)(obj), DK_SEL(name), (id)(a), (id)(b))
#define DK_CALLF(ret, obj, name, a) ((ret(*)(id, SEL, double))objc_msgSend)((id)(obj), DK_SEL(name), (double)(a))

static inline id DKStr(const char *s) {
    return DK_CALL1(id, (id)objc_getClass("NSString"), "stringWithUTF8String:", s);
}
static inline void DKSetHidden(id v, DKBOOL h) {
    ((void(*)(id, SEL, DKBOOL))objc_msgSend)(v, DK_SEL("setHidden:"), h);
}
static inline void DKSetAlpha(id v, double a) {
    ((void(*)(id, SEL, double))objc_msgSend)(v, DK_SEL("setAlpha:"), a);
}
static inline void DKSetTag(id v, long t) {
    ((void(*)(id, SEL, long))objc_msgSend)(v, DK_SEL("setTag:"), t);
}
static inline long DKGetTag(id v) {
    return ((long(*)(id, SEL))objc_msgSend)(v, DK_SEL("tag"));
}
static inline id DKSubviews(id v) {
    return ((id(*)(id, SEL))objc_msgSend)(v, DK_SEL("subviews"));
}
static inline DKBOOL DKResponds(id v, const char *sel) {
    return ((DKBOOL(*)(id, SEL, SEL))objc_msgSend)(v, DK_SEL("respondsToSelector:"), DK_SEL(sel));
}
static inline long DKCount(id arr) {
    return ((long(*)(id, SEL))objc_msgSend)(arr, DK_SEL("count"));
}
static inline id DKObjectAt(id arr, long i) {
    return ((id(*)(id, SEL, long))objc_msgSend)(arr, DK_SEL("objectAtIndex:"), i);
}

#endif
