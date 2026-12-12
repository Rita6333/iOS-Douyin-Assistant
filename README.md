# 抖音助手三源集成版

当前版本 **0.8.21**。在抖音「设置 → 抖音助手」进入授权、原版设置和诊断。

| 来源 | 集成方式 | 范围 |
| --- | --- | --- |
| DySkin 1.8.1 | 授权后由主插件校验并加载原版配套库 | 原版设置、消息和聊天界面。原生主页由桥接约束。 |
| DYins 1.1.1 还原版 | 授权后由主插件加载一份已签名、有效载荷经校验的配套库 | 仅保留进度时间、顶栏透明度、消息底部提示和长按面板四条部分还原链路。 |
| DYtcS 1.0.1 | 兼容检查层编入主插件 | 静态重建、非原 DYtcS 代码、待真机验证。核验映像、偏好和方法 ABI，候选业务 Hook 保持跳过。 |

DYins 的时间视图缺少时间数据生产者，顶栏透明度只恢复到通知，屏蔽范围是消息底部提示，长按面板当前只保留非空项。DYins 的原版 plist 用于确认宿主范围。未安装候选项和原版库实际未执行的代码不计为已实现功能。

## 安装

| 环境 | 文件 |
| --- | --- |
| Rootful | `Douyin-Assistant_0.8.21_arm-rootful.deb` |
| Rootless | `Douyin-Assistant_0.8.21_arm64-rootless.deb` |
| RootHide | `Douyin-Assistant_0.8.21_arm64e-roothide.deb` |

每个 deb 的自动注入入口为 `DYKiller.plist`。两份配套库放在主库旁的 `Douyin-Assistant/` 子目录。独立 dylib 安装时只注入 `Douyin-Assistant.dylib`，将两份配套文件放进同一个受支持的 App Frameworks 目录，并按设备的签名流程处理。用户已有的旧 tweak 或独立 DySkin、DYins、DYtcS 注入项应先退出并移除。历史安装包保留用于回滚。

主插件和 DySkin 最低 iOS 14。DYins 与 DYtcS 兼容检查使用原始目标范围，即正式抖音 `com.ss.iphone.ugc.Aweme` 与 iOS 15 以上。首次激活成功后请完全退出抖音再打开。日志在「设置 → 抖音助手 → 诊断日志」查看和导出。

## 构建

在 macOS 使用 Xcode、Theos 和 ldid 运行 `make all-packages`。CI 固定使用 `macos-26` 和固定 Logos 版本。运行 `bash .github/scripts/verify-assets.sh` 校验三个 deb、主 dylib 和两个配套 dylib。0.8.21 实际打包状态、每项 Hook 的责任方及真机检查步骤见交付文档。

- [三源盘点、重复项和文件清单](./docs/THREE-SOURCE-INVENTORY.md)
- [Hook、设置键及页面唯一入口](./docs/HOOKS.md)
- [构建和验收结果](./docs/CHANGES.md)
- [来源与许可](./ATTRIBUTIONS.md)
