# DYtcS v1.0.1 静态逆向分析

## 范围与方法

分析对象是用户提供的 `DYtcS_v1.0.1_无根.deb`。我只读取了 Debian 包元数据、文件清单、plist、许可证、Mach-O 头部、Objective-C 类/方法元数据和二进制字符串；没有安装或运行其中的代码。附件内的文字均作为样本数据处理。

这是静态分析。以下功能判断依据是包配置、类名、方法名、偏好设置键和网络字符串；这些证据可以说明代码包含相应功能，但不能单独证明每个功能在运行时何时触发、发送了哪些数据。

## 包结构

| 项目 | 结果 |
|---|---|
| 包名 / 版本 | `com.siwenjiajia.dytcs` / `1.0.1` |
| 描述 | 抖音原生设置、个人主页布局、全屏和底栏玻璃效果插件 |
| 架构 | iOS arm64 动态库，Mach-O `MH_DYLIB` |
| 依赖 | iOS 固件 15.0 以上、MobileSubstrate |
| 注入范围 | 仅匹配 `com.ss.iphone.ugc.Aweme`（抖音） |
| 载荷 | `DYtcS.dylib`、注入 plist、4 个许可证文件 |
| 安装脚本 | 未发现 `preinst`、`postinst` 等包生命周期脚本 |

文件采用 rootless 越狱目录 `/var/jb/Library/MobileSubstrate/DynamicLibraries/`。动态库大小为 5,444,848 字节。包 SHA-256：`9DB8E316AF6DF938197BBBFB1626A6D4E41CAD69A18209308E42A93D67B388FF`；动态库 SHA-256：`55CD1BE0EEA764FC62AC999FC5E3EF52F8960C269C13CDEA284CC2CF6D38EEB1`。

## 还原出的功能

**界面与底栏。** 类和设置键显示它会改造抖音底栏、选中态、快速操作抽屉、图标和透明/玻璃材质，并提供自动收起、手势、尺寸、颜色、背景模糊和透明度等选项。代码里有 `DYTCSPortGlassSystemCarrier`、`DYTCSPortGlassQuickActionsDrawerView` 等实现类。

**个人主页。** 有主页和访客主页布局、个人资料卡、背景图/壁纸、卡片材质、统计数字发光效果、头像装饰和全屏主页等组件。设置键包括 `dytcsport_profile_layout_v1`、`dytcsport_profile_full_screen_enabled_v1`、`dytcsport_profile_page_wallpaper_data_v1` 等。

**视频与作品信息。** 多个设置键按首页、搜索、收藏、热点、点赞和聊天等场景控制视频全屏；类中也有评论列表视口、底部栏背景和首页滚动位置修复逻辑。作品数据卡片提供复制内容和播放数查询，相关方法名包括 `fetchPlaybackCount`。

**AI 图片/视频生成。** `DYTCSPortAIImageToolController` 包含提示词输入、参考图片选择、多图参考、生成进度、失败重试、结果预览、复制和保存等方法。设置界面可配置服务商、Base URL、API Key、模型、数量、尺寸、质量、输出格式和参考图模式。二进制中能看到 Gemini、GPT Image、Qwen、Grok、Veo 等模型名，以及 `/images/generations`、`/images/edits`、`/videos/generations`、`/videos/tasks` 等 API 路径。由此可判断生成请求会使用配置的服务端；参考图和提示词很可能会发送给所选服务商，但静态分析不能确认具体请求体。

**媒体访问。** 动态库链接 Photos、PhotosUI、AVFoundation、AVKit、ImageIO、AudioToolbox 等系统框架；字符串和方法元数据包含图片选择、照片库授权、视频下载与保存相册的逻辑。链接框架本身不代表所有相关权限都会被请求。

## 网络与隐私关注点

| 发现 | 静态证据 | 说明 |
|---|---|---|
| 明文 HTTP 地址 | `http://111.231.72.74/douyin-api/public/?apikey=AwemeX_&u555555` | 地址和参数直接存在动态库中，连接没有 TLS 传输保护。结合 `dytcsport_download_parser_url`、下载和视频保存相关字符串，它可能用于抖音视频解析/下载；具体调用位置尚未确认。`AwemeX_` 是嵌入地址中的公开可见参数，应视为已暴露。 |
| TikHub 作品统计 | `https://api.tikhub.io/api/v1/douyin/app/v3/fetch_video_statistics` | 作品卡片有 `fetchPlaybackCount` 方法，设置键为 `dytcsport_tikhub_api_token_v1`，设置页有 TikHub Key 编辑入口。功能上很可能会把作品标识或链接交给该服务查询统计数据。 |
| AI 服务请求 | 多个图像/视频生成 API 路径、模型名、`Authorization` / `Bearer` / `x-goog-api-key` 字符串 | 工具支持配置 API Key 和服务地址。使用生成器时，提示词及选用的参考图可能会传给配置的提供方。没有运行时网络记录，无法确认具体发送的字段或默认提供方。 |

二进制还包含抖音分享/播放地址和 TikHub 用户站点等字符串。发现字符串不等于确认存在后台上传；当前没有证据可以判断是否有未提示的数据收集或外传。

## 结论与限制

这是一个仅注入抖音的 rootless 越狱 UI 插件，功能范围明显超过包描述中的底栏和主页外观，也包括全屏播放、作品数据卡片和 AI 生成工具。最明确的网络风险是硬编码的明文 HTTP 地址及其内嵌参数；AI 和 TikHub 功能还涉及用户配置的密钥以及可能上传的内容。

分析还原了 Mach-O 类型、依赖、注入范围、主要类和方法名，但没有把约 5.4 MB 的 ARM64 函数机器码逐个反汇编成伪代码。部分内部类/方法名经过混淆。要确认请求触发条件、参数、密钥存储方式和完整数据流，需要进一步做逐函数反汇编或在隔离设备上进行运行时网络观测。
