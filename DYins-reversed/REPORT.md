# DYins 1.1.1 逆向报告

> 分析对象：`DYins.dylib` / `DYins-v1.1.1-rootless.deb`（两者 MD5 一致：`9d80a38b1f13e331d99667dbc3fe276e`）
> 用途：抖音 `com.ss.iphone.ugc.Aweme` 的界面增强插件（deb 描述写的是「抖音 Ins/X 视觉与增强插件」）
> 结论先说：**符号被剥掉了，但 ObjC 元数据完整**，所以类、方法、selector、设置键能全量还原；钩子引擎是作者手写的（不依赖 MobileSubstrate），逻辑很小但覆盖面很大。

---

## 1. 文件结构

| 项目 | 值 |
|---|---|
| 体积 | 10,608,016 字节 |
| 架构 | arm64 + arm64e 双切片（fat binary） |
| 类型 | Mach-O dylib，`NOUNDEFS | DYLDLINK | TWOLEVEL` |
| UUID | `d0913252b8413ae190f22c1e08d35eba` |
| 最低系统 | iOS 14.0（LC_BUILD_VERSION platform = iOS, minos 14.0） |
| 编译 SDK | iOS 26.5 |
| 加密 | 未加密（App Store 之外的插件，`LC_ENCRYPTION_INFO_64` 的 cryptid = 0） |
| 符号 | 已 strip：symtab 只剩 702 条导入符号，无本地符号 |
| 链接 | 25 个系统库：Foundation / UIKit / QuartzCore / CoreGraphics / ImageIO / UTType / Security / AVFoundation / AVKit / CoreMedia / CoreText / Photos / PhotosUI / AudioToolbox / MediaToolbox / MediaPlayer / CoreMotion / Accelerate / CoreVideo / CoreImage / libc++ / libz / libSystem / CoreFoundation / libobjc |
| 安装路径 | `/var/jb/Library/MobileSubstrate/DynamicLibraries/DYins.dylib`（rootless 布局） |
| 过滤器 | 只注入 `com.ss.iphone.ugc.Aweme` |

`__TEXT.__text` 有 2.87 MB（0x2befa8），`LC_FUNCTION_STARTS` 列出 **24,352 个函数**；`__objc_stubs` 里 **4,145 个 objc_msgSend selector stub**，说明调用密度很高。

段布局：

```
__TEXT        0x000000 - 0x424000   text 2.87MB + cstring 109KB + objc_methname 165KB + objc_classname 5KB
__DATA_CONST  0x424000 - 0x480000   __objc_classlist / __cfstring / 常量
__DATA        0x480000 - 0x4b8000   __objc_data / __objc_selrefs / __objc_classrefs / ivar
__LINKEDIT    0x4b8000 - 0x4dc000   chained fixups（33,090 rebase + 11,385 bind）
```

## 2. ObjC 元数据规模

| 项目 | 数量 |
|---|---|
| 自带类 | **203** |
| 自带方法 | **4,584** |
| CFString 常量 | 7,877 |
| C 字符串 | 5,541 |
| UTF-16 字符串（中文文案） | 2,828 |
| 引用的抖音类名 | 393 |
| 设置键（`DYIns*`） | **571** |

自带类的父类分布：`NSObject 96 / UIView 46 / UIViewController 29 / UIWindow 6 / UITableViewCell 5 / UIButton 5 / UIControl 4 / UIVisualEffectView 3 / UICollectionViewCell 3`。

方法最多的 10 个类（体量 ≈ 功能权重）：

| 类 | 父类 | 方法数 | 职责（据方法名与文案判断） |
|---|---|---|---|
| `DIInsHomeReelsPageCell` | UICollectionViewCell | 164 | Ins 风格主页 Reels 单页 |
| `DIXFeedBottomOverlay` | UIView | 147 | 播放页底部覆盖层（昵称/文案/互动区重排） |
| `DIInsIGCommentSheet` | UIView | 141 | Ins 风格评论半屏 |
| `DKPromptView` | UIView | 102 | 通用提示/输入弹窗 |
| `DIInsHomePostCell` | UITableViewCell | 101 | Ins 风格主页图文卡片 |
| `DIWorkDataPanelVC` | UIViewController | 100 | 作品数据面板（播放量/点赞/复制链接/存封面） |
| `DIInsHomePostItem` | NSObject | 99 | 主页图文数据模型 |
| `DIInsLiquidGlassTabBarView` | UIView | 96 | 液态玻璃悬浮底栏 |
| `DISettingsViewController` | UIViewController | 96 | 设置主页面 |
| `DIDuoSideDockView` | UIView | 80 | 双列侧边停靠栏 |

## 3. 钩子机制

### 3.1 引擎（手写，不用 MobileSubstrate）

二进制里没有 `MSHookMessageEx` / `fishhook`，只有 `class_copyMethodList`、`method_setImplementation`、`class_addMethod` 这几个 runtime 原语。引擎共有 **45 份拷贝**（编译器把内联的小函数拆成了多份），每份逻辑一致：

```c
IMP DKSwizzle(Class cls, SEL sel, IMP newImp) {
    Class cur = cls;
    while (cur) {
        unsigned int n = 0;
        Method *list = class_copyMethodList(cur, &n);
        Method hit = NULL;
        for (unsigned i = 0; i < n; i++)
            if (method_getName(list[i]) == sel) { hit = list[i]; break; }
        free(list);
        if (!hit) { cur = class_getSuperclass(cur); continue; }

        if (cur == cls) {
            return method_setImplementation(hit, newImp);   // 自己实现 -> 直接换
        } else {
            IMP orig = method_getImplementation(hit);        // 父类实现 -> 子类补一份
            class_addMethod(cls, sel, newImp, method_getTypeEncoding(hit));
            return orig;
        }
    }
    return NULL;
}
```

这个设计很关键：hook 一个「继承来的方法」（比如 `UIViewController -viewWillAppear:`）时，只在目标子类补一份实现，**不会污染整个 App 的所有控制器**。

### 3.2 安装模板

每个安装点都是同一套模板（以 `AWESpecialCardTemplateLynxViewController` 为例，二进制 0x28844 起）：

```
NSClassFromString(@"AWESpecialCardTemplateLynxViewController")   ; 拿类，拿不到整段跳过
if (!DKCheck(...)) return;                                       ; 读设置开关，关着就不装
DKSwizzle(cls, @selector(viewDidDisappear:),  new_imp)           ; 逐条安装
DKSwizzle(cls, @selector(willDisplay),        new_imp)
...
```

也就是说：**功能关掉的时候钩子根本不存在**，而不是「装了再判断」，这点跟很多插件不一样。

### 3.3 钩子规模

- 安装点（engine call site）：**209**
- 完整解出「类 + selector + 新实现地址」的：**100 条**，覆盖 **60 个抖音类**
- 其余安装点的新实现落在内联拷贝里，类名从全局槽位传递，静态无法唯一确定（清单见 `data/hooks.csv`，未解出的字段留空）

被 hook 最多的类：`AWEAwemeDetailTableViewController`(7)、`AWESpecialCardTemplateNativeViewController`(5)、`UIWindow`(4)、`AWEPlayVideoViewController`(4)、`AWELongPressPanelTableViewController`(4)。

新实现函数基本都是这个形状（以 `AWEIMBottomTipsContainerView -show` 为例）：

```
dk_show:
    blr  [原 IMP]            ; 先调原实现
    bl   DKCheck(flag)
    cbz  w0, call_original   ; 开关关 -> 再调一次原实现（等价于不干预）
    b    custom_impl         ; 开关开 -> 走自定义分支
```

## 4. 功能地图

按类名 / 设置键 / 中文文案整理，插件的主体是「把抖音改成 Instagram / X 那种视觉」，外加一批数据与互动工具：

**A. Ins 风格主页与播放页**
`DIInsHomeFeedContainerView`、`DIInsHomeReelsPageCell`、`DIInsHomePostCell`、`DIInsHomePostItem`、`DIInsHomeHeroOverlayView`、`DIXFeedBottomOverlay`、`DIInsAuthorBarView`、`DIInsLiveInfoHUD`、`DIInsIGCommentSheet`

**B. 液态玻璃（Liquid Glass）**
`DIInsLiquidGlassTabBarView`、`DKGlassFlexView`、`DKShareCircleGlassView`；键：`DYInsTopBarGlassHeight`、`DYInsCommentGlass`、`DYInsSharePanelGlass`、`DYInsInnerNotiGlass`、`DYInsGlassTabBarCapsuleHeight` …

**C. 界面清理**
隐藏底栏项目 / 顶栏频道 / 右上角搜索 / 左侧栏、屏蔽底栏与顶栏红点、隐藏顶部频道；键：`DYInsBottomBar`、`DYInsHideTopChannel.*`、`DYInsTabBarRemoveBadge`、`DYInsTopBarRemoveBadge`、`DYInsSideBarRemoveBadge`

**D. 播放页进度条**
`DKProgressTimeView`（已完整还原，见 `src/DKProgressTimeView.m`）：在进度条旁显示「已播 / 总时长」，两种排布（两端 / 右端）、可按已播时长单独显示、拖动时让位给抖音大号读数；键：`DYInsProgressTimeStyle`、`DYInsProgressPlayedOnly`、`DYInsProgressOffset`、`DYInsProgressAlwaysVisible`

**E. 作品数据面板**
`DIWorkDataPanelVC`：拉播放量/点赞、复制作品链接、保存封面与头像、可配置第三方数据接口（`handleOpenAPIConfig`、`queryRemotePlayCountIfConfiguredWithTopPrompt:`）

**F. 自动火花（streak）**
`DAIAutoSparkTargetsVC`：扫互关好友 / 群成员，按时间窗批量发消息保火花；键：`DYInsExtra_AutoSparkEnabled`、`DYInsExtra_AutoSparkMsgText`、`DYInsExtra_AutoSparkTimeWinOn`、`DYInsExtra_SparkTargets`

**G. 本地礼物特效（直播）**
`DAIConfig` 里的 `liveLocalGift*`、`liveLocalDiamond*`、`liveLocalWealthLevel*`：**只在本机渲染**礼物特效、连击条、虚拟余额与财富等级，不扣真钻、不发真实请求（文案里写得很明确）

**H. 配置系统**
571 个 `DYIns*` 键，全部走 `NSUserDefaults`；支持配置备份/恢复、作者同款配置一键导入（`DYInsAuthorPresetConfig`）、配置项有值域校验（错误文案：`渐变需包含 2–8 个颜色`、`请输入 3、6 或 8 位十六进制颜色`、`图片大小不符` 等）

**I. 周边**
`DISettingsViewController`（设置主页）、`DIUpdateLogViewController`（更新日志）、`DIBugFeedbackViewController`（带附件的反馈工单 + 历史）、`DIPetdexPickerViewController`（宠物图鉴选择器）、`DKPromptView`（通用弹窗）

## 5. 还原出来的代码

`src/` 是一份能编出真实 dylib 的工程（不依赖 Theos、不依赖 iOS SDK）：

| 文件 | 内容 | 还原程度 |
|---|---|---|
| `DKSwizzle.m` | 钩子引擎 | **逐条还原**，与二进制语义一致（含父类分支） |
| `DKConfig.m` | 设置存储 + 变更广播 | 结构还原（`NSUserDefaults` + `DYIns*` 键） |
| `DKProgressTimeView.m` | 进度条时间视图 | **类结构 / 方法签名 / 行为还原**，布局常量按文案与反汇编取值 |
| `DKHooks.m` | 安装层 + 4 个示例钩子 | 安装模板还原，钩子取自 `hooks.csv` 中已验证条目 |
| `DKMain.m` | 构造函数入口 | 还原（对应 `__mod_init_func`） |
| `DKCompat.h` | 无 SDK 声明层 | 自写 |

构建（无需 Xcode）：

```sh
./tools/build.sh          # zig cc -> arm64 Mach-O -> 平台字段改 iOS
```

产物：`prebuilt/DYins.dylib`，Mach-O arm64 dylib，含 `__mod_init_func` 构造函数，未定义符号全部走运行时绑定（`objc_msgSend`、`class_copyMethodList` 等 runtime 符号），无第三方依赖。

## 6. 验证到哪一步（照实说）

**做过的**
- 全量 ObjC 元数据解析：203 类 / 4,584 方法 / selector 走 selrefs 中转的编码方式已核实（方法类型串 `v16@0:8` 等全部合法）
- chained fixups 解码：44,475 个指针槽（33,090 rebase + 11,385 bind）全部解开
- 钩子引擎：45 份拷贝逐一反汇编比对，语义一致
- 钩子表：100 条「类 + selector + 新实现」逐条从反汇编提取（`data/hooks.csv`）
- 设置表：571 个键全量提取，190 条配上了标题/说明（`data/settings_catalog.csv`）
- 还原工程：编译、链接、Mach-O 结构核验（`__mod_init_func` 存在、平台字段 = iOS、依赖只有系统库）

**没做的**
- 没在真机跑过（手上没有越狱设备，也没有抖音账号），运行时行为未验证
- 571 个设置项里，只还原了进度条时间、顶栏透明度、红点屏蔽、长按面板过滤这几条链路；Ins 主页、液态玻璃底栏、自动火花、本地礼物这些大模块只做到「结构与接口还原」，业务逻辑没逐行写回
- 钩子表 209 个安装点里，100 条完整解出；其余的新实现参数经内联拷贝传递，静态分析无法唯一确定类名（`hooks.csv` 里对应行的 class 列留空）
- arm64e 切片没做（工程只出 arm64，A12 以后设备照样加载 arm64 切片）

## 7. 数据文件说明

| 文件 | 内容 |
|---|---|
| `data/hooks.csv` | 钩子表：序号, 类, selector, 新实现地址, 原始 IMP 槽位, 调用点 |
| `data/settings_catalog.csv` | 设置键 → 标题 / 说明（391 行，190 条有标题） |
| `data/classes.csv` | 203 个自带类：父类、方法数、实例大小、地址 |
| `data/methods.csv` | 4,584 条方法：类、方法名、类型编码、实现地址 |
| `data/strings_cstrings.txt` | 5,541 条 C 字符串 |
| `data/strings_ustrings.txt` | 2,828 条 UTF-16 字符串（中文文案，含全部设置项说明） |

## 8. 如果要继续往下挖

优先级建议：

1. **Ins 主页那套**：`DIInsHomeReelsPageCell`(164 方法) + `DIInsHomePostCell`(101)，是体量最大的模块，动它要先把数据模型 `DIInsHomePostItem`(99) 摸清
2. **液态玻璃**：`DIInsLiquidGlassTabBarView`(96) + `DKGlassFlexView`，涉及 `UIVisualEffectView` 的子类化与手势穿透
3. **自动火花**：`DAIAutoSparkTargetsVC`(72)，核心是 `fetchIMSpotlightRelationMaxTime:` / `fetchFriendListCursor:` 之类的关系链拉取
4. **本地礼物**：`DAIConfig` 里那串 `liveLocal*`，纯本地渲染链路

按 `data/hooks.csv` 里的地址，配合任意反汇编器（Hopper / IDA / objdump）可以直接接着读。
