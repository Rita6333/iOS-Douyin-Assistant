# 0.8.21 三源唯一安装点

以下清单按主工程源码、DYins 已还原实现和 DySkin 已核对的桥接接口编写。DySkin 原版内部适配由库自身完成，混淆二进制的全部内部 Hook 和宿主当时 IMP 归属须用真机确认。

| 责任方 | 唯一安装或调用点 | 设置 / 页面 |
| --- | --- | --- |
| 主插件加载守卫 | `DKRuntimeLoadGuardShouldInitialize` 选举主映像。ObjC 登记类 `DouyinAssistantPrimaryImageOwner_v1` 的 `+douyinAssistantPrimaryImageBase` 只注册一次。 | 一个 `DYKiller.plist` 自动注入。 |
| 主插件设置 | `DKThreeSourceSettings.xm` 的 `AWESettingsViewModel -sectionDataArray`，检查方法和设置模型 ABI。 | 宿主设置项 ID `DYKiller`。未通过启动授权时只进入原授权流程。 |
| 授权与日志 | `DKLicenseEntry.xm` 调用 `DKLicenseStart`。日志在 `DKRuntimeLogSettings.xm` 注册。 | 原钥匙串授权，与唯一日志开关 `DYKillerRuntimeLogEnabled`。 |
| DySkin 加载及配置 | `DKDySkinRuntime.m` 的 `DKDySkinInstall`，唯一真实加载调用。校验 dylib → 原版 `_C7d3b1001 +shared` → 布尔配置接口 → `DYMGConfigDidChangeNotification`。 | 原配置单例读取/写入。只有授权暂停时暂存开关集合 `com.dy778.nativePages.licenseSuspension`。已去掉首次迁移和旧重置标记。 |
| 个人主页及访客详情 | `DKDySkinInstallNativeProfileGate`。仅在 DySkin 配置类自己的 `-profileGlassEnabled`（B）和 `-userDetailStyle`（q）上各安装一次。 | 保持宿主原生布局。旧主页容器、覆盖、缓存、开关和迁移代码退出。可看到原版内部标签，但桥接保持原生生效值。 |
| DySkin 消息、私信和原版其他标签 | `DKDySkinSettingsControllerForSection` 调用原版 `_C3c926b54`。`setCurrentTab:` 和原版预览 setter 只选择入口。 | 仅一个原版控制器与配置拥有者，去掉旧标题重绘 Hook。首页、底栏、提醒设置由原库自身决定。 |
| DYins 进度时间、顶栏透明度 | 预编译库 `DKInit → DKInstallHooks` 安装 `UIWindow -makeKeyAndVisible`、`-becomeKeyWindow`，共同进入 `DKBootstrapWindow`。本次桥接只观察 IMP。 | `DYInsProgressTimeStyle`、`DYInsProgressPlayedOnly`、`DYInsProgressOffset`、`DYInsTopBarAlpha`。后三者的实际消费者由还原源码决定。已见时间视图和透明度通知，未见时间数据和透明度监听。 |
| DYins 消息提示 | 同一 `DKInstallHooks` 按启动设置安装 `AWEIMBottomTipsContainerView -show`。 | `DYInsHideBottomTips`，真实范围是底部提示条。 |
| DYins 长按面板 | 同一 `DKInstallHooks` 按启动设置安装 `AWELongPressPanelTableViewController -dataArray`。 | `DYInsLongPressFilter`，还原实现仅复制非空条目。旧工程的 `-setDataArray:` 已退出。 |
| DYtcS | `DKDYtcSRuntime.m` 的 `DKDYtcSInspect`，只读，随主库编译。 | 无新设置写入和页面接管。核验原偏好套件、外置映像、MobileSubstrate 和宿主方法。 |

## DYtcS 候选与跳过

- 底栏探测 `AWENormalModeTabBarController -setSelectedIndex:` 及 `UIGlassEffect +effectWithStyle:`。报告含底栏与玻璃类，唯一业务拥有者未确认。
- 主页探测 `AWEProfileHeaderNameAreaSectionCell_New -layoutSubviews`。原生主页保留，不安装候选。
- 视频详情探测 `AWEAwemeDetailTableViewController -fixedCellHeight/-cellHeightAtIndex:/-adjustTableViewHeightForTargetIndex:/-contentOffsetYForCellAtIndex:`，以及 `AWEPlayVideoViewController -updatePlayerBackgroundViewIfNeededWhenLandscape:fromHomepageHot:`。可核对签名和现有 IMP，缺少足以恢复定位、状态、页面切换的完整行为证据。
- 偏好只读核验 `CFPreferences` 的 `com.siwenjiajia.DYtcS.ported` 域。所有读取集中在 `DKDYtcSInspect`。导出只含固定键名和可见的数据类型。
- 运行时只观察 `DYtcS.dylib`、代表类、MobileSubstrate 映像和 `MSHookMessageEx` 符号是否可见。原包依赖与 Mach-O 链接是两项独立事实。隐藏或无法确认的映像与接口分别登记。

| 来源 | 唯一配置接口与键 | 职责 |
| --- | --- | --- |
| DySkin | 原配置类的 `enabled`、`chatGlassEnabled`、`chatMessageStyleEnabled`、`inAppBannerGlassEnabled`、`homeRailAutoCollapse`、`homeRailGlassEnabled`、`homeGlassEnabled`、`homeDockEnabled`、`floatingTabBarEnabled` 及其对应 setter | 原设置控制器使用。桥接在授权暂停时记录与恢复现有值。原版其它键由原组件管理。 |
| DYtcS 主页 | `dytcsport_profile_layout_v1`、`dytcsport_profile_full_screen_enabled_v1`、`dytcsport_profile_page_wallpaper_data_v1` | 类型及可见性审计。 |
| DYtcS 视频 | `dytcsport_video_full_screen_enabled_v2`、`dytcsport_vfs_chat_video_fullscreen_20260715_v1`、`dytcsport_vfs_search_video_fullscreen_20260729_v1`、`dytcsport_vfs_hot_spot_video_fullscreen_20261018_v1`、`dytcsport_vfs_liked_video_fullscreen_20261018_v1`、`dytcsport_vfs_favorite_video_fullscreen_20261018_v1`、`dytcsport_vfs_playlet_detail_fullscreen_20261105_v1`、`dytcsport_vfs_allow_comment_video_scale_20260816_v1`、`dytcsport_vfs_remove_comment_bottom_bar_20260715_v1` | 同一只读审计入口。 |

## 进程内去重

包中只有主 tweak 的自动注入 plist。DYins 和 DySkin 是主库授权后加载的配套文件。只加载一份已核验库，且优先让原版 DySkin 安装。DYins 对将安装的 selector 核对类型和当前 IMP 映像，有冲突时跳过整个不可拆分的还原映像。DYtcS 不替换 IMP。主插件与两份配套库共用完整性及加载诊断设施。已由其它注入器加载的库仍需从设备配置移除。

DYins 的挂载数来自 IMP 归属观察。原始二进制未提供调用计数器，其诊断命中数据不可用。DySkin 的 `ready` 由文件、加载、原版配置实例和刷新条件共同决定，真实页面效果待验证。
