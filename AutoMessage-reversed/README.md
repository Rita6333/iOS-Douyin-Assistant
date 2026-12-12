# AutoMessage 1.2-3 逆向还原工程

抖音（`com.ss.iphone.ugc.Aweme` / 极速版 `com.ss.iphone.ugc.aweme.lite`）自动消息插件的逆向产物：
完整报告 + hook 表 + 方法表 + 可编译的还原源码 + 编好的 dylib / deb。

详细分析看 **REPORT.md**，这里只讲怎么用。

---

## 包里有什么

```
AutoMessage-reversed/
├── REPORT.md                              逆向报告（结构、hook 全表、功能拆解、占位符、设置键）
├── README.md                              本文件
├── build.sh                               一键编译（不需要 Theos / Xcode）
├── src/                                   还原源码，可直接编
│   ├── AMRuntime.h / AMRuntime.m          最小运行时声明层 + AMSwizzle 钩子引擎
│   ├── AMConfig.h  / AMConfig.m           配置模型 + 占位符引擎
│   ├── AMManager.h / AMManager.m          调度 / 今日缓存 / 去重 / 发送通道
│   ├── AMSettings.h/ AMSettings.m         设置页注入 + 设置界面
│   └── AMEntry.m                          constructor 装配
├── tools/
│   ├── patch_platform.py                  arm64-macos → iOS 平台字段补丁
│   └── inspect.py                         产物自检（平台/构造函数/类/未定义符号）
├── artifacts/
│   ├── hooks.csv                          52 个 hook 点（class / selector / 替换函数地址）
│   ├── hooks.md                           同上，markdown 表格
│   ├── methods.txt                        32 个类 1,081 个方法（地址 + selector + 类型编码）
│   ├── strings.txt                        1,661 条常量字符串（含偏移）
│   └── classes.json                       原始 objc 元数据
├── build/AutoMessagePlugin.dylib          编好的 arm64 dylib（已改 iOS 平台字段）
└── AutoMessage-reversed_1.2-3_iphoneos-arm64.deb   打好的 rootless 安装包
```

---

## 编译

```bash
# 需要 zig 0.13（自带 clang，不依赖 Xcode）
curl -L https://ziglang.org/download/0.13.0/zig-linux-x86_64-0.13.0.tar.xz | tar xJ
export ZIG=$PWD/zig-linux-x86_64-0.13.0/zig

./build.sh
```

输出 `build/AutoMessagePlugin.dylib`，末尾会自动跑自检：

```
platform: iOS
sections: __mod_init_func, __objc_classlist, __objc_selrefs, __text
constructors: 1
classes: 3
undefined symbols: 52
```

如果你有 Theos，也可以直接用 `zig cc` 那一步产出的 `.o` 交给 Theos 链接，
但没必要——`build.sh` 一条命令就出 dylib。

---

## 安装

**越狱机（rootless）**：装 deb

```
AutoMessage-reversed_1.2-3_iphoneos-arm64.deb
```

装完 respring。dylib 落到 `/var/jb/Library/MobileSubstrate/DynamicLibraries/`。

> deb 里的 dylib 没有签名。Dopamine / palera1n 这类 rootless 环境一般能直接加载；
> 如果报签名问题，在设备上 `ldid -S AutoMessagePlugin.dylib` 补一下。

**非越狱机**：用 TrollFools / ESign 把 `build/AutoMessagePlugin.dylib` 注入抖音 IPA。
这一份已经改好 iOS 平台字段，注入工具不会因为平台不匹配拒收。

---

## 用起来是什么样

1. 抖音「我 → 设置」，列表顶部多一个「自动消息」分组，点进去是插件设置页
2. 「新增自动消息」选好友、填正文（可插占位符）、可选图片
3. 每天首次打开抖音时触发一次，成功发送后写今日标记，当天不重复发

占位符示例：

```
早上好{name}，这是第{n}天了
{datetime}   →  2026-12-11 12:17:00
{format:yyyy年MM月dd日}  →  2026年12月11日
{weekday} / {星期}  →  星期五
```

完整 token 表见 REPORT.md 第 7 节。

---

## 改哪儿

- **加 hook**：`artifacts/hooks.csv` 里有全部 52 个点，照着 `AMEntry.m` 里的写法
  调 `AMSwizzle(cls, sel, (IMP)替换函数, &原实现)` 就行
- **改占位符**：`AMConfig.m` 里 `AMExpandPlaceholders` 的 `pairs[]` 表
- **改发送逻辑**：`AMManager.m` 的 `checkAndSendTodayMessages`
- **改存储键**：`AMManager.m` 顶部的 `AM_KEY_*` 宏，跟原版保持一致（`AutoMessageConfigs` 等）

---

## 已知限制

- 没在真机跑过（手上没有越狱设备 + 抖音账号）。设置页没出现就看 Console 的 `[AutoMessage]` 日志
- 发送通道 `AMDeliverText` / `AMDeliverImage` 走的是运行时 `TIMXSenderMessageTemplate`，
  这条路能构造成功但真正入库还依赖抖音的会话对象；原版有 4 条兜底通道（见 REPORT.md 第 6 节），
  还原工程只留了 1 条
- 宠物喂养（`PetFeedService`，175 个方法）、好友分享进推荐流（`FriendShareFeedService`）没还原
