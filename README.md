# Douyin-Assistant

![Douyin-Assistant](./assets/banner.svg)

iOS 抖音界面与作品工具，当前版本 **0.8.13**。

[安装包下载](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) · [构建状态](https://github.com/Rita6333/iOS-Douyin-Assistant/actions/workflows/build.yml)

## 闪电快捷菜单

点击三段式底栏的闪电，打开液态玻璃作品工具：

- 下载视频；图集作品自动显示“下载图集”。
- 下载音频，完成后可通过系统面板存储到“文件”。
- 复制作品完整文案。
- 下载视频封面。
- 打开功能设置或拍摄。

双击闪电仍可直接拍摄，长按切换倍速。底栏独立拍摄键保持隐藏，长按右侧头像也可进入设置。

菜单按打开时的作品保存资源快照，避免切页或模型复用后下载到另一作品；离开场景或取消时撤回未执行操作。没有可用作品的页面会禁用媒体操作。

## 功能设置

设置入口按用途整理，功能集中在以下类别：

- 界面与外观：液态玻璃、顶栏和底栏、互动按钮、评论背景及页面精简。
- 视频与播放：音乐唱片菜单、清屏、进度条宠物、播放画质和手势。
- 媒体与复制：视频、图集、实况、音频、封面、文案及接口解析。
- 消息与直播：消息记录、聊天时间、互动提示及直播工具。
- 隐私与过滤：浏览隐私、推荐流过滤和防误触。
- 工具与备份：诊断、配置备份、恢复和重置。

相同功能通过统一入口配置。底层持久化标识保留兼容，升级可沿用已有设置和备份。

评论玻璃适配新版 Swift 面板与列表。实际显示需在设备安装后确认。

飞机“一键发送给最近分享对象”仍在适配，目前记录诊断并提示状态；尚未启用直接发送。

## 安装包

| 环境 | 文件 |
| --- | --- |
| Rootful | `Douyin-Assistant_0.8.13_arm-rootful.deb` |
| Rootless | `Douyin-Assistant_0.8.13_arm64-rootless.deb` |
| RootHide | `Douyin-Assistant_0.8.13_arm64e-roothide.deb` |
| 动态库 | `Douyin-Assistant.dylib` |

在 [GitHub Releases](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) 下载适合自己安装环境的文件。

插件最低系统为 iOS 14；原生液态玻璃功能需要 iOS 26 或以上。

## 诊断日志

从“工具 → 调试 → 诊断日志”查看、导出或清空。日志有容量限制，不记录聊天正文或联系人信息，不自动上传。

若评论玻璃无效，打开评论区后导出日志；最近分享诊断需在正常使用中通过原生入口分享一次视频，再导出日志。

## 构建

需要 macOS、Xcode（iOS 26 SDK）和 Theos：

```bash
make all-packages
```

GitHub Actions 会运行测试、编译三种安装包和动态库、校验文件并发布。发布标题与下载文件统一使用 Douyin-Assistant。

## 来源与许可

作者：RITA。许可见 [LICENSE](./LICENSE)，历史整合来源见 [来源记录](./ATTRIBUTIONS.md)。