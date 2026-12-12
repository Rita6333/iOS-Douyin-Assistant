# DYins 1.1.1 逆向还原工程

抖音（`com.ss.iphone.ugc.Aweme`）界面增强插件 DYins 的逆向结果：完整数据结构 + 可编译的还原工程。

详细分析在 `REPORT.md`，这里是速查。

## 目录

```
REPORT.md              逆向报告（结构、钩子机制、功能地图、验证程度）
data/
  hooks.csv            钩子表：类 / selector / 新实现地址 / 原始 IMP 槽位
  settings_catalog.csv 571 个设置键，190 条带标题与说明
  classes.csv          203 个自带类
  methods.csv          4,584 条方法（含类型编码与实现地址）
  strings_*.txt        5,541 条 C 字符串 / 2,828 条中文文案
src/                   还原源码
  DKSwizzle.m          钩子引擎（逐条还原）
  DKConfig.m           设置存储（NSUserDefaults + DYIns 前缀）
  DKProgressTimeView.m 进度条时间视图（类结构与行为还原）
  DKHooks.m            安装层 + 示例钩子
  DKMain.m             构造函数入口
  DKCompat.h           无 SDK 声明层
prebuilt/DYins.dylib   编好的 arm64 dylib
DYins.plist            注入过滤（只注入抖音）
tools/
  build.sh             交叉编译（zig cc，不需要 Xcode）
  patch_ios.py         把 LC_BUILD_VERSION 平台改成 iOS
```

## 编译

```sh
./tools/build.sh
```

不需要 Xcode / iOS SDK：`zig cc` 自带 clang 前端和 Mach-O 链接器，编完把平台字段改成 iOS 即可。

## 安装（越狱设备）

Rootless（Dopamine 等，`/var/jb`）：

```sh
scp prebuilt/DYins.dylib DYins.plist root@device:/var/jb/Library/MobileSubstrate/DynamicLibraries/
ssh root@device "killall -9 SpringBoard"
```

装完从抖音「我 → ≡ → 设置」进设置页。

## 注意

- 还原工程只实现了少数几条链路（进度条时间、顶栏透明度、红点屏蔽、长按面板过滤），Ins 主页、液态玻璃底栏、自动火花、本地礼物这些大模块只做到结构还原，业务逻辑没逐行写回。
- `data/hooks.csv` 里 100 条完整解出，其余安装点的类名在静态分析里无法唯一确定，对应行留空。
- 没有真机验证。
