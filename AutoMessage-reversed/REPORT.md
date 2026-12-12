# AutoMessage 1.2-3 逆向报告

对象：`com.xuegao.automessage_1.2-3_iphoneos-arm64.deb`
产物：`AutoMessagePlugin.dylib` 1,007,344 字节，arm64 单架构，无 PIE 剥离

---

## 1. 包结构

```
com.xuegao.automessage_1.2-3_iphoneos-arm64.deb
├── control
│     Package:    com.xuegao.automessage
│     Name:       AutoMessage
│     Version:    1.2-3
│     Description: 抖音自动消息发送插件，支持每日自动发送消息
│     Author:     Xuegao        Maintainer: Xuegao
│     Depends:    firmware (>= 5.0), mobilesubstrate
├── var/jb/Library/MobileSubstrate/DynamicLibraries/
│     ├── AutoMessagePlugin.dylib   1,007,344 B
│     └── AutoMessagePlugin.plist   Filter > Bundles:
│                                    com.ss.iphone.ugc.Aweme         （抖音）
│                                    com.ss.iphone.ugc.aweme.lite    （抖音极速版）
```

`var/jb/` 前缀说明这是 rootless 布局（Dopamine / palera1n rootless）。

---

## 2. 二进制结构

| 段/节 | 地址 | 大小 | 说明 |
|---|---|---|---|
| `__TEXT.__text` | 0x4000 | 0x8FDD8 (575 KB) | 全部代码，无第三方静态库 |
| `__TEXT.__objc_methlist` | 0x9E8F8 | 0x3C2C | **相对方法列表**（放在 __TEXT，说明没有绝对指针重定位） |
| `__TEXT.__objc_methname` | 0xA9EF8 | 0xD1EE | selector 名 |
| `__TEXT.__cstring` | 0xBD76C | 0x4138 | C 字符串（含 objc_getClass 的类名） |
| `__TEXT.__ustring` | 0xB70E6 | 0x6686 | 中文文案（UTF-16LE） |
| `__DATA_CONST.__cfstring` | 0xCAD68 | 0xCFA0 | 1,661 条常量字符串 |
| `__DATA_CONST.__objc_classlist` | 0xD7D08 | 0x100 | 32 个类 |
| `__DATA.__objc_selrefs` | 0xE4438 | 0x3448 | 1,673 个 selector 引用 |

链接依赖（`LC_LOAD_DYLIB`）：

```
/usr/lib/libobjc.A.dylib
/System/Library/Frameworks/Foundation.framework/Foundation
/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation
/System/Library/Frameworks/UIKit.framework/UIKit
/usr/lib/libc++.1.dylib          /usr/lib/libSystem.B.dylib
/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics
/System/Library/Frameworks/QuartzCore.framework/QuartzCore
```

**关键点：没有 CydiaSubstrate，没有 MobileSubstrate，没有 MSHookMessageEx。**
整个插件不依赖 Logos / Theos 的 hook 机制，全部用手写 Objective-C 运行时 API（`class_copyMethodList` / `method_getImplementation` / `method_setImplementation` / `class_addMethod`）自己实现的 swizzle。
导入表 203 项，全是系统符号，没有捆绑第三方库（对比同作者另一款助手静态链了完整 OpenSSL + FFmpeg，这一款干净得多）。

符号未剥离：`objc_methname` 和类名全在，所以能按类/方法逐条还原。

---

## 3. 钩子引擎（0x11E9C，另有 6 份内联副本）

反汇编出来的逻辑（还原成 C 即 `src/AMRuntime.m` 里的 `AMSwizzle`）：

```c
void AMSwizzle(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls) return;
    for (Class cur = cls; cur; cur = class_getSuperclass(cur)) {
        unsigned count = 0;
        Method *list = class_copyMethodList(cur, &count);
        for (i = 0; i < count; i++) {
            if (method_getName(list[i]) != sel) continue;

            if (cur != cls) {
                // 方法定义在父类：不能改父类（会连累所有子类）
                *original = method_getImplementation(list[i]);
                class_addMethod(cls, sel, replacement, method_getTypeEncoding(list[i]));
            } else {
                // 方法就在本类：直接换实现
                *original = method_setImplementation(list[i], replacement);
            }
            free(list); return;
        }
        free(list);
    }
}
```

和常见 tweak 的区别：它先沿继承链找，命中父类时在**子类补一份**而不是改父类——所以 `UIViewController -viewWillAppear:` 这种 hook 不会波及整个 App。
编译器把这段 helper 复制了 7 份（0x11E9C、0x8E10C、0x8F2C8、0x8F51C、0x90668、0x915A0、0x92384），每个编译单元各一份，这在逆向时表现为"7 个 `class_addMethod` 调用点"。

---

## 4. Hook 点全表（52 处，21 个宿主类）

`artifacts/hooks.csv` 是原始表，这里是按功能分组。

### 4.1 设置入口（3）

| 类 | selector |
|---|---|
| `AWESettingBaseViewController` | `useCardUIStyle` |
| `AWESettingBaseViewController` | `viewModel` |
| `AWESettingsViewModel` | `sectionDataArray` |

`sectionDataArray` 里往第 0 位插一个分组，分组的 cell 点击弹出插件自己的 `AutoMessageSettingView`。

### 4.2 自动发送（8）

| 类 | selector |
|---|---|
| `AppDelegate` | `application:didFinishLaunchingWithOptions:` |
| `TIMXSenderMessageTemplate` | `setContent:` |
| `TIMXSenderMessageTemplate` | `setConversation:` |
| `TIMXSenderMessageTemplate` | `setMessageType:` |
| `TIMXOSendMessage` | `setMessageType:` |
| `TIMXOSendMessage` | `topViewController` |
| `BDXBridgeRequestMethod` | `callWithParamModel:completionHandler:` |
| `AWEIMStreakAchieveServerDataFetcher` | `fetchAchieveServerDataWithRequest:preCompletion:postCompletion:` |

前三个是出站消息模板，用来给自己的消息打标记（去重时区分"我发的"和"对方发的"）；`BDXBridgeRequestMethod` 是抖音 WebView ↔ Native 的桥，用来拦"小火人/宠物"的领奖接口。

### 4.3 宠物喂养 / 亲密度（4）

| 类 | selector |
|---|---|
| `AWEIMStreakAchieveServerDataFetcher` | `fetchAchieveServerDataWithRequest:preCompletion:postCompletion:` |
| `AWEIMStreakServerDataPrefetchComponent` | `p_asyncHandleAchieveServerDataResponse:success:trackDataChangeAfterPageOpen:updateExtKeyAndDataModules:fetchStartTime:dayChangePartUpdateKeyArray:` |
| `BDXBridgeRequestMethod` | `callWithParamModel:completionHandler:` |
| `TIMXOSendMessage` | `topViewController` |

### 4.4 分享面板（视频 → 群组 / 多选转发）（11）

| 类 | selector |
|---|---|
| `AWEIMShareAndForwardAwemeImpl` | `setShareContext:` |
| `AWEIMShareAndForwardAwemeImpl` | `willTransferToShareListVC:` |
| `AWEIMShareAndForwardAwemeImpl` | `shareMessage` |
| `AWEIMShareAndForwardAwemeImpl` | `aweModel` |
| `AWEShareContext` | `setTarget:` |
| `AWEIMShareModel` | `setToSessionID:` |
| `AWESharePanelViewModel` | `setAweme:` |
| `AWESharePanelViewModel` | `setContext:` |
| `AWECommentLongPressPanelAdaptar` | `showLongPressPanelWithParam:config:showSheetCompletion:dismissSheetCompletion:` |
| `AWECommentLongPressPanelAdaptar` | `dismissLongPressPanel:` |
| `AWEIMShareAndForwardCommentShareImpl` / `...EntertainmentCommentShareImpl` / `...HotSpotCommentShareImpl` | `setCommentShareModel:` |

`AWESharePanelViewModel setContext:` 那一处是在原生分享面板右上角塞"发给分组"按钮。

### 4.5 好友分享进推荐流（14）

| 类 | selector |
|---|---|
| `AWEIMEntryService` | `shouldEnableIMUnreadSharedVideoFeature` |
| `AWEIMEntryService` | `shouldEnableIMUnreadSharedVideoShowInFeed:` |
| `AWEIMEntryService` | `showIMUnreadSharedTagInFeedFailedReason:` |
| `AWEIMEntryService` | `showIMFeedUnreadShareTagFailedBaseConditionWithAweme:referString:` |
| `AWEIMEntryService` | `refactorShouldShowUnreadShareWithContext:` |
| `AWEPlayInteractionContext` | `shouldShowIMUnreadShareTag` |
| `AWEPlayInteractionGeneralTagView` | `p_generateAttributeStringWithAttributeString:font:color:trailString:maxWidth:` |
| `AWEPlayInteractionGeneralTagView` | `layoutSubviews` |
| `AWEPlayInteractionTagsElement` | `unreadShareView_willDisplay` / `viewController_willDisplay` / `viewController_didDisplay` / `updateTagsView` |
| `AWEHotListDataController` | `transferAwemeListIfNeededWithArray:isInitFetch:` |
| `AWEAwemePlayVideoViewController` | `prepareForDisplay` |
| `AWEFeedCellViewController` | `prepareForDisplay` |
| `AWEFeedTableViewController` | `viewDidAppear:` |

这一组把"未读的私信分享视频"插到推荐流最前面，并压掉抖音自己那套"未读分享小红点"的失败判定。

### 4.6 侧边栏 / 加号面板 / 长按菜单（6）

| 类 | selector |
|---|---|
| `AFDLeftExtensionPopoverSheetView` | `showForView:sourceRect:direction:` |
| `AFDLeftExtensionPopoverSheetView` | `clickAction:` |
| `AWEIMMessageTabPlusButtonComponent` | `p_showBarPlusList:` |
| `AWEIMCustomMenuComponent` | `msg_showMenuForBubbleFrameInScreen:tapLocationInScreen:menuItemList:moreEmoticon:onCell:extra:` |
| `AWEIMCustomMenuComponent` | `msg_showMenuForBubbleFrameInScreen:tapLocationInScreen:menuItemList:menuPanelOptions:moreEmoticon:onCell:extra:` |
| `AWEIMCustomMenuComponent` | `msg_showMenuForBubbleFrameInScreen:highLocationInScreen:lowLocationInScreen:tryHighLocationFirst:menuItemList:...` |

### 4.7 通用/兜底（6）

`UIViewController -viewWillAppear:` / `-viewDidAppear:`（用来在原生页面出现后补自己的浮层）、
`AWECommentLongPressPanelSwiftImpl.CommentLongPressPanelViewController -viewDidAppear:/ -viewWillDisappear:/ -sg_commentShareGroupTapped`（Swift 类，名字已被 demangle 成 `_TtC33...`）。

---

## 5. 自有类（32 个 / 1,081 个方法）

完整清单见 `artifacts/methods.txt`，这里是按职责分。

| 类 | 方法数 | 职责 |
|---|---|---|
| `AutoMessageManager` | 247 | 核心：配置、今日缓存、占位符、发送、去重、诊断 |
| `PetFeedService` | 175 | 宠物自动喂食 + 亲密度领奖 |
| `MutualFriendsSelectionView` | 70 | 互关好友多选 |
| `FriendShareFeedService` | 69 | 好友分享视频插推荐流 |
| `AutoMessageConfigDetailView` | 68 | 单条配置编辑页 |
| `PetFeedFriendConfigDetailView` | 53 | 喂食对象配置页 |
| `AutoMessageSettingView` | 50 | 设置主页 |
| `ShareGroupListView` / `ShareGroupMemberSelectionView` | 33 / 31 | 分享分组管理 |
| `AutoMessageCustomInputView` / `AutoMessageFormInputView` | 33 / 32 | 自绘输入面板 |
| `AutoMessageSettingsStore` | 29 | 独立的 plist 存储层 |
| `AutoMessageConfig` | 28 | 配置模型 |
| `AMPetFeedSettingsCardViewController` | 24 | 喂食卡片 |
| `AutoMessageAboutDialogView` | 23 | 关于页 |
| `PetFeedContext` / `PetFeedFoodChoice` / `ShareGroup` / `ShareGroupManager` | 17/13/11/11 | 数据模型 |
| `AutoMessageCell` / `AutoMessageToast` / `AMPetFeedTodayLogViewController` | 11/11/15 | 列表单元 / Toast / 今日日志 |
| 其余（`AutoMessageDialogAction`、`AutoMessageFormFieldSpec`、`AutoMessageBackupPickerDelegate`、`AutoMessageImagePickerDelegate`、`AutoMessageGlassUI`、`AutoMessageBottomAlertView`、`AutoMessageActionSheetView`、`AutoMessageSheetAction`、`ShareGroupSender`、`SGVideoSharePanelBridge`、`AutoMessageBackupPickerDelegate`） | 0-8 | 辅助 |

---

## 6. 自动发送链路（核心）

从方法名能完整拼出状态机（`AutoMessageManager`）：

```
AppDelegate 启动
  → [settingsStore boolForKey:@"autoMessageEnabled"]
  → am_scheduleAutoSendCheckWithRetry          重试调度（指数退避）
      → am_isInMidnightSettlePeriod            23:55–00:10 跨零点窗口，跳过
      → isInNoSendTimePeriod                   "不发送时间段"配置
      → checkAndSendTodayMessages
          → am_enabledConfigsForCurrentUser    只取当前登录 uid 的配置
          → am_tryBeginManagerProcessing       全局互斥，防重入
          → 每条配置：
              am_evaluateConfigFullySentTodayForConfig
                → am_evaluateTodayTextSentForConfig   读私信历史，判断今天发过没
                → checkTodayImageSentForConfig        图片按封面 MD5 比对
              am_sendConfiguredPayloadIfNeeded:completion:
                → am_sendTextForConfig
                → am_sendImageForConfig（4 条兜底通道：
                     am_sendAssetsViaOfficialController  → 官方相册控制器
                     am_sendViaAttachmentObjectWithLocalAsset
                     am_sendLocalAssetDirect
                     am_sendSandboxPathImage）
              am_markPayloadSentTodayForConfig       写今日标记
```

几个实现细节值得单独说：

- **去重不是只看本地标记**。`am_evaluateTodayTextSentForConfig` 会真去翻私信记录（`fetchConversationMessages:`），把自己的消息按 `am_messageMatchesConfigPayload:config:fromMe:` 跟模板做匹配；图片则算封面 MD5（`am_imageCoverMD5StoreKeyForConfig`），因为同一个文件发出去后服务端会重新编码，只能比对封面。
- **序号/日期计数是持久化的**：`am_sequenceCounterKeyForConfig`、`am_daysSinceAnchorForConfig:date:`，每成功发一次 `am_incrementSendCounterForConfig`。
- **解析结果当天固定**：`am_saveResolvedMessage:forConfig:dateString:` 把展开后的正文按"配置+日期"存一份，重试时用同一份，避免 `{datetime}` 第二次变成别的时间。
- **凌晨结算期**：`am_isInMidnightSettlePeriod` + `am_secondsUntilMidnightSettleEnds`，跨零点前后不发送，等日期稳定再发。
- **诊断**：`diagnoseTodaySendStatusWithCompletion:` 会报告"今天到底发没发、发了几条、卡在哪一步"，`am_resendConfigsFromDiagnose:` 可以只补发失败的那几条。

---

## 7. 占位符（`am_expandPlaceholdersInText:config:sequenceValue:dateValue:date:` @ 0x21924）

从 `__ustring` 里逐条比对出来的完整集合：

| 类别 | token |
|---|---|
| 整串时间 | `{datetime}` `{date}` `{日期}` `{D}` |
| 年 | `{yyyy}` `{yy}` `{年}` |
| 月 | `{MM}` `{M}` `{月}` |
| 日 | `{dd}` `{day}` `{日}` |
| 时 | `{HH}` `{H}` `{时}` |
| 分 | `{mm}` `{min}` `{分}` |
| 秒 | `{ss}` `{sec}` `{秒}` |
| 星期 | `{weekday}` `{星期}` |
| 对方 | `{name}` `{nickname}` `{username}` `{备注}` |
| 序号 | `{序号}` `{次数}` `{n}` `{N}` `{c}` |
| 天数 | `{d}` |
| 自定义格式 | `{format:yyyy年MM月dd日}` `{time:HH:mm}`（正则 `\{(?:format\|time):([^}]+)\}`） |

`{d}` 是"相对锚点日的天数"（`am_daysSinceAnchorForConfig:date:`），锚点日在配置里存为 `yyyy-MM-dd`。
`{n}` / `{c}` 都是发送序号，`{N}` 同一含义的大写别名。

---

## 8. 设置键（NSUserDefaults，41 个）

完整清单在 `artifacts/strings.txt`，命名分两类：新版 `AutoMessage*` 前缀，和兼容旧版的 `DYYY*` 前缀。

```
AutoMessageConfigs              配置数组（主体数据）
AutoMessageSentCache            今日已发表（uid → 时间戳）
AutoMessageSentTimestamp
AutoMessageLastDate             缓存对应的日期
AutoMessageMyUserId
autoMessageEnabled              总开关
AutoMessageNoSendTime / AutoMessageNoSendTimes    免打扰时段
AutoMessagePetFeedEnabled       喂食总开关
AutoMessagePetFeedFrequency     频率：每日一次 / 每次重启
AutoMessagePetFeedDefaultReplyEnabled / ...Content
AutoMessagePetFeedTodayRecords  今日记录
AutoMessageShareGroups          分组数据
AutoMessageFriendShareFeedEnabled / ...Friends / ...Scan / ...Clear
AutoMessageSendDiagnose         诊断入口
AutoMessageBackupRestore        备份恢复
AutoMessagePluginMainSettings   设置主页注册键
DYYYEnableAutoMessage / DYYYSendMessage   旧版兼容键
idQueryKeyword / AutoMessageIDQueryKeyword
```

`AutoMessageSettingsStore`（29 个方法）是独立的一层：它不走 NSUserDefaults，而是自己维护一个 plist（`initPrivate` / `prepareFileURL` / `loadRootFromDisk` / `am_syncOnStoreQueue:`），带串行队列同步——说明作者踩过 NSUserDefaults 并发写的坑。

---

## 9. 还原工程

目录 `src/` 是**可编译**的还原代码，不是伪代码：

| 文件 | 内容 | 对应二进制 |
|---|---|---|
| `AMRuntime.h` | 手写的最小运行时声明层（不依赖 iOS SDK 头） | — |
| `AMRuntime.m` | `AMSwizzle` 钩子引擎、动态类查找、日志 | 0x11E9C |
| `AMConfig.h/.m` | 配置模型 + 占位符引擎 + `{format:}` 内联解析 | 0x21924 / 0x21008 / 0x2163C |
| `AMManager.h/.m` | 调度、今日缓存、去重、发送通道 | 0x1B1A8 一系 |
| `AMSettings.h/.m` | 设置页注入 + 设置界面 | 0x1302C |
| `AMEntry.m` | 三个 constructor 里最核心那组的装配 | 0x11C28 |

构建方式（不需要 Theos、不需要 Xcode）：

```bash
./build.sh
```

它做两件事：`zig cc -target aarch64-macos -dynamiclib -fobjc-arc` 产出 arm64 dylib，
再用 `tools/patch_platform.py` 把 `LC_BUILD_VERSION.platform` 从 macOS(1) 改成 iOS(2)。
arm64 Mach-O 结构通用，iOS 只多认一个平台字段，改完就能被越狱机的动态链接器正常加载。

自检（`tools/inspect.py`）：

```
platform: iOS
sections: __mod_init_func, __objc_classlist, __objc_selrefs, __text
constructors: 1
classes: 3
undefined symbols: 52
```

52 个未定义符号全部落在 Foundation / UIKit / libobjc / libdispatch / libc，
没有悬空引用——装上去不会因为解析不到符号直接崩。

---

## 10. 还原到什么程度（实话）

**已还原**：钩子引擎（逐行为等价）、占位符引擎（全部 30+ token + 自定义格式）、
配置模型与序列化、今日缓存与跨天失效、午夜结算窗口、免打扰时段、调度重试、
设置页注入方式、发送模板的运行时调用方式。

**只给了表没给实现**：`hooks.csv` 里 52 个 hook，还原工程里装了 3 个（设置页、
AppDelegate、发送模板）。剩下 49 个的逻辑大多是"读开关 → 改返回值"的同构补丁，
按表往里加就行，但要逐个函数读反汇编才能保证返回值语义对，这里没全部铺开。

**未还原**：
1. `PetFeedService`（175 个方法）——宠物喂养是整条独立业务，要走 BDX 桥、亲密度接口、
   喂食道具扣减，还得知道服务端返回结构；纯静态能拼出调用顺序，但字段名要靠动态抓包补齐。
2. 图片四通道发送（`am_sendAssetsViaOfficialController` 那一族）——依赖抖音内部
   `AWEIMSendContext` / `MediaSendInput` 的对象图，静态还原只能拿到 selector，
   拿不到 init 时该填哪些 key。
3. `FriendShareFeedService` 的推荐流插入逻辑——那一组 hook 返回值有 5 层嵌套条件，
   没还原。

**验证到哪一步**：编过、链过、Mach-O 结构核过、未定义符号逐条核过，
干净目录从头跑 `build.sh` 也过。**但没在真机跑过**——手上没有越狱设备和抖音账号。
装上去如果设置页没出现，看 Console 里 `[AutoMessage]` 开头的日志，`.log` 文件在 App 沙盒 Documents 下。
