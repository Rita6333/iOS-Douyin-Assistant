#import "DKLicense.h"
#import "DKRuntimeLoadGuard.h"
// DKHelperPrivacyHooks.xm — 整合 DouyinHelper 2.3-4 隐私防检测、聊天免打扰/防阅后即焚、越狱屏蔽、下载解锁与交互增强。

#import "DKColorHex.h"
#import "DKColorScheme.h"
#import "DKContentFilter.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <objc/message.h>
#import <objc/runtime.h>

static BOOL DKHShouldSuppressJailbreak(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:DKKeyJailbreakBypass];
}

static BOOL DKHIsJailbreakPath(NSString *path) {
    if (path.length == 0 || [path characterAtIndex:0] != '/') return NO;
    if (![path hasPrefix:@"/Applications"] &&
        ![path hasPrefix:@"/Library"] &&
        ![path hasPrefix:@"/bin"] &&
        ![path hasPrefix:@"/usr"] &&
        ![path hasPrefix:@"/etc"] &&
        ![path hasPrefix:@"/private"] &&
        ![path hasPrefix:@"/var"]) {
        return NO;
    }
    static NSSet<NSString *> *paths;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        paths = [NSSet setWithObjects:
            @"/Applications/Cydia.app",
            @"/Applications/Sileo.app",
            @"/Applications/Zebra.app",
            @"/Library/MobileSubstrate",
            @"/Library/MobileSubstrate/MobileSubstrate.dylib",
            @"/bin/bash",
            @"/bin/sh",
            @"/usr/sbin/sshd",
            @"/usr/bin/sshd",
            @"/usr/bin/ssh",
            @"/usr/libexec/ssh-keysign",
            @"/etc/apt",
            @"/private/var/lib/apt",
            @"/private/var/lib/cydia",
            @"/var/jb",
            @"/var/jb/usr/bin/ssh",
            @"/usr/lib/libhooker.dylib",
            @"/usr/lib/TweakInject",
            nil];
    });
    return [paths containsObject:path] || [path hasPrefix:@"/var/jb/"];
}

static BOOL DKHIsInCommentViewHierarchy(UIView *view) {
    for (UIView *node = view; node; node = node.superview) {
        NSString *clsName = NSStringFromClass(node.class);
        if ([clsName containsString:@"Comment"] && ![clsName containsString:@"Input"]) {
            return YES;
        }
    }
    for (UIResponder *resp = view.nextResponder; resp; resp = resp.nextResponder) {
        if ([resp isKindOfClass:UIViewController.class]) {
            NSString *vcName = NSStringFromClass(resp.class);
            if ([vcName containsString:@"Comment"] && ![vcName containsString:@"Input"]) {
                return YES;
            }
            break;
        }
    }
    return NO;
}

#pragma mark - 隐私：防阅后即焚 / 屏蔽已读 / 屏蔽正在输入 / 屏蔽活跃状态

%hook AWEIMWatchOnceMessageManager

- (void)readFinishWithWatchOnceMessages:(id)messages {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return;
    %orig;
}

- (BOOL)isReadingWatchOnceMessage:(id)message {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return NO;
    return %orig;
}

%end

%hook AWEIMWatchOnceDataManager

- (void)markMessageWatchOnceAlreadyConsume:(id)message messageArray:(id)array complete:(id)complete {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) {
        if (complete) ((void (^)(BOOL))complete)(NO);
        return;
    }
    %orig;
}

%end

%hook AWEIMWatchOnceImageMessage

- (BOOL)rip {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return NO;
    return %orig;
}

- (void)watchEnd {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return;
    %orig;
}

%end

%hook AWEIMWatchOnceVideoMessage

- (BOOL)rip {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return NO;
    return %orig;
}

- (void)watchEnd {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyPreventWatchOnce]) return;
    %orig;
}

%end

%hook TIMXMessageMarkAsReadOperator

- (void)markConversationAsRead:(id)conv
                 tillPullIndex:(long long)pullIndex
                tillBadgeCount:(long long)badgeCount
   tillMuteReadBadgeCountInfos:(id)infos
                  sendToServer:(BOOL)sendToServer
                    completion:(id)completion {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyDisableReadReceipt]) {
        %orig(conv, pullIndex, badgeCount, infos, NO, completion);
        return;
    }
    %orig;
}

%end

%hook TIMXOConversation

- (id)syncedExt {
    id ext = %orig;
    if (![NSUserDefaults.standardUserDefaults boolForKey:DKKeyDisableReadReceipt] ||
        ![ext isKindOfClass:NSDictionary.class]) {
        return ext;
    }
    NSMutableDictionary *copy = [ext mutableCopy];
    [copy removeObjectsForKeys:@[@"read_badge_count", @"readBadgeCount", @"till_badge_count"]];
    return [copy copy];
}

%end

%hook AWEIMInputStateManager

- (void)reportInputStateWithText:(id)text {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyDisableTypingIndicator]) return;
    %orig;
}

%end

%hook AWEIMActiveUserUploader

- (BOOL)checkEnableServerUploadActiveStatus {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyBlockActiveUpload]) return NO;
    return %orig;
}

- (void)updateUserActiveStatusWithEntrance:(id)entrance context:(id)context {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyBlockActiveUpload]) return;
    %orig;
}

- (void)p_updateUserActiveWithContext:(id)context {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyBlockActiveUpload]) return;
    %orig;
}

%end

%hook AWEIMActiveUserManager

+ (void)updateUserActiveStatusWithEntrance:(id)entrance context:(id)context {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyBlockActiveUpload]) return;
    %orig;
}

+ (void)updateUserActiveStatusWithEntrance:(id)entrance extraParams:(id)params context:(id)context completion:(id)completion {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyBlockActiveUpload]) return;
    %orig;
}

%end

#pragma mark - 越狱与环境检测绕过

%hook NSFileManager

- (BOOL)fileExistsAtPath:(NSString *)path {
    if (DKHShouldSuppressJailbreak() && DKHIsJailbreakPath(path)) return NO;
    return %orig;
}

- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory {
    if (DKHShouldSuppressJailbreak() && DKHIsJailbreakPath(path)) {
        if (isDirectory) *isDirectory = NO;
        return NO;
    }
    return %orig;
}

%end

%hook CJPayEnvManager
- (BOOL)isSafeEnv { return DKHShouldSuppressJailbreak() ? YES : %orig; }
- (BOOL)isJailBreak { return DKHShouldSuppressJailbreak() ? NO : %orig; }
- (BOOL)hasJailBreakFiles { return DKHShouldSuppressJailbreak() ? NO : %orig; }
- (BOOL)canOpenCydia { return DKHShouldSuppressJailbreak() ? NO : %orig; }
- (BOOL)canGetAllAppName { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook IESECGetCjInfoDataModel
- (BOOL)isJailbreak { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook ASSStaticInfoCollector
- (BOOL)checkJB { return DKHShouldSuppressJailbreak() ? NO : %orig; }
- (void)reportJBError:(id)err { if (!DKHShouldSuppressJailbreak()) %orig; }
%end

%hook ASSStaticInfoCollectorZZZX
- (BOOL)checkJB { return DKHShouldSuppressJailbreak() ? NO : %orig; }
- (void)reportJBError:(id)err { if (!DKHShouldSuppressJailbreak()) %orig; }
%end

%hook UIDevice
+ (BOOL)btd_isJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook PGLAppEnvironment
+ (BOOL)isJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
+ (BOOL)hasJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook BDADeviceHelper
+ (BOOL)isJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook BUDeviceHelper
+ (BOOL)bu_isJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

%hook TTInstallUtil
+ (BOOL)isJailBroken { return DKHShouldSuppressJailbreak() ? NO : %orig; }
%end

#pragma mark - 媒体保存解锁 / 头像保存 / 原图 / 交换媒体 / 禁进直播 / 隐搜

%hook AWELongVideoControlModel

- (BOOL)allowDownload {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return YES;
    return %orig;
}

- (NSInteger)preventDownloadType {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return 0;
    return %orig;
}

%end

%hook AWEIMAwemeMediaDisplayInteractionViewConfig

- (BOOL)isDownloadEnable {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return YES;
    return %orig;
}

%end

%hook AWECommentMediaDownloadConfigLivePhoto

- (BOOL)needClientWaterMark {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return NO;
    return %orig;
}

- (BOOL)needClientEndWaterMark {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return NO;
    return %orig;
}

- (id)watermarkConfig {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyForceDownloadUnlock]) return nil;
    return %orig;
}

%end

%hook AFDProfileAvatarFunctionManager
- (BOOL)shouldShowSaveAvatarItem {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeySaveAvatarEnabled]) return YES;
    return %orig;
}
%end

%hook AWEProfileAvatarFunctionManager
- (BOOL)shouldShowSaveAvatarItem {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeySaveAvatarEnabled]) return YES;
    return %orig;
}
%end

%hook AWEIMPhotoPickerFunctionModel

- (BOOL)isSelected {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyAutoSelectOriginalPhoto]) {
        @try {
            id title = [self valueForKey:@"title"];
            if (![title isKindOfClass:NSString.class] || [title containsString:@"原图"]) {
                return YES;
            }
        } @catch (__unused NSException *e) {
            return YES;
        }
    }
    return %orig;
}

%end

%hook AWELiveGuideElement

- (BOOL)enableAutoEnterRoom {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyDisableAutoEnterLive]) return NO;
    return %orig;
}

- (BOOL)enableNewAutoEnter {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyDisableAutoEnterLive]) return NO;
    return %orig;
}

%end

%hook AWEIMMessageTabSearchComponent
- (void)layoutSubviews {
    %orig;
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyHideIMSearch] &&
        [self isKindOfClass:UIView.class]) {
        ((UIView *)self).hidden = YES;
    }
}
%end

%hook AWEIMSearchHomeViewController
- (void)viewDidLoad {
    %orig;
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyHideIMSearch]) {
        self.view.hidden = YES;
    }
}
%end

%hook AWEIMExchangeAnswerMessage
- (BOOL)unlocked {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyExchangeMediaUnlock]) return YES;
    return %orig;
}
%end

%hook AWEIMExchangeVideoMessage
- (BOOL)isExchangeVideoFinish {
    if ([NSUserDefaults.standardUserDefaults boolForKey:DKKeyExchangeMediaUnlock]) return YES;
    return %orig;
}
%end

#pragma mark - 额外穿山甲/激励弹窗广告拦截 (联动 DKKeyFilterAds)

%hook CSJSkipButton
- (void)setHidden:(BOOL)hidden {
    if (DKPrefBool(DKKeyFilterAds)) {
        %orig(NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([self isKindOfClass:UIButton.class]) {
                [(UIButton *)self sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
        });
        return;
    }
    %orig;
}
%end

%hook STAd_SplashAdSkipButton
- (void)setHidden:(BOOL)hidden {
    if (DKPrefBool(DKKeyFilterAds)) {
        %orig(NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([self isKindOfClass:UIButton.class]) {
                [(UIButton *)self sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
        });
        return;
    }
    %orig;
}
%end

%hook BDARVLynxAlert
- (void)didMoveToWindow {
    %orig;
    if (DKPrefBool(DKKeyFilterAds) && [self isKindOfClass:UIView.class]) {
        ((UIView *)self).hidden = YES;
        [((UIView *)self) removeFromSuperview];
    }
}
%end

%hook AwemeAdManager
- (void)showAd {
    if (DKPrefBool(DKKeyFilterAds)) return;
    %orig;
}
%end

#pragma mark - 评论字体自定义颜色

%hook YYLabel

- (void)setAttributedText:(NSAttributedString *)attributedText {
    if (![NSUserDefaults.standardUserDefaults boolForKey:DKKeyCommentFontColorEnabled] ||
        !attributedText.length || !DKHIsInCommentViewHierarchy((UIView *)self)) {
        %orig;
        return;
    }
    NSString *hex = DKColorSchemeStoredColor(DKKeyCommentFontColor, NO);
    UIColor *color = DKColorSchemePalette(DKColorSchemeFixed, hex, nil, 0).firstObject;
    if (!color) {
        %orig;
        return;
    }
    NSMutableAttributedString *mutableAttr = [attributedText mutableCopy];
    [mutableAttr addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(0, mutableAttr.length)];
    %orig(mutableAttr);
}

%end

#pragma mark - 运行时签名的粉丝灯牌与语音时长覆盖

static NSInteger (*gOrigFansLevel)(id, SEL);
static NSInteger DKHCustomFansLevel(id self, SEL _cmd) {
    NSInteger level = [NSUserDefaults.standardUserDefaults integerForKey:DKKeyFakeFansClubLevel];
    if (level > 0) return level;
    return gOrigFansLevel ? gOrigFansLevel(self, _cmd) : 0;
}

static void (*gOrigVoiceSetDurationLL)(id, SEL, long long);
static void DKHCustomVoiceDurationLL(id self, SEL _cmd, long long duration) {
    NSInteger sec = [NSUserDefaults.standardUserDefaults integerForKey:DKKeyVoiceCustomDuration];
    if (sec > 0 && gOrigVoiceSetDurationLL) {
        gOrigVoiceSetDurationLL(self, _cmd, (long long)sec);
        return;
    }
    if (gOrigVoiceSetDurationLL) gOrigVoiceSetDurationLL(self, _cmd, duration);
}

static void (*gOrigVoiceSetDurationD)(id, SEL, double);
static void DKHCustomVoiceDurationD(id self, SEL _cmd, double duration) {
    NSInteger sec = [NSUserDefaults.standardUserDefaults integerForKey:DKKeyVoiceCustomDuration];
    if (sec > 0 && gOrigVoiceSetDurationD) {
        gOrigVoiceSetDurationD(self, _cmd, (double)sec);
        return;
    }
    if (gOrigVoiceSetDurationD) gOrigVoiceSetDurationD(self, _cmd, duration);
}

static IMP DKHReplaceMethod(Class cls, Method m, SEL sel, IMP replacement) {
    IMP existing = method_getImplementation(m);
    if (existing == replacement) return existing;
    IMP previous = class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    return previous ?: existing;
}

static void DKHInstallTypedRuntimeHooks(void) {
    @try {
        Class fansCls = objc_getClass("IESLivePrivilegeEntranceProfileViewModel");
        if (fansCls) {
            Method m = class_getInstanceMethod(fansCls, @selector(fansclubLevel));
            const char *enc = m ? method_getTypeEncoding(m) : NULL;
            if (m && enc && enc[0] != '\0') {
                NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:enc];
                const char r = sig.methodReturnType[0];
                if (sig.numberOfArguments == 2 && (r == 'q' || r == 'Q' || r == 'i' || r == 'I')) {
                    gOrigFansLevel = (NSInteger (*)(id, SEL))DKHReplaceMethod(fansCls, m, @selector(fansclubLevel), (IMP)DKHCustomFansLevel);
                }
            }
        }
    } @catch (__unused NSException *e) {}

    @try {
        Class voiceCls = objc_getClass("AWEIMMessageAudioContent");
        if (voiceCls) {
            Method m = class_getInstanceMethod(voiceCls, @selector(setDuration:));
            const char *enc = m ? method_getTypeEncoding(m) : NULL;
            if (m && enc && enc[0] != '\0') {
                NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:enc];
                if (sig.numberOfArguments == 3 && sig.methodReturnType[0] == 'v') {
                    const char arg = [sig getArgumentTypeAtIndex:2][0];
                    if (arg == 'q' || arg == 'Q' || arg == 'i' || arg == 'l') {
                        gOrigVoiceSetDurationLL = (void (*)(id, SEL, long long))DKHReplaceMethod(voiceCls, m, @selector(setDuration:), (IMP)DKHCustomVoiceDurationLL);
                    } else if (arg == 'd' || arg == 'f') {
                        gOrigVoiceSetDurationD = (void (*)(id, SEL, double))DKHReplaceMethod(voiceCls, m, @selector(setDuration:), (IMP)DKHCustomVoiceDurationD);
                    }
                }
            }
        }
    } @catch (__unused NSException *e) {}
}

static DKColorSample *DKHelperCommentColorSample(void) {
    DKColorSample *sample = [DKColorSample new];
    sample.text = @"这是一条自定义颜色的评论示例";
    sample.alphaEditable = YES;
    return sample;
}

%ctor {
    if (!DKRuntimeLoadGuardShouldInitialize()) return;
    if (!DKLicenseFeaturesEnabledAtLaunch()) return;
    DKSettingsRegister(DKKeyJailbreakBypass, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyJailbreakBypass, @"屏蔽越狱与环境检测",
            @"拦截支付/安全组件、FileExists 及设备越狱状态探测（共 14 项探针）");
    });
    DKSettingsRegister(DKKeyPreventWatchOnce, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyPreventWatchOnce, @"私信防阅后即焚",
            @"阻止上报闪照/视频已阅销毁状态，可反复查看阅后即焚消息");
    });
    DKSettingsRegister(DKKeyDisableReadReceipt, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableReadReceipt, @"屏蔽私信已读回执",
            @"阻断 TIMX 已读标记上传并隐藏未读同步角标字段");
    });
    DKSettingsRegister(DKKeyDisableTypingIndicator, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableTypingIndicator, @"隐藏正在输入状态",
            @"阻止向对方发送私信「对方正在输入...」实时状态");
    });
    DKSettingsRegister(DKKeyBlockActiveUpload, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyBlockActiveUpload, @"隐藏在线活跃状态",
            @"阻止客户端向服务器汇报当前在线活跃时间");
    });
    DKSettingsRegister(DKKeyForceDownloadUnlock, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyForceDownloadUnlock, @"解锁下载限制与评论无水印",
            @"绕过长视频/私信媒体防下载限制，并去除评论实况/图保存水印");
    });
    DKSettingsRegister(DKKeySaveAvatarEnabled, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeySaveAvatarEnabled, @"解锁个人头像直接保存",
            @"在用户头像操作弹窗中强制显示「保存头像」按钮");
    });
    DKSettingsRegister(DKKeyAutoSelectOriginalPhoto, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyAutoSelectOriginalPhoto, @"发送相册自动勾选原图",
            @"打开聊天图片选择器时默认自动选中「原图」");
    });
    DKSettingsRegister(DKKeyDisableAutoEnterLive, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyDisableAutoEnterLive, @"禁止刷到时自动进入直播间",
            @"关闭推荐页直播卡片的自动跳转进入直播间行为");
    });
    DKSettingsRegister(DKKeyHideIMSearch, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyHideIMSearch, @"隐藏消息页搜索栏",
            @"隐藏私信消息列表顶部搜索入口并阻断搜索跳转");
    });
    DKSettingsRegister(DKKeyCommentFontColorEnabled, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyCommentFontColorEnabled, @"自定义评论区字体颜色",
            @"开启后使用下方选择的颜色渲染评论列表文字");
    });
    DKSettingsRegister(DKKeyCommentFontColor, ^AWESettingItemModel * {
        return DKMakeColorPicker(DKKeyCommentFontColor, @"选择评论文字颜色", DKHelperCommentColorSample());
    });
    DKSettingsRegister(DKKeyFakeFansClubLevel, ^AWESettingItemModel * {
        return DKMakeUnitSlider(DKKeyFakeFansClubLevel, @"本地伪装粉丝灯牌等级",
            @"0 为保持真实等级；1-20 仅在本地直播间资料与入场特权界面展示", 0, 20, 0, @"级", nil);
    });
    DKSettingsRegister(DKKeyVoiceCustomDuration, ^AWESettingItemModel * {
        return DKMakeUnitSlider(DKKeyVoiceCustomDuration, @"伪装发送语音显示秒数",
            @"0 为保持真实时长；设置后将改写新建私信语音消息的展示秒数", 0, 600, 0, @"秒", nil);
    });
    DKSettingsRegister(DKKeyExchangeMediaUnlock, ^AWESettingItemModel * {
        return DKMakeSwitch(DKKeyExchangeMediaUnlock, @"免交换查看私信交换媒体",
            @"将私信「问答/交换看图视频」消息标记为已解锁状态");
    });

    DKHInstallTypedRuntimeHooks();
    %init;
}
