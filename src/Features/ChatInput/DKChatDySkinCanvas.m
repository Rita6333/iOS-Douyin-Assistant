#import "DKChatDySkinCanvas.h"
#import "DKChatInput.h"
#import "DKChatInputLayout.h"
#import "DKDySkinTheme.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// The canvas belongs to one chat controller. Never retain messages, chat photos
// or a wallpaper path from a different page/account.
@interface DKChatDySkinCanvas : UIView
@property(nonatomic, weak) UITableView *table;
@property(nonatomic, strong) NSMapTable<UIView *, UIColor *> *original;
@property(nonatomic) UIUserInterfaceStyle style;
@property(nonatomic) BOOL syncing;
@end

@implementation DKChatDySkinCanvas
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
        self.original = [NSMapTable weakToStrongObjectsMapTable];
    }
    return self;
}
- (void)setStyle:(UIUserInterfaceStyle)style {
    if (_style == style) return;
    _style = style;
    BOOL dark = style == UIUserInterfaceStyleDark;
    UIColor *edge = dark ? [UIColor colorWithRed:.10 green:.12 blue:.18 alpha:1] :
        [UIColor colorWithRed:.92 green:.95 blue:.99 alpha:1];
    UIColor *center = dark ? [UIColor colorWithRed:.065 green:.078 blue:.105 alpha:1] :
        [UIColor colorWithRed:.975 green:.98 blue:.99 alpha:1];
    UIColor *foot = dark ? [UIColor colorWithRed:.14 green:.12 blue:.17 alpha:1] :
        [UIColor colorWithRed:.97 green:.935 blue:.96 alpha:1];
    CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gradient.colors = @[(id)edge.CGColor,(id)center.CGColor,(id)foot.CGColor];
    gradient.startPoint = CGPointMake(.15,0);
    gradient.endPoint = CGPointMake(.8,1);
    [CATransaction commit];
}
@end

static char kDKChatCanvas;
static NSMapTable<UIViewController *, UITableView *> *gDKChatCanvasHosts;

UIUserInterfaceStyle DKChatDySkinStyle(UIUserInterfaceStyle fallback) {
    Class manager = NSClassFromString(@"AWEUIThemeManager");
    if (DKDySkinEnabled() && [manager respondsToSelector:@selector(isLightTheme)])
        return [manager isLightTheme] ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    return fallback;
}

void DKChatDySkinCanvasRestore(UIViewController *host) {
    DKChatDySkinCanvas *canvas = objc_getAssociatedObject(host,&kDKChatCanvas);
    if (!canvas || canvas.syncing) return;
    canvas.syncing = YES;
    for (UIView *view in canvas.original) {
        if ([view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = [canvas.original objectForKey:view];
    }
    [canvas removeFromSuperview];
    objc_setAssociatedObject(host,&kDKChatCanvas,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DKChatDySkinCanvasSync(UIViewController *host, UITableView *table) {
    if (!host || !NSThread.isMainThread) return;
    DKChatDySkinCanvas *canvas = objc_getAssociatedObject(host,&kDKChatCanvas);
    if (canvas.syncing) return;
    UIView *root = host.viewIfLoaded;
    if (!root.window || !table || table == root || ![table isDescendantOfView:root]) {
        DKChatDySkinCanvasRestore(host); return;
    }
    if (!gDKChatCanvasHosts) gDKChatCanvasHosts = [NSMapTable weakToWeakObjectsMapTable];
    if ([gDKChatCanvasHosts objectForKey:host] != table) [gDKChatCanvasHosts setObject:table forKey:host];
    NSInteger mode = DKPrefInteger(DKKeyChatLiquidBubble);
    if (!DKDySkinEnabled() || (!DKPrefBool(DKKeyChatInputGlass) && mode != 1 && mode != 2) ||
        root.layer.contents || (root.backgroundColor && CGColorGetPattern(root.backgroundColor.CGColor))) {
        DKChatDySkinCanvasRestore(host); return;
    }
    UIViewController *input = DKChatInputControllerForPageView(table);
    if (!input || !input.isViewLoaded) { DKChatDySkinCanvasRestore(host); return; }
    if (canvas && (canvas.table != table || canvas.superview != root)) {
        DKChatDySkinCanvasRestore(host); canvas = nil;
    }
    if (!canvas) {
        canvas = [[DKChatDySkinCanvas alloc] initWithFrame:root.bounds];
        canvas.table = table;
        objc_setAssociatedObject(host,&kDKChatCanvas,canvas,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    canvas.syncing = YES;
    // The native chat photo and table backgroundView remain above our base
    // layer. Only solid backgrounds along the table's own branch are cleared.
    if (root.subviews.firstObject != canvas) [root insertSubview:canvas atIndex:0];
    if (!CGRectEqualToRect(canvas.frame,root.bounds)) canvas.frame = root.bounds;
    canvas.style = DKChatInputStyle(input);
    for (UIView *view = table; view && view != root; view = view.superview) {
        if ([view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIVisualEffectView.class]) continue;
        UIColor *color = view.backgroundColor;
        if (!color || CGColorGetAlpha(color.CGColor) < .96 || CGColorGetPattern(color.CGColor)) continue;
        [canvas.original setObject:color forKey:view];
        view.backgroundColor = UIColor.clearColor;
    }
    canvas.syncing = NO;
}

void DKChatDySkinCanvasRefresh(void) {
    for (UIViewController *host in gDKChatCanvasHosts.keyEnumerator.allObjects)
        DKChatDySkinCanvasSync(host,[gDKChatCanvasHosts objectForKey:host]);
}
