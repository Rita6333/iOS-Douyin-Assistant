// DKQuickMediaActions.m — 复用媒体解析、保存任务与文案复制，不重新定位菜单背后的作品。
#import "DKQuickMediaActions.h"
#import "DKMediaAlbumMeta.h"
#import "DKMediaResolver.h"
#import "DKMediaSaveTask.h"
#import "DKMusicDiscRadialMenu.h"
#import "DKPrompt.h"
#import "DKRuntimeLog.h"

static BOOL DKQuickMediaSceneActive(UIWindowScene *scene) {
    return scene && scene.activationState == UISceneActivationStateForegroundActive
        && [UIApplication.sharedApplication.connectedScenes containsObject:scene];
}

static NSString *DKQuickMediaActionName(DKQuickMediaAction action) {
    switch (action) {
        case DKQuickMediaActionVideo: return @"video";
        case DKQuickMediaActionAudio: return @"audio";
        case DKQuickMediaActionCopyText: return @"copy_text";
        case DKQuickMediaActionCover: return @"cover";
        default: return @"unknown";
    }
}

static void DKQuickMediaLog(DKQuickMediaAction action, NSString *result) {
    DKRuntimeLogEvent(@"quick_media", @"action", @{
        @"action": DKQuickMediaActionName(action), @"result": result
    });
}

static NSString *DKQuickMediaText(id aweme) {
    for (NSString *key in @[@"descriptionString", @"itemTitle"]) {
        id value = DKMediaValue(aweme, key);
        if ([value isKindOfClass:NSString.class]
            && [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length]) return value;
    }
    return nil;
}

static void DKQuickMediaPrompt(NSString *title, BOOL success, UIWindowScene *scene) {
    DKPromptContent *content = [DKPromptContent new];
    content.title = title;
    content.tone = success ? DKPromptToneSuccess : DKPromptToneInformation;
    if (success) content.icon = [UIImage systemImageNamed:@"doc.on.doc"];
    DKPromptPostResult(content, scene, @"quick_media");
}

DKQuickMediaSnapshot *DKQuickMediaCurrentAweme(UIWindowScene *scene) {
    if (!NSThread.isMainThread || !DKQuickMediaSceneActive(scene)) return nil;
    UIViewController *controller = DKMusicDiscCurrentInteractionController(scene);
    @try {
        id aweme = DKMediaValue(controller, @"model") ?: DKMediaValue(controller, @"awemeModel");
        if (!aweme) return nil;
        // 此后菜单只持有值快照；宿主切页或原位复用 model 不改变菜单对应的作品。
        return [[DKQuickMediaSnapshot alloc] initWithResolvedAweme:DKResolveAweme(aweme)
            text:DKQuickMediaText(aweme) albumDescription:DKMediaBuildAlbumDescription(aweme)];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

void DKQuickMediaPerformAction(DKQuickMediaSnapshot *snapshot, DKQuickMediaAction action, UIWindowScene *scene) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKQuickMediaPerformAction(snapshot, action, scene); });
        return;
    }
    if (!DKQuickMediaSceneActive(scene)) {
        DKQuickMediaLog(action, @"scene_unavailable");
        return;
    }
    if (!snapshot) {
        DKQuickMediaLog(action, @"no_current_work");
        DKQuickMediaPrompt(@"请先打开一个视频作品", NO, scene);
        return;
    }
    @try {
        if (action == DKQuickMediaActionCopyText) {
            NSString *text = snapshot.text;
            if (text.length) {
                UIPasteboard.generalPasteboard.string = text;
                DKQuickMediaLog(action, @"copied");
                DKQuickMediaPrompt(@"已复制作品文案", YES, scene);
            } else {
                DKQuickMediaLog(action, @"no_text");
                DKQuickMediaPrompt(@"该作品暂无文案", NO, scene);
            }
            return;
        }
        NSArray<DKMediaSaveItem *> *items = [snapshot itemsForAction:action];
        if (!items.count) {
            NSString *title = action == DKQuickMediaActionAudio ? @"当前作品无可用音频"
                : action == DKQuickMediaActionCover ? @"当前作品无可用封面" : @"未解析到可下载的视频或图集";
            DKQuickMediaLog(action, @"no_media");
            DKQuickMediaPrompt(title, NO, scene);
            return;
        }
        NSString *source = [@"闪电菜单·" stringByAppendingString:DKQuickMediaActionName(action)];
        DKMediaSaveRunWithDescription(items, source, scene, snapshot.albumDescription);
        // 此处只表示交给统一保存任务，最终下载/权限结果由任务 HUD 报告。
        DKQuickMediaLog(action, @"submitted");
    } @catch (__unused NSException *exception) {
        DKQuickMediaLog(action, @"action_unavailable");
        DKQuickMediaPrompt(@"暂时无法完成作品操作", NO, scene);
    }
}
