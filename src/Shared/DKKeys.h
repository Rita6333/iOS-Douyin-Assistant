// DKKeys.h — 所有 NSUserDefaults 开关键与插件元信息（键值字符串发布后不可更改）。

#ifndef DKKeys_h
#define DKKeys_h

#import <Foundation/Foundation.h>

#ifndef DK_VERSION
#error DK_VERSION must be injected by Makefile from control Version.
#endif

#pragma mark - 功能组：视频全屏

// 首页、朋友页、好友聊天页、搜索页、其他用户作品页统一由这一个开关控制。
static NSString *const DKKeyVideoFullscreen = @"DYKillerVideoFullscreen";
static NSString *const DKKeyBlockFeedNowPlaying = @"DYKillerBlockFeedNowPlaying";

#pragma mark - 功能组：评论区

// 评论区回复底栏（单选，整数）：0 显示 / 1 隐藏（原位置可点击回复）/ 2 移除（点击交给列表）；后两档列表均铺满。
static NSString *const DKKeyCommentReplyBottomBarMode = @"DYKillerCommentReplyBottomBarMode";
static NSString *const DKKeyCommentAIParseMode = @"DYKillerCommentAIParseMode";
static NSString *const DKKeyCommentSearchAnchorMode = @"DYKillerCommentSearchAnchorMode";
static NSString *const DKKeyCommentLunaAnchorMode = @"DYKillerCommentLunaAnchorMode";
static NSString *const DKKeyCommentLocationMode = @"DYKillerCommentLocationMode";
static NSString *const DKKeyCommentGameAnchorMode = @"DYKillerCommentGameAnchorMode";
static NSString *const DKKeyCommentPlayerDiscussionMode = @"DYKillerCommentPlayerDiscussionMode";
static NSString *const DKKeyCommentStoreReviewMode = @"DYKillerCommentStoreReviewMode";
static NSString *const DKKeyCommentSeriesAnchorMode = @"DYKillerCommentSeriesAnchorMode";
static NSString *const DKKeyCommentDramaAnchorMode = @"DYKillerCommentDramaAnchorMode";
static NSString *const DKKeyCommentDramaReviewMode = @"DYKillerCommentDramaReviewMode";
static NSString *const DKKeyCommentRemoveAllTopTags = @"DYKillerCommentRemoveAllTopTags";
static NSString *const DKKeyCommentRemoveAllTabs = @"DYKillerCommentRemoveAllTabs";
// 顶部标签与分页的动态目录：目录记录运行时遇到的类型，逐项档位用前缀键，已有单项键的类型沿用单项键。
static NSString *const DKKeyCommentHeaderPage = @"DYKillerCommentHeaderPage";
static NSString *const DKKeyCommentHeaderRenamePage = @"DYKillerCommentHeaderRenamePage";
static NSString *const DKKeyCommentTopTagCatalog = @"DYKillerCommentTopTagCatalog";
static NSString *const DKKeyCommentTopTagModePrefix = @"DYKillerCommentTopTagMode.";
static NSString *const DKKeyCommentTabCatalog = @"DYKillerCommentTabCatalog";
static NSString *const DKKeyCommentTabModePrefix = @"DYKillerCommentTabMode.";
// 自定义名称：前缀 + 编码后的身份 → 单行文字；进备份，目录本身不进。
static NSString *const DKKeyCommentTopTagNamePrefix = @"DYKillerCommentTopTagName.";
static NSString *const DKKeyCommentTabNamePrefix = @"DYKillerCommentTabName.";
// 移除评论列表中的「评论氛围是否满意」评价卡片。
static NSString *const DKKeyRemoveCommentSurvey = @"DYKillerRemoveCommentSurvey";
static NSString *const DKKeyCommentMediaCleanBottomBar = @"DYKillerCommentMediaCleanBottomBar";
// 材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeyCommentGlass         = @"DYKillerCommentGlass";
static NSString *const DKKeyCommentGlassClear    = @"DYKillerCommentGlassClear";

#pragma mark - 功能组：分享

// 材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeySharePanelGlass      = @"DYKillerSharePanelGlass";
static NSString *const DKKeySharePanelGlassClear = @"DYKillerSharePanelGlassClear";
// 分享面板精简：入口、累计功能目录、前缀 + shareType 的独立移除开关。
static NSString *const DKKeyShareMenu            = @"DYKillerShareMenu";
static NSString *const DKKeyShareMenuCatalog     = @"DYKillerShareMenuCatalog";
static NSString *const DKKeyShareMenuHidePrefix  = @"DYKillerHideShareMenu.";

#pragma mark - 功能组：搜索页精简

static NSString *const DKKeySearchRemoveHistory = @"DYKillerSearchRemoveHistory";
static NSString *const DKKeySearchRemoveGuess = @"DYKillerSearchRemoveGuess";
static NSString *const DKKeySearchRemoveAllRanks = @"DYKillerSearchRemoveAllRanks";
static NSString *const DKKeySearchRemoveRankFooter = @"DYKillerSearchRemoveRankFooter";
static NSString *const DKKeySearchRemoveVoice = @"DYKillerSearchRemoveVoice";
// 相机入口：0 显示 / 1 隐藏（保留位置与点击）/ 2 移除（原生布局收拢）。
static NSString *const DKKeySearchCameraMode = @"DYKillerSearchCameraMode";

#pragma mark - 功能组：应用内通知

// 材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeyInnerNotiGlass      = @"DYKillerInnerNotiGlass";
static NSString *const DKKeyInnerNotiGlassClear = @"DYKillerInnerNotiGlassClear";
// 0–100：0 为抖音原圆角，100 为胶囊。未写入时按 100。
static NSString *const DKKeyInnerNotiCorner     = @"DYKillerInnerNotiCorner";
static NSString *const DKKeyTipsGlass          = @"DYKillerTipsGlass";
static NSString *const DKKeyTipsGlassClear     = @"DYKillerTipsGlassClear";

#pragma mark - 功能组：底栏

// 材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统默认磨砂。
static NSString *const DKKeyGlassTabBar      = @"DYKillerGlassTabBar";
static NSString *const DKKeyGlassTabBarClear = @"DYKillerGlassTabBarClear";
// iPad 玻璃底栏位置（单选）：0 默认居中 / 1 左端 / 2 右端；仅 iPad 生效。
static NSString *const DKKeyGlassTabBarPadPosition = @"DYKillerGlassTabBarPadPosition";
// 底栏动态收缩（单选）：0 关闭 / 1 左侧 / 2 右侧；仅 iPhone 生效。
static NSString *const DKKeyGlassTabBarCollapse = @"DYKillerGlassTabBarCollapse";
static NSString *const DKKeyGlassTabBarCollapseHideDot = @"DYKillerGlassTabBarCollapseHideDot";
// 悬浮玻璃底栏尺寸（百分比，100 为抖音默认效果）：胶囊等比缩放、胶囊长度、拍摄圆键直径，三者都以底边为锚。
// 常规范围由 DKAdjustRange 登记，开启「扩展所有缩放与位移」后放宽。
static NSString *const DKKeyGlassTabBarCapsuleHeight = @"DYKillerGlassTabBarCapsuleHeight";
static NSString *const DKKeyGlassTabBarCapsuleLength = @"DYKillerGlassTabBarCapsuleLength";
static NSString *const DKKeyGlassTabBarPlusSize      = @"DYKillerGlassTabBarPlusSize";
// 自定义拍摄图标：图片本体存文件，此键仅作设置项 identifier，不写 NSUserDefaults。
static NSString *const DKKeyPlusIcon         = @"DYKillerPlusIcon";
// 底栏项目移除：每项一个 BOOL 键，前缀 + 抖音 tabID。
static NSString *const DKKeyBottomBarHidePrefix = @"DYKillerHideBottomBar.";
static NSString *const DKKeyHidePlusButton      = @"DYKillerHideBottomBar.homepage_publish";
// 设置主页入口的 identifier，不写 NSUserDefaults。
static NSString *const DKKeyBottomBar           = @"DYKillerBottomBar";

#pragma mark - 功能组：外观定制

// 底栏样式（单选，整数）：0 默认 / 1 单图标 / 2 图标+文字，作用于首页、朋友或商城、消息、我。
static NSString *const DKKeyTabBarStyle = @"DYKillerTabBarStyle";
// 拍摄按钮（单选，整数）：0 默认 / 1 新图标 / 2 新双色图标 / 3 自定义图片（图片本体存文件，由 DKKeyPlusIcon 标识）。
static NSString *const DKKeyPlusStyle   = @"DYKillerPlusStyle";
// 底栏文字：每项一个字符串键，前缀 + 抖音 tabID；未设置即抖音默认文字。
static NSString *const DKKeyTabTitlePrefix       = @"DYKillerTabBarTitle.";
static NSString *const DKKeyTabTitleHome         = @"DYKillerTabBarTitle.homepage_home";
static NSString *const DKKeyTabTitleFriends      = @"DYKillerTabBarTitle.homepage_familiar";
static NSString *const DKKeyTabTitleMall         = @"DYKillerTabBarTitle.homepage_mall";
static NSString *const DKKeyTabTitleNotification = @"DYKillerTabBarTitle.homepage_notification";
static NSString *const DKKeyTabTitleProfile      = @"DYKillerTabBarTitle.homepage_profile";

#pragma mark - 功能组：互动按钮

// 图标单选：0 默认 / 1 第一款内置 / 2 第二款内置 / 3 自定义；图片项标识只用于文件与备份。
static NSString *const DKKeyInteractionLikeStyle = @"DYKillerInteractionLikeStyle";
static NSString *const DKKeyInteractionCommentStyle = @"DYKillerInteractionCommentStyle";
static NSString *const DKKeyInteractionFavoriteStyle = @"DYKillerInteractionFavoriteStyle";
static NSString *const DKKeyInteractionShareStyle = @"DYKillerInteractionShareStyle";
static NSString *const DKKeyInteractionLikeBeforeIcon = @"DYKillerInteractionLikeBeforeIcon";
static NSString *const DKKeyInteractionLikeAfterIcon = @"DYKillerInteractionLikeAfterIcon";
static NSString *const DKKeyInteractionCommentIcon = @"DYKillerInteractionCommentIcon";
static NSString *const DKKeyInteractionFavoriteBeforeIcon = @"DYKillerInteractionFavoriteBeforeIcon";
static NSString *const DKKeyInteractionFavoriteAfterIcon = @"DYKillerInteractionFavoriteAfterIcon";
static NSString *const DKKeyInteractionShareIcon = @"DYKillerInteractionShareIcon";

// 透明度：0–100，默认 100；缩放：常规 50–100，默认 100；
// 显示方式：0 显示 / 1 隐藏（不显示、仍可点击）/ 2 移除（不显示、不可点击，所在行收拢）。
// 缩放与上移的范围由 DKAdjustRange 登记，开启「扩展所有缩放与位移」后放宽。
static NSString *const DKKeyInteractionIconAlpha  = @"DYKillerInteractionIconAlpha";
static NSString *const DKKeyInteractionLabelAlpha = @"DYKillerInteractionLabelAlpha";
static NSString *const DKKeyAvatarAlpha           = @"DYKillerAvatarAlpha";
static NSString *const DKKeyMusicAlpha            = @"DYKillerMusicAlpha";
static NSString *const DKKeyInteractionScale      = @"DYKillerInteractionScale";
static NSString *const DKKeyAvatarScale            = @"DYKillerAvatarScale";
static NSString *const DKKeyMusicScale             = @"DYKillerMusicScale";
static NSString *const DKKeyInteractionDisplay    = @"DYKillerInteractionDisplay";
static NSString *const DKKeyAvatarDisplay         = @"DYKillerAvatarDisplay";
static NSString *const DKKeyMusicDisplay          = @"DYKillerMusicDisplay";
// 头像外轮廓（直播、限时日常、头像装扮等抖音按外环优先级仲裁的装饰）：0 显示 / 1 隐藏（点击行为不变）/ 2 移除（按无外环处理）。
static NSString *const DKKeyAvatarRingDisplay     = @"DYKillerAvatarRingDisplay";
// 头像下方关注入口：0 显示 / 1 隐藏（仍可点击）/ 2 移除（与已关注作者时一致）。
static NSString *const DKKeyFollowButtonDisplay   = @"DYKillerFollowButtonDisplayMode";
// 互动区域上移：0–100 pt，默认 0（抖音原位）；头像、互动按钮、音乐整体上移。
static NSString *const DKKeyInteractionOffset     = @"DYKillerInteractionOffset";

#pragma mark - 功能组：昵称文案

// 视频左下昵称一行与文案及其余信息行。透明度：0–100，默认 100；缩放：常规 25–100，默认 100；
// 上移：常规 0–100 pt，默认 0。缩放与上移的范围由 DKAdjustRange 登记。
static NSString *const DKKeyNicknameAlpha    = @"DYKillerNicknameAlpha";
static NSString *const DKKeyDescriptionAlpha = @"DYKillerDescriptionAlpha";
static NSString *const DKKeyNicknameScale    = @"DYKillerNicknameScale";
static NSString *const DKKeyDescriptionScale = @"DYKillerDescriptionScale";
static NSString *const DKKeyInfoOffset       = @"DYKillerInfoOffset";

#pragma mark - 功能组：进度条与图片指示器位置

// 视频进度条上移、图文图片指示器上移：常规 0–100 pt，默认 0，范围由 DKAdjustRange 登记。
static NSString *const DKKeyProgressOffset       = @"DYKillerProgressOffset";
static NSString *const DKKeyStoryIndicatorOffset = @"DYKillerStoryIndicatorOffset";
static NSString *const DKKeyRelatedBarOffset = @"DYKillerRelatedBarOffset";
// 运行时测量缓存（不进备份）：进度条与图片指示器底边到交互层底边的原生距离（pt，不含上移）。
static NSString *const DKKeyProgressBaseBottom       = @"DYKillerProgressBaseBottom";
static NSString *const DKKeyStoryIndicatorBaseBottom = @"DYKillerStoryIndicatorBaseBottom";

#pragma mark - 功能组：弹幕改色

// 颜色模式：0 固定颜色 / 1 随机纯色 / 2 随机渐变 / 3 固定彩虹 / 4 自定义渐变 / 5 旋转彩虹。
static NSString *const DKKeyDanmakuColorEnabled = @"DYKillerEnableDanmakuColor";
static NSString *const DKKeyDanmakuColorMode = @"DYKillerDanmakuColorMode";
// 固定颜色的唯一规范存值；十六进制入口是同一值的另一个编辑入口。
static NSString *const DKKeyDanmakuFixedColor = @"DYKillerDanmakuFixedColor";
static NSString *const DKKeyDanmakuHexColor = @"DYKillerDanmakuHexColor";
static NSString *const DKKeyDanmakuGradientColors = @"DYKillerDanmakuGradientColors";

#pragma mark - 功能组：发布时间与地区

// 主页作品信息，与播放页的开关独立。
static NSString *const DKKeyProfilePublishTime = @"DYKillerProfileShowPublishTime";
static NSString *const DKKeyProfilePublishLocation = @"DYKillerProfileShowPublishLocation";
// 播放页文案下方一行：具体发布时间（作品创建时间，按设备时区）与发布地区（作品城市代码与国家地区码，不含作者自选地点）。
static NSString *const DKKeyPublishTimeEnabled = @"DYKillerShowPublishTime";
static NSString *const DKKeyPublishLocationEnabled = @"DYKillerShowPublishLocation";
// 国外地名解析用的 GeoNames 用户名（空串为未填写）；两个网页入口只作行标识，不存值。
static NSString *const DKKeyGeoNamesUsername = @"DYKillerGeoNamesUsername";
static NSString *const DKKeyGeoNamesRegister = @"DYKillerGeoNamesRegister";
static NSString *const DKKeyGeoNamesWebServices = @"DYKillerGeoNamesWebServices";
// 「文字颜色」子页入口标识，不存值。
static NSString *const DKKeyPublishTextColors = @"DYKillerPublishTextColors";
// 时间、地区各一套颜色：改色开关、颜色模式（同弹幕改色六种）、固定颜色、十六进制入口与渐变颜色。
static NSString *const DKKeyPublishTimeColorEnabled = @"DYKillerPublishTimeColor";
static NSString *const DKKeyPublishTimeColorMode = @"DYKillerPublishTimeColorMode";
static NSString *const DKKeyPublishTimeFixedColor = @"DYKillerPublishTimeFixedColor";
static NSString *const DKKeyPublishTimeHexColor = @"DYKillerPublishTimeHexColor";
static NSString *const DKKeyPublishTimeGradientColors = @"DYKillerPublishTimeGradientColors";
static NSString *const DKKeyPublishLocationColorEnabled = @"DYKillerPublishLocationColor";
static NSString *const DKKeyPublishLocationColorMode = @"DYKillerPublishLocationColorMode";
static NSString *const DKKeyPublishLocationFixedColor = @"DYKillerPublishLocationFixedColor";
static NSString *const DKKeyPublishLocationHexColor = @"DYKillerPublishLocationHexColor";
static NSString *const DKKeyPublishLocationGradientColors = @"DYKillerPublishLocationGradientColors";

#pragma mark - 功能组：音频可视化

// 两项都是单选，用对话框选，故存整数而非 BOOL。
// 位置：0 关闭 / 1 胶囊上方水平 / 2 胶囊整栏环绕 / 3 拍摄圆键环绕
static NSString *const DKKeyAudioVizPosition = @"DYKillerAudioVizPosition";
// 形态：0 离散条 / 1 连续流体
static NSString *const DKKeyAudioVizStyle = @"DYKillerAudioVizStyle";

#pragma mark - 功能组：播放体验

static NSString *const DKKeyDoubleTapOpenComment = @"DYKillerDoubleTapOpenComment";
// 播放页长按左下昵称复制「@昵称」、长按文案复制作品完整文案。
static NSString *const DKKeyLongPressCopyNickname = @"DYKillerLongPressCopyNickname";
static NSString *const DKKeyLongPressCopyDescription = @"DYKillerLongPressCopyDescription";
static NSString *const DKKeyDetailHideBottomBar = @"DYKillerHideChatVideoBottomBar";
static NSString *const DKKeyDetailReturnMode = @"DYKillerDetailReturnMode";
static NSString *const DKKeyDetailSearchMode = @"DYKillerDetailSearchMode";
// 所有视频常态下都显示底部进度条。
static NSString *const DKKeyProgressAlwaysVisible = @"DYKillerProgressAlwaysVisible";
// 进度条只显示已播部分：隐藏未播放的那段轨道，显隐仍按抖音原逻辑。
static NSString *const DKKeyProgressPlayedOnly = @"DYKillerProgressPlayedOnly";
// 进度条旁的已播 / 总时长：0 关闭 / 1 两端（与进度条同一行）/ 2 右端 · 上方 / 3 右端 · 下方 / 4 两端 · 上方 / 5 两端 · 下方
static NSString *const DKKeyProgressTimeStyle = @"DYKillerProgressTimeStyle";

#pragma mark - 功能组：播放页精简

// 每项单选：0 显示 / 1 隐藏（不显示、仍可点击，位置保留）/ 2 移除（不显示、不可点击，按抖音原生排布收拢）。
static NSString *const DKKeyPlaybackFullscreenMode         = @"DYKillerPlaybackFullscreenMode";
static NSString *const DKKeyPlaybackDanmakuMode            = @"DYKillerPlaybackDanmakuMode";
// 移除首页双列作品流右下角的 AI 按钮。
static NSString *const DKKeyDoubleColumnRemoveCopilot      = @"DYKillerDoubleColumnRemoveCopilot";
// 锚点标签按业务号区分：目录记录运行时遇到的类型，独立档位用前缀键，统一三档键另计。
static NSString *const DKKeyPlaybackRemoveAllAnchors       = @"DYKillerPlaybackRemoveAllAnchors";
static NSString *const DKKeyPlaybackAllAnchorsMode         = @"DYKillerPlaybackAllAnchorsMode";
static NSString *const DKKeyPlaybackAnchorsPage            = @"DYKillerPlaybackAnchorsPage";
static NSString *const DKKeyPlaybackAnchorCatalog          = @"DYKillerPlaybackAnchorCatalog";
static NSString *const DKKeyPlaybackAnchorModePrefix       = @"DYKillerPlaybackAnchorMode.";
// 自定义名称：前缀 + 编码后的身份 → 单行文字；进备份，目录本身不进。
static NSString *const DKKeyPlaybackAnchorNamePrefix       = @"DYKillerPlaybackAnchorName.";
static NSString *const DKKeyPlaybackAnchorRenamePage       = @"DYKillerPlaybackAnchorRenamePage";
static NSString *const DKKeyPlaybackGameTagMode            = @"DYKillerPlaybackGameTagMode";
static NSString *const DKKeyPlaybackMusicAnchorMode        = @"DYKillerPlaybackMusicAnchorMode";
static NSString *const DKKeyPlaybackPropEffectMode         = @"DYKillerPlaybackPropEffectMode";
static NSString *const DKKeyPlaybackJianyingMode           = @"DYKillerPlaybackJianyingMode";
static NSString *const DKKeyPlaybackPaidContentMode        = @"DYKillerPlaybackPaidContentMode";
static NSString *const DKKeyPlaybackLocationMode           = @"DYKillerPlaybackLocationMode";
// 文案上方
static NSString *const DKKeyPlaybackOtherUserRecommendMode = @"DYKillerPlaybackOtherUserRecommendMode";
static NSString *const DKKeyPlaybackFriendRecommendMode    = @"DYKillerPlaybackFriendRecommendMode";
static NSString *const DKKeyPlaybackFriendShareMode        = @"DYKillerPlaybackFriendShareMode";
static NSString *const DKKeyPlaybackSelectedMode           = @"DYKillerPlaybackSelectedMode";
static NSString *const DKKeyPlaybackStoreMode              = @"DYKillerPlaybackStoreMode";
// 昵称右侧
static NSString *const DKKeyPlaybackChapterHighlightsMode  = @"DYKillerPlaybackChapterHighlightsMode";
static NSString *const DKKeyPlaybackCoCreatorMode          = @"DYKillerPlaybackCoCreatorMode";
static NSString *const DKKeyPlaybackSlidesTagMode          = @"DYKillerPlaybackSlidesTagMode";
static NSString *const DKKeyPlaybackArticleTagMode         = @"DYKillerPlaybackArticleTagMode";
// 文案下方
static NSString *const DKKeyPlaybackRiskNoticeMode         = @"DYKillerPlaybackRiskNoticeMode";
static NSString *const DKKeyPlaybackMusicInfoMode          = @"DYKillerPlaybackMusicInfoMode";
static NSString *const DKKeyPlaybackQuickReplyMode         = @"DYKillerPlaybackQuickReplyMode";
// 底部栏目：统一三档覆盖原生底部容器中的全部业务行，独立档位保持不变。
static NSString *const DKKeyPlaybackRemoveAllBottomBars    = @"DYKillerPlaybackRemoveAllBottomBars";
static NSString *const DKKeyPlaybackAllBottomBarsMode      = @"DYKillerPlaybackAllBottomBarsMode";
static NSString *const DKKeyPlaybackBottomBarsPage         = @"DYKillerPlaybackBottomBarsPage";
static NSString *const DKKeyPlaybackBottomBarCatalog       = @"DYKillerPlaybackBottomBarCatalog";
static NSString *const DKKeyPlaybackBottomBarModePrefix    = @"DYKillerPlaybackBottomBarMode.";
static NSString *const DKKeyPlaybackBottomBarNamePrefix    = @"DYKillerPlaybackBottomBarName.";
// 底部栏目背景透明：覆盖原生底部容器中的全部业务行。
static NSString *const DKKeyPlaybackBottomBarTransparent   = @"DYKillerPlaybackBottomBarTransparent";
static NSString *const DKKeyPlaybackBottomBarRenamePage    = @"DYKillerPlaybackBottomBarRenamePage";
static NSString *const DKKeyPlaybackRelatedSearchMode      = @"DYKillerPlaybackRelatedSearchMode";
static NSString *const DKKeyPlaybackRelatedVideoMode       = @"DYKillerPlaybackRelatedVideoMode";
static NSString *const DKKeyPlaybackVideoCollectionMode    = @"DYKillerPlaybackVideoCollectionMode";
static NSString *const DKKeyPlaybackHotspotMode            = @"DYKillerPlaybackHotspotMode";
static NSString *const DKKeyPlaybackAppDownloadMode        = @"DYKillerPlaybackAppDownloadMode";

#pragma mark - 功能组：内容过滤

static NSString *const DKKeyFilterLowLikes = @"DYKillerFilterLowLikes";
static NSString *const DKKeyMinimumLikes = @"DYKillerMinimumLikes";
static NSString *const DKKeyRemoveRecommendedLive = @"DYKillerRemoveRecommendedLive";
static NSString *const DKKeyFilterRecommendedMusic = @"DYKillerFilterRecommendedMusic";
static NSString *const DKKeyFilterRecommendedArticle = @"DYKillerFilterRecommendedArticle";
// 商家笔记：图文作品上的 POI 富内容卡片（店铺/团购笔记）。
static NSString *const DKKeyFilterRecommendedMerchantNote = @"DYKillerFilterRecommendedMerchantNote";
// 特殊卡片：总开关开启时全部类别（含未单独分类的业务）过滤，各类别开关锁定显示为开启，存值不动。
static NSString *const DKKeyFilterRecommendedSpecialCard = @"DYKillerFilterRecommendedSpecialCard";
static NSString *const DKKeyFilterRecommendedHotspot = @"DYKillerFilterRecommendedHotspot";
static NSString *const DKKeyFilterRecommendedCreation = @"DYKillerFilterRecommendedCreation";
static NSString *const DKKeyFilterRecommendedEcommerce = @"DYKillerFilterRecommendedEcommerce";
static NSString *const DKKeyFilterRecommendedGame = @"DYKillerFilterRecommendedGame";
static NSString *const DKKeyFilterRecommendedSocial = @"DYKillerFilterRecommendedSocial";
static NSString *const DKKeyFilterRecommendedInterest = @"DYKillerFilterRecommendedInterest";
static NSString *const DKKeyFilterRecommendedMicroApp = @"DYKillerFilterRecommendedMicroApp";
static NSString *const DKKeyFilterAds = @"DYKillerFilterAds";

#pragma mark - 功能组：顶部频道

// 每个频道一个 BOOL 键：前缀 + channelID。
static NSString *const DKKeyTopChannelHidePrefix = @"DYKillerHideTopChannel.";
// 扫描到的频道目录：NSArray<NSDictionary>，每项含 id/name/title/locked/present。
static NSString *const DKKeyTopChannelCatalog = @"DYKillerTopChannelCatalog";
// 设置主页入口的 identifier，NSUserDefaults 里不写值。
static NSString *const DKKeyTopChannels = @"DYKillerTopChannels";

#pragma mark - 功能组：顶栏入口

// 单选，存整数：0 显示 / 1 隐藏（不显示、仍可点击）/ 2 移除（不显示、不可点击）。
static NSString *const DKKeyTopBarSideBarMode = @"DYKillerTopBarSideBarMode";
static NSString *const DKKeyTopBarSearchMode  = @"DYKillerTopBarSearchMode";
// 屏蔽在最左侧频道右滑展开左侧栏。
static NSString *const DKKeyBlockSideBarSwipe = @"DYKillerBlockSideBarSwipe";
// 顶栏透明度：0–100，默认 100；作用于左侧栏入口、全部频道与搜索图标。
static NSString *const DKKeyTopBarAlpha       = @"DYKillerTopBarAlpha";
// 顶栏液态玻璃的材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeyDySkinTheme        = @"DYKillerDySkinTheme";
static NSString *const DKKeyTopBarGlass        = @"DYKillerTopBarGlass";
static NSString *const DKKeyTopBarGlassClear   = @"DYKillerTopBarGlassClear";
// 顶栏液态玻璃尺寸：圆钮与胶囊的统一高度（百分比）、胶囊长度（百分比）。
static NSString *const DKKeyTopBarGlassHeight  = @"DYKillerTopBarGlassHeight";
static NSString *const DKKeyTopBarGlassLength  = @"DYKillerTopBarGlassLength";

#pragma mark - 功能组：未读红点

// 移除未读红点（点状 / 数字 / 文字）：底栏按钮、首页顶栏频道、左侧栏（≡ 入口与侧边栏面板）三处各一个开关。
static NSString *const DKKeyTabBarRemoveBadge  = @"DYKillerTabBarRemoveBadge";
static NSString *const DKKeyTopBarRemoveBadge  = @"DYKillerTopBarRemoveBadge";
static NSString *const DKKeySideBarRemoveBadge = @"DYKillerSideBarRemoveBadge";

#pragma mark - 功能组：朋友页精简

// 每项单选：0 显示 / 1 隐藏（不显示、仍可点击，位置保留）/ 2 移除（不显示、不可点击，按抖音原生排布收拢）。
// 顶栏：左上角头像和加号（日常相机）、中间「限时日常」胶囊（移除时天窗也不再展开）、右上角朋友按钮。
static NSString *const DKKeyFriendAvatarEntryMode   = @"DYKillerFriendAvatarEntryMode";
static NSString *const DKKeyFriendDailyMode         = @"DYKillerFriendDailyMode";
static NSString *const DKKeyFriendButtonMode        = @"DYKillerFriendButtonMode";
// 作品：文案上方「朋友」标记、文案下方「私信 xxx」面板、头像下方「私信」图标；凡出现处都生效。
static NSString *const DKKeyFriendRelationTagMode   = @"DYKillerFriendRelationTagMode";
static NSString *const DKKeyFriendFastReplyMode     = @"DYKillerFriendFastReplyMode";
static NSString *const DKKeyFriendSendMessageMode   = @"DYKillerFriendSendMessageMode";
// 作品：昵称右侧「日常」标签、文案上方关注标签（你的关注 / 互相关注等关系文案）。
static NSString *const DKKeyFriendStoryTagMode      = @"DYKillerFriendStoryTagMode";
static NSString *const DKKeyFriendFollowTagMode     = @"DYKillerFriendFollowTagMode";
// 移除朋友页内容流里的「看看朋友推荐的作品」卡片。
static NSString *const DKKeyFriendRemoveRecommendCard = @"DYKillerFriendRemoveRecommendCard";

#pragma mark - 功能组：消息页精简

// 每项单选：0 显示 / 1 隐藏（不显示、仍可点击，位置保留）/ 2 移除（不显示、不可点击，按抖音原生排布收拢）。
// 顶栏
static NSString *const DKKeyMessageSideBarMode      = @"DYKillerMessageSideBarMode";
static NSString *const DKKeyMessageSlotMode         = @"DYKillerMessageSlotMode";
static NSString *const DKKeyMessageSearchMode       = @"DYKillerMessageSearchMode";
static NSString *const DKKeyMessagePlusMode         = @"DYKillerMessagePlusMode";
// 列表顶部：头像行开头的业务入口、头像行里的好友头像、互动消息会话。
static NSString *const DKKeyMessageDailyMode        = @"DYKillerMessageDailyMode";
static NSString *const DKKeyMessageFriendAvatarMode = @"DYKillerMessageFriendAvatarMode";
static NSString *const DKKeyMessageInteractionMode  = @"DYKillerMessageInteractionMode";

#pragma mark - 功能组：聊天页输入区

static NSString *const DKKeyChatRemoveEmojiSuggestions = @"DYKillerChatRemoveEmojiSuggestions";
static NSString *const DKKeyChatPlayEntryMode           = @"DYKillerChatPlayEntryMode";
static NSString *const DKKeyChatRemovePlusPhotos        = @"DYKillerChatRemovePlusPhotos";
static NSString *const DKKeyChatInputGlass              = @"DYKillerChatInputGlass";
static NSString *const DKKeyChatInputGlassClear         = @"DYKillerChatInputGlassClear";
// DYins message bubble material: 0 native / 1 clear / 2 regular, includes older-system faux material.
static NSString *const DKKeyChatLiquidBubble            = @"DYKillerChatLiquidBubble";
// 图文详情页液态玻璃的材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeyNoteDetailGlass      = @"DYKillerNoteDetailGlass";
static NSString *const DKKeyNoteDetailGlassClear = @"DYKillerNoteDetailGlassClear";
// 听抖音页液态玻璃
static NSString *const DKKeyListenFeedGlass      = @"DYKillerListenFeedGlass";
static NSString *const DKKeyListenFeedGlassClear = @"DYKillerListenFeedGlassClear";
static NSString *const DKKeyChatRemoveBack              = @"DYKillerChatRemoveBack";
static NSString *const DKKeyChatRemoveUnread            = @"DYKillerChatRemoveUnread";
static NSString *const DKKeyChatRemoveOnline            = @"DYKillerChatRemoveOnline";
static NSString *const DKKeyChatRemoveCall              = @"DYKillerChatRemoveCall";
static NSString *const DKKeyChatRemoveMenu              = @"DYKillerChatRemoveMenu";
static NSString *const DKKeyChatGroupZoneNoAutoExpand   = @"DYKillerChatGroupZoneNoAutoExpand";
// 聊天页顶栏自定义：子页面入口、顶部渐变模糊、居中头像（0 默认 / 1 居中）、火花与在线位置（0 居中 / 1 左侧 / 2 右侧）。
static NSString *const DKKeyChatTopCustomPage           = @"DYKillerChatTopCustomPage";
static NSString *const DKKeyChatTopBlur                 = @"DYKillerChatTopBlur";
static NSString *const DKKeyChatTopCenter               = @"DYKillerChatTopCenter";
static NSString *const DKKeyChatTopStreakPosition       = @"DYKillerChatTopStreakPosition";
static NSString *const DKKeyChatTopOnlinePosition       = @"DYKillerChatTopOnlinePosition";

#pragma mark - 功能组：长按菜单

// 作品长按菜单：每个原生菜单项一个 BOOL 键，前缀 + 抖音菜单项标识（panelBizVMIdentifier）。
static NSString *const DKKeyFeedMenuHidePrefix    = @"DYKillerHideFeedMenu.";
// 打开过的作品长按菜单里出现的原生菜单项：NSArray<NSDictionary>，每项含 id/title。
static NSString *const DKKeyFeedMenuCatalog       = @"DYKillerFeedMenuCatalog";
// 宫格排列（单选，整数）：0 每行 1 个（抖音原生列表）/ 1 每行 2 个 / 2 每行 3 个 / 3 每行 4 个。
static NSString *const DKKeyFeedMenuColumns       = @"DYKillerFeedMenuColumns";
// 设置子页入口的 identifier，不写 NSUserDefaults。
static NSString *const DKKeyFeedMenu              = @"DYKillerFeedMenu";
// 长按作品不弹出长按面板（BOOL）。
static NSString *const DKKeyFeedMenuNoPanel       = @"DYKillerFeedMenuNoPanel";
// 评论长按菜单：每项一个 BOOL 键，前缀 + 菜单项标识（元素 elementType 数字，或分享行 share）。
static NSString *const DKKeyCommentMenuHidePrefix = @"DYKillerHideCommentMenu.";
static NSString *const DKKeyCommentMenuCatalog    = @"DYKillerCommentMenuCatalog";
static NSString *const DKKeyCommentMenuColumns    = @"DYKillerCommentMenuColumns";
static NSString *const DKKeyCommentMenu           = @"DYKillerCommentMenu";
// 作品长按菜单的材质单选（DKMakeGlassChoice）：总开关 + 清透档两个 BOOL，清透档关即系统 Regular。
static NSString *const DKKeyFeedMenuGlass         = @"DYKillerFeedMenuGlass";
static NSString *const DKKeyFeedMenuGlassClear    = @"DYKillerFeedMenuGlassClear";
// 复制评论时去掉开头的「@用户名: 」，只复制评论内容。
static NSString *const DKKeyCommentCopyWithoutName = @"DYKillerCommentCopyWithoutName";

#pragma mark - 功能组：个人主页

static NSString *const DKKeyProfileHideUGCGuide = @"DYKillerHideProfileUGCGuide";

// 个人主页精简，只作用于自己的主页。
// 每项单选：0 显示 / 1 隐藏（不显示、仍可点击，位置保留）/ 2 移除（不显示、不可点击，按抖音原生排布收拢）。
// 顶栏：添加好友、访客、搜索图标、侧栏图标。
static NSString *const DKKeyProfileAddFriendMode     = @"DYKillerProfileAddFriendMode";
static NSString *const DKKeyProfileVisitorMode       = @"DYKillerProfileVisitorMode";
static NSString *const DKKeyProfileSearchMode        = @"DYKillerProfileSearchMode";
static NSString *const DKKeyProfileSideBarMode       = @"DYKillerProfileSideBarMode";
// 头像与昵称：头像右下角加号、昵称后的切换账号箭头、抖音号下方的胶囊行。
static NSString *const DKKeyProfileAvatarPlusMode    = @"DYKillerProfileAvatarPlusMode";
static NSString *const DKKeyProfileSwitchAccountMode = @"DYKillerProfileSwitchAccountMode";
static NSString *const DKKeyProfileCapsuleMode       = @"DYKillerProfileCapsuleMode";
// 数据与按钮：获赞 / 互关 / 关注 / 粉丝整行、编辑主页；两者共用一行。
static NSString *const DKKeyProfileStatsMode         = @"DYKillerProfileStatsMode";
static NSString *const DKKeyProfileEditMode          = @"DYKillerProfileEditMode";
// 内容：「记录下幸福瞬间」等发布引导横幅（按所在分区识别）。
static NSString *const DKKeyProfileGuideBannerMode   = @"DYKillerProfileGuideBannerMode";
// 移除观看历史、全部功能等入口所在的整行，不占位。
static NSString *const DKKeyProfileRemoveServiceArea = @"DYKillerProfileRemoveServiceArea";
// 分页开关：开启即移除对应分页。
static NSString *const DKKeyProfileRemovePostTab      = @"DYKillerProfileRemovePostTab";
static NSString *const DKKeyProfileRemoveDailyTab     = @"DYKillerProfileRemoveDailyTab";
static NSString *const DKKeyProfileRemoveFavoriteTab  = @"DYKillerProfileRemoveFavoriteTab";
static NSString *const DKKeyProfileRemoveLikeTab      = @"DYKillerProfileRemoveLikeTab";
static NSString *const DKKeyProfileRemoveFootprintTab = @"DYKillerProfileRemoveFootprintTab";

#pragma mark - 功能组：媒体保存

// 作品长按面板里的保存项；保存视频 / 保存当前图片开启时移除原生「保存至相册」。
static NSString *const DKKeyMediaSaveVideo         = @"DYKillerMediaSaveVideo";
static NSString *const DKKeyMediaSaveCurrentImage  = @"DYKillerMediaSaveCurrentImage";
static NSString *const DKKeyMediaSaveAllImages     = @"DYKillerMediaSaveAllImages";
static NSString *const DKKeyMediaSaveCover         = @"DYKillerMediaSaveCover";
static NSString *const DKKeyMediaSaveMusic         = @"DYKillerMediaSaveMusic";
// 评论长按「保存到相册」改由插件保存图片、实况与视频评论。
static NSString *const DKKeyMediaSaveComment       = @"DYKillerMediaSaveComment";
// 评论表情：长按菜单与单击后的表情页增加「保存表情包」。
static NSString *const DKKeyMediaSaveCommentSticker = @"DYKillerMediaSaveCommentSticker";
// 抖音原生的评论图片 / 实况保存不带水印。
static NSString *const DKKeyCommentImageNoWatermark     = @"DYKillerCommentImageNoWatermark";
static NSString *const DKKeyCommentLivePhotoNoWatermark = @"DYKillerCommentLivePhotoNoWatermark";
// 私信表情消息长按菜单、单击后的表情页、表情面板长按预览增加「保存表情包」。
static NSString *const DKKeyMediaSaveChatSticker   = @"DYKillerMediaSaveChatSticker";
static NSString *const DKKeyMediaSaveHaptic        = @"DYKillerMediaSaveHaptic";
// 通用提示面板的材质单选：总开关关时为系统模糊，开时按清透档取 Regular / Clear。
static NSString *const DKKeyMediaSaveGlass         = @"DYKillerMediaSaveGlass";
static NSString *const DKKeyMediaSaveGlassClear    = @"DYKillerMediaSaveGlassClear";

#pragma mark - 功能组：备份工具

// 备份工具页的四个动作行，只作设置项 identifier，不写 NSUserDefaults。
static NSString *const DKKeyBackupExport  = @"DYKillerBackupExport";
static NSString *const DKKeyBackupRestore = @"DYKillerBackupRestore";
static NSString *const DKKeyBackupUndo    = @"DYKillerBackupUndo";
static NSString *const DKKeyBackupReset   = @"DYKillerBackupReset";
// 上次导出备份的时间（NSDate）；不属于任何设置项，不进备份、恢复默认也不清。
static NSString *const DKKeyBackupLastExportDate = @"DYKillerBackupLastExportDate";

#pragma mark - 设置页

// 「液态玻璃 (iOS26+)」子页入口的 identifier（不写值），供玻璃守卫在低系统灰显整个入口。
static NSString *const DKKeySettingsPageGlass = @"DYKillerPageLiquidGlass";

#pragma mark - 功能组：调整范围

// 扩展所有缩放与位移：开启后 DKAdjustRange 登记的各项按扩展范围生效。开启前须确认，不进备份。
static NSString *const DKKeyAdjustRangeExtended = @"DYKillerAdjustRangeExtended";

#pragma mark - 功能组：快捷入口

// 个人主页 DYKiller 设置入口总开关（只作用于自己的主页）。
static NSString *const DKKeyProfileSettingsEntry     = @"DYKillerProfileSettingsEntry";
// 入口位置（单选，整数）：0「功能区」/ 1「顶部」/ 2「顶部+功能区」。
static NSString *const DKKeyProfileSettingsEntryPosition = @"DYKillerProfileSettingsEntryPosition";
// 入口文字（单选，整数）：0「DYKiller」/ 1「插件设置」。
static NSString *const DKKeyProfileSettingsEntryName = @"DYKillerProfileSettingsEntryName";

#pragma mark - 功能组：调试工具

static NSString *const DKKeyDebugInspectorEnabled = @"DYKillerDebugInspectorEnabled";
static NSString *const DKKeyRuntimeLogEnabled = @"DYKillerRuntimeLogEnabled";
static NSString *const DKKeyRuntimeLogView = @"DYKillerRuntimeLogView";
static NSString *const DKKeyRuntimeLogExport = @"DYKillerRuntimeLogExport";
static NSString *const DKKeyRuntimeLogClear = @"DYKillerRuntimeLogClear";
// 仅作设置入口标识；在线配置与开关由独立配置引擎保存，不纳入通用备份。
static NSString *const DKKeyRuntimeConfigSettings = @"DYKillerRuntimeConfigSettings";

#pragma mark - 功能组：视频特色交互（刷新率胶囊 / 玻璃圆底 / 音乐盘弧形菜单 / 进度宠物）

// 顶部实时刷新率（Hz）胶囊：0 关闭 / 1 替换搜索位置（点击仍可搜索）/ 2 搜索左侧并列
static NSString *const DKKeyTopBarFPSBadge      = @"DYKillerTopBarFPSBadge";
// 刷新率颜色模式：0 随帧率变色 / 1 彩虹流光 / 2 纯白跟随玻璃
static NSString *const DKKeyTopBarFPSColorMode  = @"DYKillerTopBarFPSColorMode";

// 互动按钮玻璃圆底（点赞/评论/收藏/分享/唱片外圈）：支持 iOS 26 液态玻璃与低版本磨砂回退
static NSString *const DKKeyInteractionGlass      = @"DYKillerInteractionGlass";
static NSString *const DKKeyInteractionGlassClear = @"DYKillerInteractionGlassClear";

// 音乐唱片悬浮交互盘 & 双层弧形快捷菜单
static NSString *const DKKeyDiscRadialMenu      = @"DYKillerDiscRadialMenu";
// 0 参考视频五键弧形 / 1 双层快捷菜单。
static NSString *const DKKeyDiscMenuStyle       = @"DYKillerDiscMenuStyle";
static NSString *const DKKeyDiscTapClean        = @"DYKillerDiscTapClean";
// 拖动轨迹样式：0 趣味萌虫 / 1 星尘流光 / 2 炫彩光束 / 3 极简光点。
static NSString *const DKKeyDiscDragTrailStyle  = @"DYKillerDiscDragTrailStyle";
static NSString *const DKKeyDiscParticles       = @"DYKillerDiscParticles";

// 进度条奔跑小宠物：开关与样式（0 灵动萌猫 / 1 像素小狗 / 2 星光精灵 / 3 自定义图片）
static NSString *const DKKeyProgressPet         = @"DYKillerProgressPet";
static NSString *const DKKeyProgressPetStyle    = @"DYKillerProgressPetStyle";
static NSString *const DKKeyProgressPetIcon     = @"DYKillerProgressPetIcon";

#pragma mark - 功能组：AppBadge 顶部药丸

static NSString *const DKKeyAppBadgeEnabled     = @"DYKillerAppBadgeEnabled";
static NSString *const DKKeyAppBadgePage        = @"DYKillerAppBadgePage";

#pragma mark - 功能组：隐私安全与免登录（DYYY + 抖音助手）

static NSString *const DKKeyJailbreakBypass          = @"DYKillerJailbreakBypass";
static NSString *const DKKeyPreventWatchOnce         = @"DYKillerPreventWatchOnce";
static NSString *const DKKeyDisableReadReceipt       = @"DYKillerDisableReadReceipt";
static NSString *const DKKeyDisableTypingIndicator   = @"DYKillerDisableTypingIndicator";
static NSString *const DKKeyBlockActiveUpload        = @"DYKillerBlockActiveUpload";
static NSString *const DKKeyDisableProfileVisitUpload = @"DYKillerDisableProfileVisitUpload";
static NSString *const DKKeyDisableAwemeViewUpload   = @"DYKillerDisableAwemeViewUpload";
static NSString *const DKKeyEnableLoginBypass        = @"DYKillerEnableLoginBypass";

#pragma mark - 功能组：悬浮倍速与清屏

static NSString *const DKKeyFloatSpeedButton         = @"DYKillerFloatSpeedButton";
static NSString *const DKKeyFloatSpeedStickEdge      = @"DYKillerFloatSpeedStickEdge";
static NSString *const DKKeyFloatSpeedAutoHide       = @"DYKillerFloatSpeedAutoHide";
static NSString *const DKKeyFloatSpeedOptions        = @"DYKillerFloatSpeedOptions";
static NSString *const DKKeyFloatSpeedDefault        = @"DYKillerFloatSpeedDefault";
static NSString *const DKKeyFloatSpeedLongPress      = @"DYKillerFloatSpeedLongPress";
static NSString *const DKKeyFloatSpeedGesture        = @"DYKillerFloatSpeedGesture";
static NSString *const DKKeyFloatSpeedReset          = @"DYKillerFloatSpeedReset";
static NSString *const DKKeyFloatClearButton         = @"DYKillerFloatClearButton";
static NSString *const DKKeyFloatClearStickEdge      = @"DYKillerFloatClearStickEdge";
static NSString *const DKKeyFloatClearHideStatusBar  = @"DYKillerFloatClearHideStatusBar";
static NSString *const DKKeyFloatClearHidePauseIcon  = @"DYKillerFloatClearHidePauseIcon";
static NSString *const DKKeyFloatClearHideProgress   = @"DYKillerFloatClearHideProgress";
static NSString *const DKKeyFloatClearHideTabBar     = @"DYKillerFloatClearHideTabBar";
static NSString *const DKKeyFloatClearReset          = @"DYKillerFloatClearReset";

#pragma mark - 功能组：播放、画质与界面扩展（DYYY + 抖音助手）

static NSString *const DKKeyEnableAutoPlayNext       = @"DYKillerEnableAutoPlayNext";
static NSString *const DKKeyEnableBackgroundListen   = @"DYKillerEnableBackgroundListen";
static NSString *const DKKeyDisableCastVPNCheck      = @"DYKillerDisableCastVPNCheck";
static NSString *const DKKeyHighestVideoQuality      = @"DYKillerHighestVideoQuality";
static NSString *const DKKeyHDRMode                  = @"DYKillerHDRMode";
static NSString *const DKKeyHideStatusBar            = @"DYKillerHideStatusBar";
static NSString *const DKKeyHideChapterPoints        = @"DYKillerHideChapterPoints";
static NSString *const DKKeyHideVideoProgress        = @"DYKillerHideVideoProgress";
static NSString *const DKKeyCommentPausePlayback     = @"DYKillerCommentPausePlayback";
static NSString *const DKKeyCommentExactTime         = @"DYKillerCommentExactTime";
static NSString *const DKKeyShowExactInteractionCounts = @"DYKillerShowExactInteractionCounts";
static NSString *const DKKeyGlobalTransparency       = @"DYKillerGlobalTransparency";
static NSString *const DKKeyDisableDoubleTapLike     = @"DYKillerDisableDoubleTapLike";
static NSString *const DKKeyDisableHomeRefresh       = @"DYKillerDisableHomeRefresh";
static NSString *const DKKeyDefaultEnterWorks        = @"DYKillerDefaultEnterWorks";
static NSString *const DKKeyDisableAutoEnterLive     = @"DYKillerDisableAutoEnterLive";
static NSString *const DKKeyDisableLivePCDN          = @"DYKillerDisableLivePCDN";
static NSString *const DKKeyLiveDefaultQuality       = @"DYKillerLiveDefaultQuality";
static NSString *const DKKeyHideTeenMode             = @"DYKillerHideTeenMode";
static NSString *const DKKeyBlockAppUpdate           = @"DYKillerBlockAppUpdate";
static NSString *const DKKeyShakeExportViewTree      = @"DYKillerShakeExportViewTree";
static NSString *const DKKeyDoubleFingerSettings     = @"DYKillerDoubleFingerSettings";
static NSString *const DKKeyDoubleTapMenu            = @"DYKillerDoubleTapMenu";
static NSString *const DKKeyVirtualLocationEnabled   = @"DYKillerVirtualLocationEnabled";
static NSString *const DKKeyVirtualLocationCity      = @"DYKillerVirtualLocationCity";
static NSString *const DKKeyCommentFontColorEnabled  = @"DYKillerCommentFontColorEnabled";
static NSString *const DKKeyCommentFontColor         = @"DYKillerCommentFontColor";
static NSString *const DKKeyCommentBlurCompat        = @"DYKillerCommentBlurCompat";
static NSString *const DKKeyCommentCopyMusicText     = @"DYKillerCommentCopyMusicText";
static NSString *const DKKeyLongPressCopyBio         = @"DYKillerLongPressCopyBio";

#pragma mark - 功能组：媒体下载与交互增强

static NSString *const DKKeySaveAlbumDescription     = @"DYKillerSaveAlbumDescription";
static NSString *const DKKeyForceDownloadUnlock      = @"DYKillerForceDownloadUnlock";
static NSString *const DKKeySaveAvatarEnabled        = @"DYKillerSaveAvatarEnabled";
static NSString *const DKKeyAutoSelectOriginalPhoto  = @"DYKillerAutoSelectOriginalPhoto";
static NSString *const DKKeyParseApiURL              = @"DYKillerParseApiURL";
static NSString *const DKKeyParseApiDownload         = @"DYKillerParseApiDownload";

// 解析接口请求：原画使用 quality=origin，多画质在下载前选择。
static NSString *const DKKeyOriginalQualityAPI       = @"DYKillerOriginalQualityAPI";
static NSString *const DKKeyQualitySelector          = @"DYKillerQualitySelector";
static NSString *const DKKeyFakeFansClubLevel        = @"DYKillerFakeFansClubLevel";
static NSString *const DKKeyVoiceCustomDuration      = @"DYKillerVoiceCustomDuration";
static NSString *const DKKeyExchangeMediaUnlock      = @"DYKillerExchangeMediaUnlock";
static NSString *const DKKeyHideIMSearch             = @"DYKillerHideIMSearch";

#pragma mark - 功能组：额外内容过滤（DYYY）

static NSString *const DKKeyFilterFriendsVideo       = @"DYKillerFilterFriendsVideo";
static NSString *const DKKeyFilterPhotoWorks         = @"DYKillerFilterPhotoWorks";
static NSString *const DKKeyFilterPlainText          = @"DYKillerFilterPlainText";
static NSString *const DKKeyFilterHotSpot            = @"DYKillerFilterHotSpot";
static NSString *const DKKeyFilterAIInteraction      = @"DYKillerFilterAIInteraction";
static NSString *const DKKeyFilterKeywords           = @"DYKillerFilterKeywords";
static NSString *const DKKeyFilterUsers              = @"DYKillerFilterUsers";
static NSString *const DKKeyFilterProp               = @"DYKillerFilterProp";
static NSString *const DKKeyFilterMinDuration        = @"DYKillerFilterMinDuration";
static NSString *const DKKeyFilterMaxDuration        = @"DYKillerFilterMaxDuration";

#pragma mark - 功能组：DY778 融合入口（不写默认值、排除备份）

static NSString *const DKKeyDY778Home                = @"DYKillerDY778Home";
static NSString *const DKKeyDY778Recall              = @"DYKillerDY778Recall";
static NSString *const DKKeyDY778EditHistory         = @"DYKillerDY778EditHistory";
static NSString *const DKKeyDY778Radar               = @"DYKillerDY778Radar";
static NSString *const DKKeyDY778Spark               = @"DYKillerDY778Spark";
static NSString *const DKKeyDY778TimeLabel           = @"DYKillerDY778TimeLabel";
static NSString *const DKKeyDY778LuckyBag            = @"DYKillerDY778LuckyBag";
static NSString *const DKKeyDY778LiveLike            = @"DYKillerDY778LiveLike";
static NSString *const DKKeyDY778LiveInfo            = @"DYKillerDY778LiveInfo";
static NSString *const DKKeyDY778Playback            = @"DYKillerDY778Playback";
static NSString *const DKKeyDY778Confirm             = @"DYKillerDY778Confirm";
static NSString *const DKKeyDY778Fans                = @"DYKillerDY778Fans";
static NSString *const DKKeyDY778DisplayStats        = @"DYKillerDY778DisplayStats";
static NSString *const DKKeyDY778ListClear           = @"DYKillerDY778ListClear";
static NSString *const DKKeyDY778SuspectedAds        = @"DYKillerDY778SuspectedAds";
static NSString *const DKKeyDY778Cache               = @"DYKillerDY778Cache";
// 本地消息主页装扮，账号配置由独立模块保存，此键只作设置入口标识。
static NSString *const DKKeyMessageStudioSettings     = @"DYKillerMessageStudioSettings";
static NSString *const DKKeyAIMessageSettings         = @"DYKillerAIMessageSettings";
static NSString *const DKKeyProfileStudioSettings     = @"DYKillerProfileStudioSettings";

// 三段式液态玻璃底栏（iOS 26+）：主三图标胶囊 + 中间「⚡ ✈」快捷双胶囊 + 右侧个人头像圆钮。
static NSString *const DKKeyGlassTabBarTriPod        = @"DYKillerGlassTabBarTriPod";

#endif /* DKKeys_h */
