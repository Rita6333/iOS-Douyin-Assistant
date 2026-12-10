<div align="center">

<img src="./assets/icon.png" alt="抖音助手 图标" width="96" height="96" />

<br /><br />

<img src="./assets/banner.svg" alt="抖音助手 v0.8.12 by RITA" width="100%" />

<br /><br />

<a href="https://github.com/Rita6333/iOS-Douyin-Assistant/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/Rita6333/iOS---Douyin/build.yml?branch=main&style=for-the-badge&logo=githubactions&logoColor=white&label=CI%20Build" alt="CI Build" /></a>
<a href="https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest"><img src="https://img.shields.io/github/v/release/Rita6333/iOS---Douyin?style=for-the-badge&logo=github&logoColor=white&color=6366F1&label=Release" alt="Latest Release" /></a>
<a href="https://github.com/Rita6333/iOS-Douyin-Assistant/releases"><img src="https://img.shields.io/github/downloads/Rita6333/iOS---Douyin/total?style=for-the-badge&logo=icloud&logoColor=white&color=0EA5E9&label=Downloads" alt="Downloads" /></a>
<img src="https://img.shields.io/badge/Author-RITA-EC4899?style=for-the-badge&logo=github&logoColor=white" alt="Author RITA" />
<img src="https://img.shields.io/badge/Douyin-v41.4.0-FE2C55?style=for-the-badge&logo=tiktok&logoColor=white" alt="Douyin 41.4.0" />
<img src="https://img.shields.io/badge/iOS-14.0--26%2B-111827?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 14 to 26+" />
<img src="https://img.shields.io/badge/Arch-arm64%20%7C%20arm64e-0F172A?style=for-the-badge&logo=arm&logoColor=white" alt="arm64 arm64e" />
<img src="https://img.shields.io/badge/Toolchain-Xcode%2026%20%7C%20LLVM-2563EB?style=for-the-badge&logo=xcode&logoColor=white" alt="Xcode 26 LLVM" />
<a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-10B981?style=for-the-badge&logo=opensourceinitiative&logoColor=white" alt="MIT License" /></a>

<br /><br />

[特色交互](#showcase) &nbsp;&middot;&nbsp;
[架构整合](#architecture) &nbsp;&middot;&nbsp;
[功能矩阵](#features) &nbsp;&middot;&nbsp;
[安装包下载](#downloads) &nbsp;&middot;&nbsp;
[构建说明](#build) &nbsp;&middot;&nbsp;
[技术栈](#stack)

</div>

---

> [!NOTE]
> **抖音助手 v0.8.12（Author: RITA）** 基于统一设置引擎 `DKSettings`（**26 个设置子页**、**242 项注册开关/配置**、**397 个偏好键**），整合 7 个 iOS 抖音增强分支能力并消除重复 Hook 冲突，实装 **iOS 26 原生液态玻璃 (`UIGlassEffect`)、三段式液态玻璃底栏与双层弧形音乐唱片交互盘**。

---

<a id="showcase"></a>

## 特色交互展示

三段式底栏保持拍摄键隐藏：**单击闪电打开功能设置，双击闪电打开拍摄，长按闪电切换倍速**；右侧头像进入个人页。飞机的「一键发送给最近分享对象」正在适配，当前只记录接口诊断并提示，不打开好友面板或发送消息。

唱片菜单默认采用参考视频的五键弧形：单击唱片清屏，右侧保留圆环；长按后显示头像、赞、评、藏、转，滑动选择、松手触发。清屏圆环与菜单展开时共用同一位置。可在「唱片菜单样式」切回双层快捷菜单。

在 **插件工具 → 调试 → 诊断日志** 可查看、导出或清空日志。默认记录插件版本、关键操作、界面状态与错误码，不采集聊天内容或视频文案，不自动上传；后台写入并轮转，最多保留约 512 KiB。调试工具导出的 ZIP 也包含 `logs/runtime.log`。

v0.8.12 补齐新版 Swift 评论面板入口与列表背景处理，修复原生材质容器内的内容漏扫和玻璃探针误判；评论入口会记录实际开关状态及面板类型。最近分享诊断补齐请求、上下文、目标模型的类声明和真实回调类型，修复发送按钮事件漏采。安装后，在正常使用中通过抖音原生分享入口完成一次视频分享，再导出诊断日志；仅打开面板无法获得发送回调信息。此版本仍未启用飞机直接发送。

<div align="center">
  <img src="./assets/showcase-ui.svg" alt="抖音助手 交互布局示意图" width="100%" />
</div>

<br />

<table>
  <tr>
    <td width="50%" valign="top">
      <p>
        <img src="https://img.shields.io/badge/TopBar-FPS%20Glass%20Pill-0EA5E9?style=flat-square&logo=ios&logoColor=white" alt="FPS Glass Pill" />
      </p>
      <h4>顶栏实时刷新率玻璃胶囊</h4>
      <p>位于首页顶栏右侧（支持 <strong>替换搜索位并保留点击搜</strong> 或 <strong>搜索左侧并列</strong>），内置状态呼吸灯与 <code>CADisplayLink</code> 平滑帧率采样。</p>
      <code>DKTopBarFPSBadge.xm</code> &middot; 随帧率变色 / 彩虹流光 / 跟随玻璃
    </td>
    <td width="50%" valign="top">
      <p>
        <img src="https://img.shields.io/badge/iOS%2026-UIGlassEffect-06B6D4?style=flat-square&logo=apple&logoColor=white" alt="UIGlassEffect" />
      </p>
      <h4>互动按钮液态玻璃圆底</h4>
      <p>为视频右侧点赞、评论、收藏、分享及音乐唱片外圈注入圆形玻璃底座：iOS 26+ 调用原生 <code>UIGlassEffect</code>，低版本自动适配磨砂效果。</p>
      <code>DKInteractionGlass.xm</code> &middot; 支持普通玻璃与清透玻璃双模式
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <p>
        <img src="https://img.shields.io/badge/Gesture-Dual--Ring%20Disc%20Menu-EC4899?style=flat-square&logo=swift&logoColor=white" alt="Radial Disc Menu" />
      </p>
      <h4>音乐唱片双层弧形快捷菜单</h4>
      <p><strong>单击切换清屏</strong>（保留音乐唱片并跨视频保持）；<strong>长按拖拽</strong>展开内圈互动钮 + 外圈 4 枚曲面玻璃瓣（保存 / 原声 / 文案 / 倍速）。</p>
      <code>DKMusicDiscRadialMenu.{h,m}</code> &middot; 炫彩光束 / 趣味萌虫 / 极简光点轨迹
    </td>
    <td width="50%" valign="top">
      <p>
        <img src="https://img.shields.io/badge/Overlay-Progress%20Pet-8B5CF6?style=flat-square&logo=cplusplus&logoColor=white" alt="Progress Pet" />
      </p>
      <h4>进度条实时奔跑小宠物</h4>
      <p>紧随视频播放进度条当前位置同步移动与显隐，内置灵动萌猫、像素小狗、星光精灵三种矢量动画，并支持相册自选透明底 PNG 贴图。</p>
      <code>DKProgressPet.xm</code> &middot; 与显示视频时长及清屏状态无缝联动
    </td>
  </tr>
</table>

---

<a id="architecture"></a>

## 统一架构与去重策略

所有移植模块均已消除独立设置入口、重复手势拦截、重复消息防撤回与推荐过滤冲突，全部统一汇入 `DKKeys.h` 与 `DKSettingsLayout.m` 进行集中调度：

```mermaid
flowchart LR
    subgraph Sources ["合并来源与自研交互"]
        A["视频特色交互 (FPS / Glass / 唱片盘 / 萌宠)"]
        B["DY778 (SQLite 防撤回 / 雷达 / 火花 / 直播)"]
        C["DYYY 系列 (免登录 / 悬浮球 / HDR / 扩展过滤)"]
        D["DouyinHelper (14 项环境绕过 / 私信隐私)"]
        E["AppBadge (顶部药丸浮层)"]
    end

    subgraph Core ["DYKiller 统一内核"]
        F["DouyinHeaders.h 集中类声明与类别扩展"]
        G["DKKeys.h 统一键值映射 (391 Keys)"]
        H["DKSettingsLayout 25 子页与依赖互斥管理"]
        I["DKElementStack / DKProgressContainer 统一挂点"]
    end

    A --> I
    B --> H
    C --> G
    D --> G
    E --> H
    F --> Core
    Core --> J["单包输出: arm64 / arm64e / dylib"]
```

---

<a id="features"></a>

## 全量功能矩阵

| 分类 | 核心源码路径 | 整合能力概览 |
| :--- | :--- | :--- |
| **界面与液态玻璃** | `src/Features/Interaction/` `TabBar/` `TopBar/` `AppBadge/` | 顶栏/底栏/评论/搜索/分享/提示全面 iOS 26 液态玻璃化、顶部 AppBadge 药丸浮层、全局透明叠加、全屏适配、隐藏状态栏 |
| **隐私与风控屏蔽** | `src/Features/DYYY/` `src/Features/Helper/` | 免登录防弹窗与 GF/Dtrait 分身防风控、访客/浏览记录防上报、14 项越狱/环境探针拦截、防阅后即焚、屏蔽已读与正在输入、隐匿在线活跃状态 |
| **消息、雷达与直播** | `src/Features/DY778/` | SQLite 本地持久化消息防撤回与编辑历史、特别关注雷达监控、聊天火花保护、私信时间标签、直播福袋助手与自动点赞、开播时长/在线人数浮层、PCDN 禁用 |
| **无水印保存与解析** | `src/Features/MediaSave/` `src/Features/DYYY/` | 长按/双击/唱片菜单一键保存无水印视频、实况 LivePhoto、图集全选、原声音频、强制解锁防下载限制、保存自动写入作者/文案/时间至 EXIF & MP4 元数据、第三方接口解析 |
| **内容与画质过滤** | `src/Features/ContentFilter/` | 跳过开屏/穿山甲/信息流/激励 SDK 广告、关键词/用户/拍同款道具过滤、视频时长区间过滤、合集/图文/纯文字/热点/AI 过滤、HDR 屏蔽或过滤纯 HDR、强制最高码率播放 |
| **交互效率与辅助工具** | `src/Features/DYYY/` `Comment/` `Progress/` `Share/` | 可贴边悬浮倍速 & 悬浮清屏球（倍速与唱片菜单双向同步）、评论精准时间、完整互动精确数字、展开评论自动暂停播放、虚拟 IP 属地、摇一摇导出视图树、双指长按呼出设置 |

<details>
<summary>查看 7 个整合源模块与去重分配详情</summary>

<br />

| 来源模块 | 在本工程中的挂载路径 | 统一合并处理策略 |
| :--- | :--- | :--- |
| **DYKiller 核心** | `src/Settings/` &middot; `src/Features/*` | 作为主设置框架、液态玻璃体系、备份索引与设置检索中心 |
| **DY778 (`1.0-3`)** | `src/Features/DY778/` (`DKDY778Bridge.m`) | 移除原生独立设置入口，全部子页统一由 `DKDY778Bridge` 挂载入主菜单 |
| **Wtrwx / huami1314 / VexCove DYYY** | `src/Features/DYYY/` (`DKDYYYExtensions.xm`) | 保留无冲突独占能力，键值全部映射到 `DKKeys.h` 并消除重复手势/过滤勾子 |
| **AppBadge (`v1.4.4 / v1.4.5`)** | `src/Features/AppBadge/DKAppBadge.xm` | 去除独立弹窗触发，改为统一设置子页与灵动岛/刘海安全区自适应 |
| **DouyinHelper (`2.3.4-reversed`)** | `src/Features/Helper/DKHelperPrivacyHooks.xm` | 保留 14 项环境绕过、私信防销毁/已读回执、粉丝灯牌/语音伪装、SDK 广告屏蔽 |

</details>

---

<a id="downloads"></a>

## 产物与兼容列表

每次推送源码修改后，GitHub Actions 会自动在 `macos-26` 上构建并校验全部发布产物：

| 环境标识 | 产物文件名 | 适用越狱 / 注入方案 | 获取入口 |
| :--- | :--- | :--- | :--- |
| <img src="https://img.shields.io/badge/Rootless-arm64-0EA5E9?style=flat-square&logo=ios&logoColor=white" alt="Rootless" /> | `DYKiller_0.8.12_arm64-rootless.deb` | Dopamine / arm64 无根越狱设备 | [下载最新 Release](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) |
| <img src="https://img.shields.io/badge/Roothide-arm64e-6366F1?style=flat-square&logo=arm&logoColor=white" alt="Roothide" /> | `DYKiller_0.8.12_arm64e-roothide.deb` | RootHide Bootstrap / arm64e 设备 | [下载最新 Release](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) |
| <img src="https://img.shields.io/badge/Rootful-arm-10B981?style=flat-square&logo=gnubash&logoColor=white" alt="Rootful" /> | `DYKiller_0.8.12_arm-rootful.deb` | 传统有根越狱环境 | [下载最新 Release](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) |
| <img src="https://img.shields.io/badge/Dylib-Universal-FE2C55?style=flat-square&logo=llvm&logoColor=white" alt="Dylib" /> | `DYKiller.dylib` | TrollStore 巨魔注入 / 自签重打包 (Esign / Feather) | [下载最新 Release](https://github.com/Rita6333/iOS-Douyin-Assistant/releases/latest) |

---

<a id="build"></a>

## 构建与编译说明

由于液态玻璃模块使用了 iOS 26 SDK 新增的 `UIGlassEffect` 等接口，需使用包含 **Xcode (iOS 26 SDK)** 与 **Theos** 的 `macos-26` 环境进行构建：

```bash
# 完整编译 Rootful / Rootless / Roothide 三版本 deb 与通用 dylib
make all-packages
```

- 云端自动构建工作流：[.github/workflows/build.yml](./.github/workflows/build.yml)
- 产物校验与自动发版：[.github/workflows/publish-release.yml](./.github/workflows/publish-release.yml)

---

<a id="stack"></a>

## 技术栈与参考项目

<div align="center">

<img src="https://img.shields.io/badge/Apple_UIKit-000000?style=flat-square&logo=apple&logoColor=white" alt="UIKit" />
<img src="https://img.shields.io/badge/iOS_26_SDK-1D4ED8?style=flat-square&logo=ios&logoColor=white" alt="iOS 26 SDK" />
<img src="https://img.shields.io/badge/Objective--C%2B%2B-00599C?style=flat-square&logo=cplusplus&logoColor=white" alt="Objective-C++" />
<img src="https://img.shields.io/badge/Swift_Hooks-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift Hooks" />
<img src="https://img.shields.io/badge/LLVM_Clang-262D3A?style=flat-square&logo=llvm&logoColor=white" alt="LLVM Clang" />
<img src="https://img.shields.io/badge/SQLite_Persistence-003B57?style=flat-square&logo=sqlite&logoColor=white" alt="SQLite" />
<img src="https://img.shields.io/badge/Git_Unified_Tree-F05032?style=flat-square&logo=git&logoColor=white" alt="Git" />
<img src="https://img.shields.io/badge/GitHub_Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white" alt="GitHub Actions" />
<img src="https://img.shields.io/badge/macOS--26_Runner-18181B?style=flat-square&logo=macos&logoColor=white" alt="macOS 26 Runner" />

</div>

<details>
<summary>展开参考上游项目与协议说明</summary>

- `DYKiller` &middot; `DY778` &middot; `Wtrwx/DYYY` &middot; `huami1314/DYYY` &middot; `VexCove/DYYY` &middot; `AppBadge` &middot; `DouyinHelper`
- 开源协议：[**MIT License**](./LICENSE)

</details>

---

## 免责声明

> [!NOTE]
> 本项目仅供 iOS 逆向技术学习、研究与个人测试使用，严禁用于任何商业用途或违反法律法规之行为。下载、编译或使用本项目衍生的一切风险与后果（包括但不限于账号状态异常、数据丢失、应用崩溃或设备故障）均由使用者自行承担。
