# CC All-in-One (Rootless)

一个 deb 内含 **5 个控制中心模块共存**（CCSupport 插件，rootless）：

| Bundle | 显示名 | 功能 |
| --- | --- | --- |
| `QuantumultXCC.bundle` | Quantumult X | 一键启动 Quantumult X |
| `ShadowrocketCC.bundle` | Shadowrocket | 一键启动 Shadowrocket |
| `ScreenshotCleanCC.bundle` | 截图清理 | 把所有截图移入「最近删除」（可恢复） |
| `PersonalHotspotCC.bundle` | 个人热点 | 开关个人热点 |
| `NetworkModeCC.bundle` | 4G5G切换 | 切换蜂窝网络 4G/LTE ⇄ 5G NR |

## 安装

只依赖 **CCSupport**（`com.opa334.ccsupport`）。

**本包是 `.deb`，不是 IPA。** 控制中心模块是注入 SpringBoard 的 bundle，
必须由越狱环境的包管理器安装，无法打成 IPA 安装到未越狱设备。

> 装之前请先卸载之前装过的旧包，否则会文件打架导致某些模块消失：
> - `com.example.qxcc.roothide`（旧合并包）
> - `com.example.quantumultxcc.roothide` / `com.example.shadowrocketcc.roothide`
> - `com.example.screenshotcleancc.roothide`
> - `com.example.personalhotspotcc.roothide` / `com.local.networkmodecc.roothide`

装完 `sbreload`，去「设置 → 控制中心」添加这 5 个模块即可。

## 编译

```sh
export THEOS=~/theos
make clean package
```

产物：`packages/com.example.ccall.roothide_1.1.1_iphoneos-arm64.deb`

`ARCHS = arm64`（见 Makefile 注释）：arm64e 进程可以正常加载 arm64 切片，
而 Linux 工具链生成的 arm64e 目标会被 ld64 判定为 ABI 不兼容，打包成 fat
binary 反而可能让 dyld 在 A12+ 机型上挑到坏切片。

## v1.1.1 修复：图标空白 / 控件加不上

### 症状
装好后「设置 → 控制中心」里能看到 5 个模块的名字，但**左侧图标是空的**，
加到控制中心后**格子里什么也不显示**（只留一块空白），「4G5G切换」甚至加不进去。

### 原因
1. **`-iconGlyph` 返回了 nil。** 控制中心布局时拿不到图标，就把该模块当作无效项
   跳过 —— 所以「加了但看不见」。设置页那一行同理，只剩名字没有图标。
2. 旧代码在 `-init` 里就构造图标（SF Symbol / `UIGraphicsBeginImageContext`），
   而模块的 `-init` 可能在**非主线程**、UIKit 尚未就绪时执行：
   - `UIGraphicsBeginImageContextWithOptions(size, NO, 0.0)` 用 0.0 表示「取主屏
     scale」，非主线程下取不到主屏 → 上下文创建失败 → 返回 nil 图；
   - `systemImageNamed:` 在极早期也可能拿不到符号表。
3. `QuantumultXCC/Resources/Icon@3x.png` 本身是**白色图形 + 透明底**，
   在白底的设置页里等于隐形。

### 修法
- **图标全部改成 bundle 内 PNG**（`Icon@3x.png` + `Icon@2x.png`），
  由 `CCBundleImage()` 统一加 `AlwaysTemplate`，让系统自己按上下文上色
  （深色控制中心里是白色，设置页里是深灰），一种素材两处都可见。
- 图标改为 **`-iconGlyph` 首次调用时懒加载**，保证在主线程、UIKit 就绪之后；
  之后每帧只返回缓存。
- 取图链条三级兜底，**最后一档 `CCPlaceholderIcon()` 永不返回 nil**：
  `bundle PNG → SF Symbol → 占位圆点`。任何一环缺失都不会再让模块被丢弃。
- 新增 `tools/make_icons.py` 生成全部图标（180×180 白字模板图 + 120×120 版）：
  热点=设备+信号弧、截图清理=相框+对勾、Quantumult X=圆环+闪电、
  Shadowrocket=火箭、4G/5G=粗体字。
- `postinst` 安装后自动 respring，并清掉可能存在的 rootful 残留
  （`/Library/ControlCenter/Bundles/...`，同 bundle id 会与 rootless 版打架）；
  `control` 增加 `Replaces:` 覆盖 6 个旧包，避免旧 plist 残留出重复条目。
- 每个模块首次解析图标时打一行日志，方便自查：
  ```sh
  oslog | grep "class loaded"
  ```

## v1.1.0 性能优化说明

这一版针对「发热 / 卡顿 / CPU / 内存」做了重写，逐项对应：

### PersonalHotspotCC（改动最大）

| 问题 | 旧实现 | 现在 |
| --- | --- | --- |
| **每帧新建 SF Symbol** | `-iconGlyph` 里每次都构造 `UIImageSymbolConfiguration` + `systemImageNamed:`，控制中心可见时每秒 60~120 次 | `-init` 渲染一次并缓存，热路径只 `return _icon` |
| **configchange 风暴** | `com.apple.system.configchange` 对 Wi-Fi / 蓝牙 / 蜂窝都会触发，每次都无条件 `-refreshState`，SpringBoard 反复重排模块 → 发热 + 掉帧 | 350ms 合并抖动，且**只有状态真的变化才刷新**（状态没变就完全不碰 UI） |
| **主线程同步 XPC** | `-isSelected` 缓存过期时在主线程直接调 `MISManager getState:`，网络繁忙时会卡一帧 | 仅首次同步探测一次，之后过期只排队异步复查 |
| 重复点击 | 每次点击都 `dispatch_after` 一个 1s 任务，连点会堆叠多个 | 单个可取消 `dispatch_block_t`，新点击先取消旧的 |

### NetworkModeCC

- **内存泄漏**：旧版每次点击都 `CTServerConnectionCreate` 且从不 `CFRelease`，
  每切一次漏一个 XPC 连接；现在连接只建一次、`-dealloc` 释放。
- **冷启动变轻**：`dlopen` CoreTelephony 和两个图标的 CoreGraphics 光栅化
  从 `-init` 移到首次真正需要时，打开控制中心不再付这笔开销。
- **不阻塞点击**：`_CTServerConnectionSetRATSelection` 放到私有串行队列，
  点按立即上色；失败时自动回滚 UI 并写回偏好。

### ScreenshotCleanCC

- **内存尖峰**：旧版把整个截图库（可能上万张）一次性塞进 `deleteAssets:`，
  Photos 要在 SpringBoard 里为全部资产构 change set。现在每批 200 张、
  `fetchLimit` 拉取、递归删除，峰值内存与图库规模无关。
- **看门狗**：`dispatch_after` 换成可取消的 block，跑完立即释放，
  不再让模块被 120s 定时器钉住。
- 图标 fallback 由 `NSBundle mainBundle`（指向 SpringBoard，永远取不到）
  改为 `bundleForClass:`。

### 两个启动器（QuantumultX / Shadowrocket）

- 抽出共享 `CCSupport.m`，删掉两份重复的 FrontBoard 发射代码。
- 发射顺序：`FBSSystemService` → `FBSOpenApplicationService` →
  `LSApplicationWorkspace`（新增最后一级回退，前两条都失效时仍能启动）。
- 图标 `-init` 解析一次，`-iconGlyph` 零分配。

### 通用

- 所有 `selectedColor` 改成 `dispatch_once` 单例，不再每次绘制新建 `UIColor`。
- 无定时器轮询、无后台线程常驻；不显示控制中心时 5 个模块的 CPU 占用为 0。

## 结构

```
CCSupport.h / CCSupport.m   共享：FrontBoard 启动 + 图标解析
QuantumultXCC.m             com.crossutility.quantumult-x
ShadowrocketCC.m            com.liguangming.Shadowrocket
ScreenshotCleanCC.m         Photos 批量删除
PersonalHotspotCC.m         MISManager 热点开关
NetworkModeCC.m             CoreTelephony RATSelection
*/Resources/Info.plist      每个 bundle 私有，互不覆盖
```

Makefile 关键点：每个 bundle 用独立的 `<Name>_RESOURCE_DIRS = <Name>/Resources`，
各自的 `Info.plist` 才不会互相覆盖；`$(CC_COMMON_FILES)` 让每个 bundle
各链一份共享代码（RTLD_LOCAL 加载，符号不冲突）。

## 排错

```sh
oslog | grep -E "QuantumultXCC|ShadowrocketCC|ScreenshotCleanCC|PersonalHotspotCC|NetworkModeCC"
```
