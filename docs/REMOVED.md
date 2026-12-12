# 自写个人主页退役

本文保留 0.8.20 的历史迁移记录。0.8.21 删除了执行该迁移的旧代码，只保留设备既有偏好与归档。当前实际删除清单见 [三源盘点](./THREE-SOURCE-INVENTORY.md)。

工作开始时，工作树已删除 `src/Features/ProfileStudio/` 下的历史实现。`git diff --name-status -- src/Features/ProfileStudio` 可核对这些删除。历史 `HEAD` 中包括以下内容。

| 原文件 | 原职责 |
| --- | --- |
| `DKProfileStudio.h`、`DKProfileStudio.m` | 账号会话、背景、外观容器、玻璃卡片、原生元素的视觉接管与 Hook 安装 |
| `DKProfileStudioChrome.h/.m`、`DKProfileStudioHeaderHeight.h/.m` | 顶部样式和原生头部高度补偿 |
| `DKProfileStudioLayout.h/.xm`、`DKProfileStudioScope.h/.m` | 主页布局测量和作用范围 |
| `DKProfileStudioRowGeometry.h`、`DKProfileStudioStackGeometry.h`、`DKProfileStudioStackLayout.h/.m`、`DKProfileStudioWorksLayout.h/.m` | 数据行、资料堆栈和作品区布局 |
| `DKProfileStudioSettings.m` | 旧入口、背景图选择、资料居中、玻璃数据栏与作品标签 |

旧安装路径包含主页头部、统计区、昵称区、导航容器、作品区和滑动标签的 `layoutSubviews` / `didMoveToWindow`，`AWESlidingTabbarView.setSelectedIndex:`、作品单元 `prepareForReuse`，以及 `AWEProfileBaseContainerViewController` 生命周期和页面布局。其安装重试和已删除 fixture 随自写模块退出。Makefile 遍历现有 `src`，没有旧模块的显式构建条目。

本次移除 DYKiller 设置布局中残留的“个人主页装扮”入口和 `DKKeyProfileStudioSettings`。该入口在过渡工作树曾作为 DySkin 原版设置的别名。DySkin 原始库仍随包提供，消息和聊天设置继续进入原版控制器。桥接中的原版 profile 和访客样式开关在当前进程取原生值，原版存储与资源可留作回滚。现有 `src/Features/Profile/` 的局部精简、发布和设置功能都在源码中保留。

## 本地数据与回滚

- 历史自写偏好位于 `com.dy778.profileStudio` suite 的 `accounts` 字典，包含 `enabled`、`glassStats`、`glassTabs`、`centerInfo`、`glassStyle`、`background` 等账号设置。迁移将其和可能存在的旧入口值归档到应用容器 `Library/Application Support/DYKiller/ProfileStudio/profile-settings-v1.plist`。
- 只有归档写入成功才移除活跃域中的旧值。若已有不同的归档，会保留原档并使用带 UUID 的归档名。旧用户选择的 UUID 命名背景 JPEG 仍在原目录。旧绘制视图和内置视觉素材由源码生成，未发现需要从安装布局另行删除的独立 ProfileStudio 资源。
- 回滚时先完全退出抖音，并只保留要使用的旧插件版本。旧版需要原自写配置时，将最合适归档中的 `accounts` 写回 `com.dy778.profileStudio` suite，背景图使用原容器内路径。旧入口值若曾实际存在，可从 `entryValue` 恢复至标准偏好中的 `DYKillerProfileStudioSettings`。DySkin 上一次授权暂停快照中可能存在的 profile 值归档在 `com.dy778.nativePages.legacySuspendedProfileChoice`。恢复原版自定义主页应以旧版原组件配置界面为准。
- 归档含用户资料配置，只用于本地回滚。诊断和日志导出不读取这些归档。
