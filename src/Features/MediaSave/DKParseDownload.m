#import "DKParseDownload.h"
#import "DKOriginalQualityAPI.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKMediaAlbumMeta.h"
#import "DKMediaResolver.h"
#import "DKMediaSelect.h"
#import "DKMediaSaveTask.h"
#import "DKPrompt.h"

static BOOL gDKParseRequestActive = NO;

static NSArray<DKMediaSaveItem *> *DKParsedItems(NSDictionary *aweme) {
    if (!DKSelectAwemeIsAlbum(aweme)) {
        DKMediaSaveItem *video = DKSelectAwemeMain(aweme);
        return video ? @[video] : @[];
    }
    NSMutableArray<DKMediaSaveItem *> *items = [NSMutableArray array];
    for (NSDictionary *entry in aweme[@"images"]) {
        // 解析服务返回的签名地址由下载阶段校验图片内容，后缀不代表文件格式。
        NSArray *photos = DKSelectPlainCandidates(entry[@"urls"], @"ParseAPI-Image");
        NSArray *clips = DKSelectVideoCandidates(entry[@"clip"]);
        DKMediaSaveItem *item = nil;
        if (clips.count && [entry[@"clipType"] integerValue] == 4) {
            item = [DKMediaSaveItem itemWithKind:DKMediaKindVideo primary:clips];
        } else if (photos.count) {
            item = [DKMediaSaveItem itemWithKind:clips.count ? DKMediaKindLivePhoto : DKMediaKindImage primary:photos];
            item.paired = clips;
        }
        if (item) [items addObject:item];
    }
    return items;
}

static void DKParseDownloadResult(NSString *title, NSString *detail, UIWindowScene *scene) {
    DKPromptContent *content = [DKPromptContent new];
    content.title = title;
    content.subtitle = detail;
    content.tone = DKPromptToneFailure;
    DKPromptPostResult(content, scene, @"media_parse");
}

static void DKParseDownloadRun(id aweme, NSString *quality, UIWindowScene *scene) {
    if (gDKParseRequestActive) return;
    NSString *shareURL = DKResolveAwemeShareURL(aweme);
    if (!shareURL.length) {
        DKParseDownloadResult(@"无法解析当前作品", @"未取得作品分享链接", scene);
        return;
    }
    gDKParseRequestActive = YES;
    DKPromptContent *content = [DKPromptContent new];
    content.title = @"正在解析作品";
    content.tone = DKPromptToneProcessing;
    content.progressMode = DKPromptProgressIndeterminate;
    DKPromptSession *prompt = DKPromptSubmit(content, scene, @"media_parse");
    NSString *description = DKMediaBuildAlbumDescription(aweme);
    DKParseAPIResolve(shareURL, quality, ^(NSDictionary *resolved, NSString *error) {
        gDKParseRequestActive = NO;
        [prompt dismiss];
        if (error.length) {
            DKParseDownloadResult(@"解析失败", error, scene);
            return;
        }
        if (scene && ![UIApplication.sharedApplication.connectedScenes containsObject:scene]) return;
        NSArray<DKMediaSaveItem *> *items = DKParsedItems(resolved);
        if (!items.count) {
            DKParseDownloadResult(@"解析失败", @"接口未返回可保存的媒体", scene);
            return;
        }
        DKMediaSaveRunWithDescription(items, @"解析接口下载", scene, description);
    });
}

static UIViewController *DKParsePresenter(UIWindowScene *scene) {
    UIViewController *controller = DKPromptWindowForScene(scene).rootViewController;
    for (NSUInteger depth = 0; controller && depth < 24; depth++) {
        UIViewController *next = nil;
        if (controller.presentedViewController) next = controller.presentedViewController;
        else if ([controller isKindOfClass:UINavigationController.class]) next = ((UINavigationController *)controller).visibleViewController;
        else if ([controller isKindOfClass:UITabBarController.class]) next = ((UITabBarController *)controller).selectedViewController;
        if (!next) return controller;
        controller = next;
    }
    return nil;
}

void DKParseDownloadAweme(id aweme, UIWindowScene *scene) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKParseDownloadAweme(aweme, scene); });
        return;
    }
    if (!DKPrefBool(DKKeyQualitySelector)) {
        DKParseDownloadRun(aweme, DKPrefBool(DKKeyOriginalQualityAPI) ? @"origin" : nil, scene);
        return;
    }
    UIViewController *presenter = DKParsePresenter(scene);
    if (!presenter.viewIfLoaded.window) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择解析画质" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"常规画质" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        DKParseDownloadRun(aweme, nil, scene);
    }]];
    for (NSString *quality in DKParseAPIQualities()) {
        NSString *title = [quality isEqualToString:@"origin"] ? @"原画" : quality;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            DKParseDownloadRun(aweme, quality, scene);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = presenter.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1);
    [presenter presentViewController:sheet animated:YES completion:nil];
}
