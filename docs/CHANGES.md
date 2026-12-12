# 0.8.21 三源集成验证

## 已完成的工作

- 删除 608 个已盘点文件，保留主插件、授权、加载、诊断、DySkin 桥接和两个来源适配入口。精确删除、保留及本地回滚副本见 [文件盘点](./THREE-SOURCE-INVENTORY.md)。
- 两份配套库复用一套代码有效载荷检查。DySkin 包内原件逐字节校验。DYins 原始档案第 0 页签名校验失败，故打包使用 ldid 给暂存副本签名。已验证一份临时签名副本的 19 页签名哈希，去签名结构后的载荷哈希为 `bff3e9ec188234c49932bf80a8b51835025f502ffa2f6ca173666cde68b2fe74`。包内不分发 DYins plist 自动注入配置。
- 退役原设置业务集合、资料覆盖、消息和直播等自写模块，保留原有授权平台。未清除设备上的旧设置、资料或缓存文件。
- 历史 0.8.20 的诊断结论仍可查 [诊断记录](./DIAGNOSIS.md) 和 [旧主页移除记录](./REMOVED.md)。0.8.21 的当前 Hook、设置键和页面责任见 [当前 Hook 清单](./HOOKS.md)。

## 验证结果

| 检查 | 结果 |
| --- | --- |
| 源码守卫、固定版本 Logos 守卫 | 6 个初始化入口，3 个生成构造器通过。 |
| 构造器测试、授权平台测试 | 分别 12 项、23 项通过。 |
| Clang 本地静态核验 | arm64 与 arm64e 的 iOS 14 目标 ARM/ARC，使用本地 iOS 16.4 头文件和实际 Logos 生成的 Objective-C++。当前 Apple 运行时和链接步骤未执行。 |
| 样本和包测试 | 5 项静态通过，当前发布包用例因缺少 0.8.21 产物跳过。历史 0.8.19 三个 deb 静态对照的 6 项通过。使用历史主库与签名后的 DYins 构造的临时包结构 fixture 也通过 6 项，验证当前四文件布局和签名校验分支。 |
| DYins 独立签名核验 | 原档被签名校验拒绝，ldid 暂存副本通过有效载荷和 19 页哈希。 |
| 残留检查 | 在活动 `src/`、Makefile 和工作流中搜索旧 ProfileStudio、资料覆盖、Recall、雷达、续火、热配置、DySkin 首次迁移、标题和聊天自绘符号，零命中。唯一 Logos 业务入口为宿主设置 getter。 |
| DySkin 及映像守卫运行 fixture | 可生成 DySkin 测试代码，双架构静态检查通过。当前 Windows 无 macOS Foundation，运行 fixture 留给 macOS CI。 |
| `make package-rootful / package-rootless / package-roothide / all-packages` 和 `bash .github/scripts/build-packages.sh` | 已尝试，退出 2。Mac 工具链脚本拒绝 Windows。临时下载 Theos makefile 后复试，仍因当前平台不支持 iPhone 目标退出。 |
| `bash .github/scripts/verify-assets.sh` | 已尝试，退出 1，缺少 0.8.21 rootful deb。历史包没有被构建清理。 |

## 真机矩阵

1. 只安装一个新主包，确认诊断只有一个主映像及一个配套 DySkin 和 DYins。若发现外置 DYtcS，移除独立注入后再重启。DYtcS 编译诊断层无独立 dylib。
2. 测试未授权、已激活待重启、授权有效、前后台切换和断网。DYins 仅在启动和加载前门禁均通过后载入。已载入的还原库没有受支持的运行中卸载接口，授权变更后完全退出可确保下一进程重新检查。
3. 对照 DySkin 的 `loaded`、`initialized`、`config` 和刷新，打开原消息与私信设置。检查本人和访客主页为原生，页面滚动、发布和抖音原生设置可用。
4. 检查 DYins 的两项窗体入口以及可选消息提示、长按面板入口，观察 IMP 所属映像和挂载数。分别核验静态已知的缺口与实际效果。正式版和 iOS 15+ 以外按原范围跳过。
5. 按诊断中的 8 个候选 ABI、12 个偏好及原包依赖记录 DYtcS 兼容性。静态重建层运行时不接管任何业务页面。

从「抖音 → 设置 → 抖音助手 → 诊断日志」查看与导出，持久日志在应用容器 `Library/Application Support/DYKiller/Logs`。未启动授权时查看授权提示和系统日志。0.8.21 完整产物需要在 macOS CI 生成。
