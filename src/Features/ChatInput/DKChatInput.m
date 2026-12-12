// 普通聊天功能共用工具；聊天外观由配套原版组件实现。

#import "DKChatInput.h"
#import "DouyinHeaders.h"
#import <objc/runtime.h>

static NSHashTable *gDKChatLayouts;

BOOL DKChatInputIsKind(id object, NSString *className) {
    Class cls = NSClassFromString(className);
    return cls && [object isKindOfClass:cls];
}

id DKChatInputObjectIvar(id object, const char *name) {
    if (!object) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(object, ivar) : nil;
}

// 聊天页下的普通聊天输入控制器；专用会话与详情页内的输入页不算。
static UIViewController *DKChatNormalInput(UIViewController *host) {
    if (!DKChatInputIsKind(host, @"AWEIMMessageBaseViewController")) return nil;
    for (UIViewController *child in host.childViewControllers) {
        if (!DKChatInputIsKind(child, @"IESIMInputViewController")) continue;
        IESIMInputViewController *input = (id)child;
        if (input.isCompanyChat || input.isShowingInPOIIMConversationViewController
            || input.isShowingInFeedDetailViewController || input.isShowingInImageVideoDisplayViewController) return nil;
        return input;
    }
    return nil;
}

UIViewController *DKChatInputController(id component) {
    return DKChatNormalInput(((AWEIMComponentBase *)component).context.hostViewController);
}

UIViewController *DKChatInputControllerForPageView(UIView *view) {
    for (UIResponder *node = view; node; node = node.nextResponder) {
        if (DKChatInputIsKind(node, @"AWEIMMessageBaseViewController")) return DKChatNormalInput((id)node);
    }
    return nil;
}

id DKChatInputComponent(id component, NSString *className) {
    for (id sibling in ((AWEIMComponentBase *)component).belongingManager.components) {
        if (DKChatInputIsKind(sibling, className)) return sibling;
    }
    return nil;
}

void DKChatInputRegisterLayout(id layout) {
    UIViewController *input = DKChatInputController(layout);
    if (!input) return;
    if (!gDKChatLayouts) gDKChatLayouts = [NSHashTable weakObjectsHashTable];
    [gDKChatLayouts addObject:layout];
}

void DKChatInputRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKChatInputRefresh(); });
        return;
    }
    for (id layout in gDKChatLayouts.allObjects) [layout refreshLayout];
    DKChatInputCleanRefresh();
    DKChatTopCleanRefresh();
}
