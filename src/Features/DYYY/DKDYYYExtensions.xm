// DKDYYYExtensions.xm — 合并 DYYY (Wtrwx + huami1314) 扩展功能与解析下载/虚拟属地。

#import "CityManager.h"
#import "DKContentFilter.h"
#import "DKContentFilterExtended.h"
#import "DKDYYYShim.h"
#import "DKKeys.h"
#import "DKMediaAlbumMeta.h"
#import "DKMediaResolver.h"
#import "DKMediaSaveItem.h"
#import "DKMediaSaveTask.h"
#import "DKMediaSelect.h"
#import "DKMusicDiscRadialMenu.h"
#import "DKPlaybackOverlay.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DYYYFloatClearButton.h"
#import "DouyinHeaders.h"

#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - 通用辅助

static id DKSafeObjKVC(id obj, NSString *key) {
    if (!obj || key.length == 0) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static NSString *DKResolvedVirtualLocationText(void) {
    if (!DKPrefBool(DKKeyVirtualLocationEnabled)) return nil;
    NSString *raw = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyVirtualLocationCity]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (raw.length == 0) return nil;
    NSString *mapped = [[CityManager sharedInstance] getCityNameWithCode:raw];
    if (mapped.length > 0) return mapped;
    NSString *country = [[CityManager sharedInstance] getCountryNameWithCode:raw];
    if (country.length > 0) return country;
    return raw;
}

static void DKBuildViewTreeString(UIView *view, NSMutableString *out, NSInteger depth) {
    if (!view || depth > 24) return;
    for (NSInteger i = 0; i < depth; i++) [out appendString:@"  "];
    NSString *vcTag = @"";
    if ([view.nextResponder isKindOfClass:UIViewController.class]) {
        vcTag = [NSString stringWithFormat:@" [vc:%@]", NSStringFromClass(view.nextResponder.class)];
    }
    CGRect f = view.frame;
    [out appendFormat:@"%@%@ {%.0f,%.0f,%.0f,%.0f} a=%.2f%@\n",
                      NSStringFromClass(view.class), vcTag,
                      f.origin.x, f.origin.y, f.size.width, f.size.height,
                      view.alpha, view.hidden ? @" HIDDEN" : @""];
    for (UIView *sub in view.subviews) {
        DKBuildViewTreeString(sub, out, depth + 1);
    }
}

static void DKParseAndDownloadAweme(id aweme) {
    NSString *apiPrefix = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyParseApiURL]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *shareURL = DKSafeObjKVC(aweme, @"shareURL");
    if (apiPrefix.length == 0) {
        [DKShimUtils showToast:@"请先在设置中填写接口解析地址"];
        return;
    }
    if (shareURL.length == 0) {
        [DKShimUtils showToast:@"无法获取当前作品分享链接"];
        return;
    }
    NSString *encoded = [shareURL stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *requestURL = [NSURL URLWithString:[apiPrefix stringByAppendingString:encoded ?: @""]];
    if (!requestURL) {
        [DKShimUtils showToast:@"接口地址格式无效"];
        return;
    }
    [DKShimUtils showToast:@"正在通过解析接口获取无水印资源..."];
    UIWindowScene *scene = (id)[DKShimUtils getActiveWindow].windowScene;
    DKMediaLibrarySetPendingAlbumDescription(DKMediaBuildAlbumDescription(aweme));

    [[NSURLSession.sharedSession dataTaskWithURL:requestURL completionHandler:^(NSData *data, __unused NSURLResponse *resp, NSError *err) {
        if (err || data.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [DKShimUtils showToast:[NSString stringWithFormat:@"接口请求失败: %@", err.localizedDescription ?: @"无返回数据"]];
            });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:NSDictionary.class]) {
            dispatch_async(dispatch_get_main_queue(), ^{ [DKShimUtils showToast:@"解析接口返回格式错误"]; });
            return;
        }
        NSDictionary *payload = [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : json;
        NSMutableArray<DKMediaSaveItem *> *items = [NSMutableArray array];

        NSArray *images = [payload[@"images"] isKindOfClass:NSArray.class] ? payload[@"images"] : payload[@"pics"];
        if ([images isKindOfClass:NSArray.class] && images.count > 0) {
            for (id img in images) {
                NSString *imgURL = [img isKindOfClass:NSString.class] ? img : ([img isKindOfClass:NSDictionary.class] ? img[@"url"] : nil);
                if ([imgURL isKindOfClass:NSString.class] && imgURL.length > 0) {
                    DKMediaCandidate *cand = [DKMediaCandidate candidateWithURLs:@[imgURL] tag:@"ParseAPI-Image"];
                    [items addObject:[DKMediaSaveItem itemWithKind:DKMediaKindImage primary:@[cand]]];
                }
            }
        } else {
            NSMutableArray<NSString *> *videoURLs = [NSMutableArray array];
            NSArray *videoList = payload[@"video_list"];
            if ([videoList isKindOfClass:NSArray.class]) {
                for (id entry in videoList) {
                    NSString *u = [entry isKindOfClass:NSDictionary.class] ? entry[@"url"] : ([entry isKindOfClass:NSString.class] ? entry : nil);
                    if ([u isKindOfClass:NSString.class] && u.length > 0) [videoURLs addObject:u];
                }
            }
            for (NSString *k in @[@"url", @"video_url", @"video", @"play_url"]) {
                NSString *u = payload[k];
                if ([u isKindOfClass:NSString.class] && u.length > 0 && ![videoURLs containsObject:u]) {
                    [videoURLs addObject:u];
                }
            }
            if (videoURLs.count > 0) {
                DKMediaCandidate *cand = [DKMediaCandidate candidateWithURLs:videoURLs tag:@"ParseAPI-Video"];
                [items addObject:[DKMediaSaveItem itemWithKind:DKMediaKindVideo primary:@[cand]]];
            }
        }

        if (items.count > 0) {
            DKMediaSaveRun(items, @"解析接口下载", scene);
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [DKShimUtils showToast:json[@"msg"] ?: @"解析接口未返回可用下载链接"];
            });
        }
    }] resume];
}

#pragma mark - 1. 免登录隐私防上传与更新拦截门控 hooks 已随 DYYYLoginBypass / DYYYPrivacy 安装

#pragma mark - 2. 自动连播 & 后台听视频

%hook AWEAwemeDetailTableViewController
- (BOOL)hasIphoneAutoPlaySwitch {
    return DKPrefBool(DKKeyEnableAutoPlayNext) ? YES : %orig;
}
- (BOOL)prefersStatusBarHidden {
    if (DKPrefBool(DKKeyHideStatusBar)) return YES;
    if (DKPrefBool(DKKeyFloatClearHideStatusBar) &&
        (DKMusicDiscIsCleanMode() || (hideButton && hideButton.isElementsHidden))) {
        return YES;
    }
    return %orig;
}
%end

%hook AWEAwemeDetailContainerPlayControlConfig
- (BOOL)enableUserProfilePostAutoPlay {
    return DKPrefBool(DKKeyEnableAutoPlayNext) ? YES : %orig;
}
%end

%hook AWEFeedIPhoneAutoPlayManager
- (BOOL)isAutoPlayOpen {
    return DKPrefBool(DKKeyEnableAutoPlayNext) ? YES : %orig;
}
- (BOOL)getFeedIphoneAutoPlayState {
    return DKPrefBool(DKKeyEnableAutoPlayNext) ? YES : %orig;
}
%end

%hook AWEFeedModuleService
- (BOOL)getFeedIphoneAutoPlayState {
    return DKPrefBool(DKKeyEnableAutoPlayNext) ? YES : %orig;
}
%end

%hook AWEAwemeStatusModel
- (void)setListenVideoStatus:(NSInteger)status {
    if (status == 1 && DKPrefBool(DKKeyEnableBackgroundListen)) {
        status = 2;
    }
    %orig(status);
}
%end

#pragma mark - 3. 投屏忽略 VPN 检测

%hook BDByteCastUtils
+ (BOOL)netVPNStatus {
    return DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : %orig;
}
%end

%hook BDByteCastNetUtilities
- (BOOL)getVPNStatus {
    return DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : %orig;
}
%end

%hook BDByteCastMonitorManager
- (BOOL)netVPNStatus {
    return DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : %orig;
}
- (void)setNetVPNStatus:(BOOL)netVPNStatus {
    %orig(DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : netVPNStatus);
}
%end

%hook BDByteCastEnvInfo
- (BOOL)isVPNActive {
    return DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : %orig;
}
- (void)setIsVPNActive:(BOOL)isVPNActive {
    %orig(DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : isVPNActive);
}
%end

%hook BDByteScreenCastContext
- (BOOL)isVPNActive {
    return DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : %orig;
}
- (void)setIsVPNActive:(BOOL)isVPNActive {
    %orig(DKPrefBool(DKKeyDisableCastVPNCheck) ? NO : isVPNActive);
}
%end

#pragma mark - 4. 最高画质 & HDR 画质控制

static NSArray *DKFilterOutHDRModels(NSArray *models) {
    if (![models isKindOfClass:NSArray.class] || models.count == 0) return models;
    NSMutableArray *sdr = [NSMutableArray array];
    for (id m in models) {
        NSInteger hdrType = [DKSafeObjKVC(m, @"hdrType") integerValue];
        NSInteger hdrBit = [DKSafeObjKVC(m, @"hdrBit") integerValue];
        if (hdrType <= 0 && hdrBit < 10) [sdr addObject:m];
    }
    return sdr.count > 0 ? [sdr copy] : models;
}

%hook AWEVideoModel

- (AWEURLModel *)playURL {
    if (!DKPrefBool(DKKeyHighestVideoQuality)) return %orig;
    NSArray *models = [self bitrateModels];
    id best = nil;
    NSInteger bestBitrate = 0;
    for (id m in models) {
        NSInteger bitrate = [DKSafeObjKVC(m, @"bitrate") integerValue];
        if (bitrate > bestBitrate) {
            bestBitrate = bitrate;
            best = m;
        }
    }
    if (best) {
        id addr = DKSafeObjKVC(best, @"playAddr");
        if (addr && [addr isKindOfClass:%c(AWEURLModel)]) return addr;
    }
    return %orig;
}

- (NSArray *)bitrateModels {
    NSArray *models = %orig;
    if (DKHDRModeShouldDisableEffects()) {
        models = DKFilterOutHDRModels(models);
    }
    if (!DKPrefBool(DKKeyHighestVideoQuality) || models.count <= 1) return models;
    id best = nil;
    NSInteger bestBitrate = 0;
    for (id m in models) {
        NSInteger bitrate = [DKSafeObjKVC(m, @"bitrate") integerValue];
        if (bitrate > bestBitrate) {
            bestBitrate = bitrate;
            best = m;
        }
    }
    return best ? @[best] : models;
}

- (BOOL)hasFilterHDR { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
- (void)setHasFilterHDR:(BOOL)v { %orig(DKHDRModeShouldDisableEffects() ? NO : v); }
- (NSInteger)isSourceHDR { return DKHDRModeShouldDisableEffects() ? 0 : %orig; }
- (void)setIsSourceHDR:(NSInteger)v { %orig(DKHDRModeShouldDisableEffects() ? 0 : v); }

%end

%hook AWEDPlayerVideoDisplayOptState
- (BOOL)enableHDR { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
- (void)setEnableHDR:(BOOL)v { %orig(DKHDRModeShouldDisableEffects() ? NO : v); }
%end

%hook AWEPlayVideoPlayerContext
- (BOOL)enableHDR { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
- (void)setEnableHDR:(BOOL)v { %orig(DKHDRModeShouldDisableEffects() ? NO : v); }
%end

%hook AWEPlayVideoViewController
- (BOOL)enableHDR { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
- (void)setEnableHDR:(BOOL)v { %orig(DKHDRModeShouldDisableEffects() ? NO : v); }
- (BOOL)awe_isCurrentVideoHDR { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
%end

%hook AVPlayerItem
- (void)setAppliesPerFrameHDRDisplayMetadata:(BOOL)v {
    %orig(DKHDRModeShouldDisableEffects() ? NO : v);
}
- (BOOL)appliesPerFrameHDRDisplayMetadata {
    return DKHDRModeShouldDisableEffects() ? NO : %orig;
}
%end

%hook AWEFeedABSettings
+ (BOOL)enableHDRBrightnessOpt { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
+ (BOOL)hdrAutomaticIdentification { return DKHDRModeShouldDisableEffects() ? NO : %orig; }
%end

#pragma mark - 5. 状态栏隐藏 / 章节要点 / 视频进度条隐藏 / 透明度

static BOOL DKShouldHideStatusBarNow(void) {
    if (DKPrefBool(DKKeyHideStatusBar)) return YES;
    return DKPrefBool(DKKeyFloatClearHideStatusBar) &&
           (DKMusicDiscIsCleanMode() || (hideButton && hideButton.isElementsHidden));
}

%hook AWEFeedRootViewController
- (BOOL)prefersStatusBarHidden { return DKShouldHideStatusBarNow() ? YES : %orig; }
%end

%hook IESLiveAudienceViewController
- (BOOL)prefersStatusBarHidden { return DKShouldHideStatusBarNow() ? YES : %orig; }
%end

%hook AFDPureModePageContainerViewController
- (BOOL)prefersStatusBarHidden { return DKShouldHideStatusBarNow() ? YES : %orig; }
%end

%hook AWEFullPageFeedNewContainerViewController
- (BOOL)prefersStatusBarHidden { return DKShouldHideStatusBarNow() ? YES : %orig; }
%end

%hook AWEFeedProgressSlider
- (void)setAlpha:(CGFloat)alpha {
    if (DKPrefBool(DKKeyHideVideoProgress)) {
        %orig(0.0);
        return;
    }
    %orig;
}
%end

%hook AWEElementStackView
- (void)setAlpha:(CGFloat)alpha {
    NSInteger pct = DKPrefInteger(DKKeyGlobalTransparency);
    if (pct >= 10 && pct < 100 && !DKMusicDiscIsCleanMode()) {
        %orig(alpha * ((CGFloat)pct / 100.0));
        return;
    }
    %orig;
}
%end

%hook AWEAwemeModel

- (NSArray *)chapterList {
    return DKPrefBool(DKKeyHideChapterPoints) ? @[] : %orig;
}

- (NSString *)cityCode {
    NSString *city = DKResolvedVirtualLocationText();
    return city ?: %orig;
}

- (NSString *)ipAttribution {
    NSString *city = DKResolvedVirtualLocationText();
    return city ?: %orig;
}

%end

#pragma mark - 6. 评论精准时间 / 复制评论文案 / 长按复制个人简介

static NSDateFormatter *DKExactTimeFormatter(void) {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [NSDateFormatter new];
        fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    });
    return fmt;
}

%hook YYLabel

- (void)setAttributedText:(NSAttributedString *)attributedText {
    if (!DKPrefBool(DKKeyCommentExactTime) || !attributedText.length) {
        %orig;
        return;
    }
    NSString *plain = attributedText.string;
    static NSRegularExpression *regex = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"^(\\d{10,13})" options:0 error:nil];
    });
    NSTextCheckingResult *match = [regex firstMatchInString:plain options:0 range:NSMakeRange(0, plain.length)];
    if (!match) {
        %orig;
        return;
    }
    NSString *tsStr = [plain substringWithRange:[match rangeAtIndex:1]];
    NSTimeInterval ts = tsStr.doubleValue;
    if (tsStr.length == 13) ts /= 1000.0;
    NSString *formatted = [DKExactTimeFormatter() stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
    if (formatted.length == 0) {
        %orig;
        return;
    }
    NSMutableAttributedString *mutableAttr = [attributedText mutableCopy];
    [mutableAttr replaceCharactersInRange:[match rangeAtIndex:1] withString:formatted];
    %orig(mutableAttr);
}

- (void)layoutSubviews {
    %orig;
    if (!DKPrefBool(DKKeyHideChapterPoints)) return;
    NSString *acc = [self.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([acc isEqualToString:@"章节要点"] || [self.text isEqualToString:@"章节要点"]) {
        self.hidden = YES;
        if (self.superview && CGRectGetHeight(self.superview.bounds) <= 44.0) {
            self.superview.hidden = YES;
        }
    }
}

%end

%group DKExtCommentExactTimeLabelGroup
%hook AWECommentSwiftBizUI_CommentInteractionBaseLabel
- (void)layoutSubviews {
    %orig;
    if (DKPrefBool(DKKeyHideChapterPoints) && [self isKindOfClass:UILabel.class]) {
        UILabel *lbl = (UILabel *)self;
        if ([[lbl.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] isEqualToString:@"章节要点"]) {
            lbl.hidden = YES;
        }
    }
}
%end
%end

%group DKExtCommentCopyGroup
%hook _TtC33AWECommentLongPressPanelSwiftImpl32CommentLongPressPanelCopyElement
- (void)elementTapped {
    if (!DKPrefBool(DKKeyCommentCopyMusicText)) {
        %orig;
        return;
    }
    id ctx = DKSafeObjKVC(self, @"commentPageContext");
    id comment = DKSafeObjKVC(ctx, @"selectdComment") ?: DKSafeObjKVC(DKSafeObjKVC(ctx, @"params"), @"selectdComment");
    NSString *text = DKSafeObjKVC(comment, @"content");
    if (text.length == 0) {
        %orig;
        return;
    }
    UIPasteboard.generalPasteboard.string = text;
    [DKShimUtils showToast:@"已复制评论内容"];
}
%end
%end

%hook AWEProfileMentionLabel

- (void)layoutSubviews {
    %orig;
    if (!DKPrefBool(DKKeyLongPressCopyBio) || ![self isKindOfClass:UIView.class]) return;
    UIView *selfView = (UIView *)self;
    BOOL hasLP = NO;
    for (UIGestureRecognizer *g in selfView.gestureRecognizers) {
        if ([g isKindOfClass:UILongPressGestureRecognizer.class] && [g.name isEqualToString:@"DKCopyBioLP"]) {
            hasLP = YES;
            break;
        }
    }
    if (!hasLP) {
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dk_copyBioLongPress:)];
        lp.name = @"DKCopyBioLP";
        lp.minimumPressDuration = 0.5;
        selfView.userInteractionEnabled = YES;
        [selfView addGestureRecognizer:lp];
    }
}

%new
- (void)dk_copyBioLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSString *text = DKSafeObjKVC(self, @"text");
    if (text.length > 0) {
        UIPasteboard.generalPasteboard.string = text;
        [DKShimUtils showToast:@"个人简介已复制"];
    }
}

%end

#pragma mark - 7. 禁用首页刷新 / 个人主页默认作品 / 直播 PCDN 与默认画质 / 青少年弹窗 / 虚拟属地展示

%hook AWENormalModeTabBar
- (void)layoutSubviews {
    %orig;
    if (!DKPrefBool(DKKeyDisableHomeRefresh)) return;
    Class btnCls = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    for (UIView *sub in self.subviews) {
        if (btnCls && [sub isKindOfClass:btnCls] && [sub.accessibilityLabel isEqualToString:@"首页"]) {
            NSInteger status = [DKSafeObjKVC(sub, @"status") integerValue];
            sub.userInteractionEnabled = (status != 2);
        }
    }
}
%end

%hook AWENormalModeTabBarGeneralButton
- (BOOL)enableRefresh {
    if (DKPrefBool(DKKeyDisableHomeRefresh) && [self.accessibilityLabel isEqualToString:@"首页"]) {
        return NO;
    }
    return %orig;
}
%end

%hook AWEUserTabListModel
- (NSInteger)profileLandingTab {
    return DKPrefBool(DKKeyDefaultEnterWorks) ? 0 : %orig;
}
%end

%hook HTSLiveStreamPcdnManager
+ (void)start {
    if (!DKPrefBool(DKKeyDisableLivePCDN)) %orig;
}
+ (void)configAndStartLiveIO {
    if (!DKPrefBool(DKKeyDisableLivePCDN)) %orig;
}
%end

%hook IESLiveLaunchTaskPcdn
- (void)excute {
    if (!DKPrefBool(DKKeyDisableLivePCDN)) %orig;
}
%end

%hook HTSLiveStreamQualityFragment
- (void)setupStreamQuality:(id)arg1 {
    %orig;
    NSInteger idx = DKPrefInteger(DKKeyLiveDefaultQuality);
    if (idx <= 0) return;
    NSArray<NSString *> *targets = @[@"", @"蓝光", @"超清", @"高清", @"标清"];
    if (idx >= (NSInteger)targets.count) return;
    NSString *wanted = targets[idx];
    NSArray *qualities = nil;
    if ([self respondsToSelector:@selector(streamQualityArray)]) {
        qualities = ((id (*)(id, SEL))objc_msgSend)(self, @selector(streamQualityArray));
    } else if ([self respondsToSelector:@selector(getQualities)]) {
        qualities = ((id (*)(id, SEL))objc_msgSend)(self, @selector(getQualities));
    }
    SEL selectSel = NSSelectorFromString(@"switchToQuality:completion:");
    SEL altSel = NSSelectorFromString(@"selectStreamQuality:");
    for (id q in qualities) {
        NSString *name = DKSafeObjKVC(q, @"name");
        if ([name isKindOfClass:NSString.class] && [name containsString:wanted]) {
            if ([self respondsToSelector:altSel]) {
                @try { ((void (*)(id, SEL, id))objc_msgSend)(self, altSel, q); } @catch (__unused NSException *e) {}
            } else if ([self respondsToSelector:selectSel]) {
                @try { ((void (*)(id, SEL, id, id))objc_msgSend)(self, selectSel, q, nil); } @catch (__unused NSException *e) {}
            }
            break;
        }
    }
}
%end

%hook AWETeenModeAlertView
- (BOOL)show { return DKPrefBool(DKKeyHideTeenMode) ? NO : %orig; }
%end

%hook AWETeenModeSimpleAlertView
- (BOOL)show { return DKPrefBool(DKKeyHideTeenMode) ? NO : %orig; }
%end

%hook AWEPlayInteractionTimestampElement
- (void)layoutElementView {
    %orig;
    NSString *city = DKResolvedVirtualLocationText();
    if (!city.length) return;
    UILabel *lbl = self.timestampLabel;
    if ([lbl isKindOfClass:UILabel.class]) {
        if (lbl.attributedText.length > 0 && [lbl.attributedText.string containsString:@"IP属地："]) {
            NSRange range = [lbl.attributedText.string rangeOfString:@"IP属地："];
            NSMutableAttributedString *attr = [lbl.attributedText mutableCopy];
            [attr replaceCharactersInRange:NSMakeRange(NSMaxRange(range), attr.length - NSMaxRange(range)) withString:city];
            lbl.attributedText = attr;
        } else if (lbl.text.length > 0 && [lbl.text containsString:@"IP属地："]) {
            NSRange range = [lbl.text rangeOfString:@"IP属地："];
            lbl.text = [[lbl.text substringToIndex:NSMaxRange(range)] stringByAppendingString:city];
        }
    }
}
%end

#pragma mark - 8. 双击菜单 & 关闭双击点赞

static void DKPresentCustomDoubleTapMenu(AWEPlayInteractionViewController *vc) {
    id aweme = DKSafeObjKVC(vc, @"model") ?: DKSafeObjKVC(vc, @"awemeModel");
    if (!aweme) return;
    UIWindowScene *scene = (id)(vc.view.window.windowScene ?: [DKShimUtils getActiveWindow].windowScene);
    UIViewController *presenter = vc;
    while (presenter.presentedViewController && !presenter.presentedViewController.isBeingDismissed) {
        presenter = presenter.presentedViewController;
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"快捷操作" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.popoverPresentationController.sourceView = vc.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);

    [sheet addAction:[UIAlertAction actionWithTitle:@"无水印保存作品" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSDictionary *dict = DKResolveAweme(aweme);
        NSArray<DKMediaSaveItem *> *items = DKSelectAwemeIsAlbum(dict)
            ? DKSelectAlbumItems(dict, YES)
            : (DKSelectAwemeMain(dict) ? @[DKSelectAwemeMain(dict)] : @[]);
        if (items.count > 0) {
            DKMediaLibrarySetPendingAlbumDescription(DKMediaBuildAlbumDescription(aweme));
            DKMediaSaveRun(items, @"双击菜单·保存", scene);
        } else {
            [DKShimUtils showToast:@"未解析到可保存媒体"];
        }
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"保存原声音频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        DKMediaSaveItem *music = DKSelectAwemeMusic(DKResolveAweme(aweme));
        if (music) {
            DKMediaSaveRun(@[music], @"双击菜单·原声", scene);
        } else {
            [DKShimUtils showToast:@"当前作品无可用原声"];
        }
    }]];

    NSString *parseURL = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyParseApiURL];
    if (DKPrefBool(DKKeyParseApiDownload) && parseURL.length > 0) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"接口解析下载" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            DKParseAndDownloadAweme(aweme);
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"复制完整文案" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSString *desc = DKSafeObjKVC(aweme, @"descriptionString") ?: DKSafeObjKVC(aweme, @"itemTitle");
        if (desc.length > 0) {
            UIPasteboard.generalPasteboard.string = desc;
            [DKShimUtils showToast:@"文案已复制"];
        } else {
            [DKShimUtils showToast:@"当前作品无文案"];
        }
    }]];

    if ([vc respondsToSelector:@selector(performCommentAction)]) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"打开评论区" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            @try { ((void (*)(id, SEL))objc_msgSend)(vc, @selector(performCommentAction)); } @catch (__unused NSException *e) {}
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:sheet animated:YES completion:nil];
}

%hook AWEPlayInteractionViewController

- (void)onPlayer:(id)player didDoubleClick:(id)event {
    if (!DKPrefBool(DKKeyDoubleTapOpenComment)) {
        if (DKPrefBool(DKKeyDoubleTapMenu)) {
            DKPresentCustomDoubleTapMenu(self);
            return;
        }
        if (DKPrefBool(DKKeyDisableDoubleTapLike)) {
            return;
        }
    }
    %orig;
}

- (void)onVideoPlayerViewDoubleClicked:(id)event {
    if (!DKPrefBool(DKKeyDoubleTapOpenComment)) {
        if (DKPrefBool(DKKeyDoubleTapMenu)) {
            DKPresentCustomDoubleTapMenu(self);
            return;
        }
        if (DKPrefBool(DKKeyDisableDoubleTapLike)) {
            return;
        }
    }
    %orig;
}

%end

#pragma mark - 9. 摇一摇导出视图树 & 双指长按快捷呼出统一设置

%hook UIWindow

- (instancetype)initWithFrame:(CGRect)frame {
    UIWindow *win = %orig;
    if (win) {
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:win action:@selector(dk_doubleFingerSettingsLP:)];
        lp.numberOfTouchesRequired = 2;
        lp.minimumPressDuration = 0.65;
        [win addGestureRecognizer:lp];
    }
    return win;
}

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && DKPrefBool(DKKeyShakeExportViewTree)) {
        UIWindow *target = [DKShimUtils getActiveWindow] ?: self;
        NSMutableString *tree = [NSMutableString string];
        DKBuildViewTreeString(target, tree, 0);
        if (tree.length > 0) {
            UIPasteboard.generalPasteboard.string = tree;
            [DKShimUtils showToast:[NSString stringWithFormat:@"视图树已复制 (%lu 字)", (unsigned long)tree.length]];
        }
    }
}

%new
- (void)dk_doubleFingerSettingsLP:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || !DKPrefBool(DKKeyDoubleFingerSettings)) return;
    UIViewController *top = self.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    if (top) {
        DKSettingsOpenMain(top);
    }
}

%end

#pragma mark - 构造器与设置注册

%ctor {
    DKSettingsRegister(DKKeyEnableLoginBypass, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyEnableLoginBypass, @"免登录浏览与多开分身防风控",
            @"未登录时屏蔽强制登录弹窗、更新阻断与 GF/Dtrait 风控指纹上报（重启生效最佳）");
    });
    DKSettingsRegister(DKKeyBlockAppUpdate, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyBlockAppUpdate, @"屏蔽抖音版本升级弹窗",
            @"阻断版本更新检查弹窗与强制升级工作流");
    });
    DKSettingsRegister(DKKeyDisableProfileVisitUpload, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableProfileVisitUpload, @"屏蔽主页访客记录上报",
            @"访问他人主页时不上传访客访问足迹");
    });
    DKSettingsRegister(DKKeyDisableAwemeViewUpload, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableAwemeViewUpload, @"屏蔽作品浏览记录上报",
            @"观看朋友/熟人作品时不上传视频已阅/浏览记录");
    });

    DKSettingsRegister(DKKeyEnableAutoPlayNext, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyEnableAutoPlayNext, @"启用自动连播开关",
            @"开启全场景/详情页自动连播下一个视频能力");
    });
    DKSettingsRegister(DKKeyEnableBackgroundListen, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyEnableBackgroundListen, @"后台与锁屏听视频",
            @"允许切到后台后继续维持音频播放");
    });
    DKSettingsRegister(DKKeyDisableCastVPNCheck, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableCastVPNCheck, @"投屏忽略 VPN 状态检测",
            @"在开启代理或 VPN 时仍允许正常局域网投屏");
    });
    DKSettingsRegister(DKKeyHighestVideoQuality, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHighestVideoQuality, @"强制视频最高码率播放",
            @"自动优先选择服务器下发的最高码率视频流");
    });
    DKSettingsRegister(DKKeyHDRMode, ^AWESettingItemModel * {
        return DKSettingsOnChange(DKMakeChoice(DKKeyHDRMode, @"HDR 视频模式",
            @[@"默认保持", @"全局屏蔽 HDR 高亮渲染", @"过滤纯 HDR 作品"]), ^{
            DKFilterPreferencesChanged();
        });
    });
    DKSettingsRegister(DKKeyHideStatusBar, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHideStatusBar, @"常驻隐藏顶部状态栏",
            @"在推荐页、详情页及直播间内隐藏系统时间与电池状态栏");
    });
    DKSettingsRegister(DKKeyHideChapterPoints, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHideChapterPoints, @"隐藏视频章节要点与分段",
            @"隐藏视频文案旁的「章节要点」按钮并移除进度条分段节点");
    });
    DKSettingsRegister(DKKeyHideVideoProgress, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHideVideoProgress, @"完全隐藏原生视频进度条",
            @"将原生底部滑动进度条透明隐藏");
    });
    DKSettingsRegister(DKKeyCommentExactTime, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyCommentExactTime, @"评论显示精确年月日时间",
            @"将评论/发布时间戳格式化为完整的 YYYY-MM-DD HH:mm:ss");
    });
    DKSettingsRegister(DKKeyShowExactInteractionCounts, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyShowExactInteractionCounts, @"显示点赞/评论/分享完整数字",
            @"将超过 1 万的「1.2w」还原为精确整数数字");
    });
    DKSettingsRegister(DKKeyCommentPausePlayback, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyCommentPausePlayback, @"展开评论区时自动暂停视频",
            @"打开评论面板无感暂停播放，收起评论后自动恢复");
    });
    DKSettingsRegister(DKKeyCommentBlurCompat, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyCommentBlurCompat, @"评论区毛玻璃兼容回退",
            @"当系统低于 iOS 26 或未开液态玻璃时启用可调透明度毛玻璃评论区");
    });
    DKSettingsRegister(DKKeyGlobalTransparency, ^AWESettingItemModel * {
        return DKMakePercentSlider(DKKeyGlobalTransparency, @"全局透明叠加/毛玻璃浓度",
            @"控制右侧元素叠层与评论毛玻璃透明度（100% 为不透明默认）", 100, nil);
    });
    DKSettingsRegister(DKKeyDisableDoubleTapLike, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableDoubleTapLike, @"关闭双击视频点赞",
            @"防止滑屏或点击时误触发双击点赞红心");
    });
    DKSettingsRegister(DKKeyDoubleTapMenu, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDoubleTapMenu, @"双击弹出自定义快捷菜单",
            @"双击视频弹出保存/原声/解析下载/复制文案快捷菜单（优先于禁用双击）");
    });
    DKSettingsRegister(DKKeyDisableHomeRefresh, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableHomeRefresh, @"屏蔽点击底栏「首页」刷新",
            @"在首页时禁用再次点击首页 Tab 触发的强制下拉刷新");
    });
    DKSettingsRegister(DKKeyDefaultEnterWorks, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDefaultEnterWorks, @"他人主页默认停留在「作品」",
            @"打开他人主页时强制默认进入作品页而非自动进入商品橱窗");
    });
    DKSettingsRegister(DKKeyDisableLivePCDN, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableLivePCDN, @"屏蔽直播 PCDN 后台上传",
            @"阻断直播模块 PCDN P2P 后台带宽占用与启动任务");
    });
    DKSettingsRegister(DKKeyLiveDefaultQuality, ^AWESettingItemModel * {
        return DKMakeChoice(DKKeyLiveDefaultQuality, @"直播默认清晰度",
            @[@"自动（默认）", @"蓝光", @"超清", @"高清", @"标清"]);
    });
    DKSettingsRegister(DKKeyHideTeenMode, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHideTeenMode, @"隐藏青少年模式提示弹窗",
            @"自动拦截首次/定期弹出的青少年模式引导窗");
    });
    DKSettingsRegister(DKKeyShakeExportViewTree, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyShakeExportViewTree, @"摇一摇导出界面视图树",
            @"调试工具：摇晃手机自动遍历当前窗口视图树并复制到剪贴板");
    });
    DKSettingsRegister(DKKeyDoubleFingerSettings, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDoubleFingerSettings, @"双指长按任意界面呼出设置",
            @"双指长按屏幕 0.65 秒直接弹出抖音助手统一设置面板");
    });
    DKSettingsRegister(DKKeyVirtualLocationEnabled, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyVirtualLocationEnabled, @"自定义虚拟 IP 属地展示",
            @"覆盖作品角标与时间元素中显示的属地文案");
    });
    DKSettingsRegister(DKKeyVirtualLocationCity, ^AWESettingItemModel * {
        return DKMakeTextInput(DKKeyVirtualLocationCity, @"虚拟属地名称或城市编码",
            @"例如 北京 / 上海 / 日本 / 110100", 40);
    });
    DKSettingsRegister(DKKeyCommentCopyMusicText, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyCommentCopyMusicText, @"长按评论面板一键复制原文案",
            @"点击长按面板「复制」直接静默写入剪贴板并提示");
    });
    DKSettingsRegister(DKKeyLongPressCopyBio, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyLongPressCopyBio, @"长按复制他人主页个人简介",
            @"在用户主页长按个人简介区域快速复制全文");
    });
    DKSettingsRegister(DKKeySaveAlbumDescription, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeySaveAlbumDescription, @"保存媒体写入作品描述元数据",
            @"保存图片/视频到系统相册时写入作者、文案与发布时间到 EXIF/MP4 描述字段");
    });
    DKSettingsRegister(DKKeyParseApiURL, ^AWESettingItemModel * {
        return DKMakeTextInput(DKKeyParseApiURL, @"第三方解析接口前缀 URL",
            @"https://api.example.com/parse?url=", 200);
    });
    DKSettingsRegister(DKKeyParseApiDownload, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyParseApiDownload, @"双击菜单显示「接口解析下载」",
            @"开启双击菜单并在接口解析可用时提供解析下载入口");
    });
    DKSettingsRegister(DKKeyOriginalQualityAPI, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyOriginalQualityAPI, @"原画接口",
            @"开启后通过 snssdk 原画接口获取无水印最高画质视频；需配合「接口解析下载」使用");
    });
    DKSettingsRegister(DKKeyQualitySelector, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyQualitySelector, @"多画质选择器",
            @"在视频详情页显示 4K/2K/1080p/720p/540p 等可选画质");
    });

    Class exactTimeCls = objc_getClass("AWECommentSwiftBizUI.CommentInteractionBaseLabel");
    if (exactTimeCls) {
        %init(DKExtCommentExactTimeLabelGroup, AWECommentSwiftBizUI_CommentInteractionBaseLabel = exactTimeCls);
    }
    Class copyElCls = objc_getClass("AWECommentLongPressPanelSwiftImpl.CommentLongPressPanelCopyElement");
    if (copyElCls) {
        %init(DKExtCommentCopyGroup, _TtC33AWECommentLongPressPanelSwiftImpl32CommentLongPressPanelCopyElement = copyElCls);
    }
    %init;
}
