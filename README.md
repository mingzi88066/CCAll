# CC All-in-One (Rootless)

一个 deb 内含 **5 个控制中心模块**（CCSupport 插件，rootless）：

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

```sh
dpkg -i com.example.ccall.roothide_1.1.4_iphoneos-arm64.deb
```

装完**重启设备**（SpringBoard 只在启动时扫描 bundle 目录，respring 有时不够）。

如果设置里能看到条目、但控制中心的格子里是空的，去「设置 → 控制中心」把旧条目
**移除后重新添加**——控制中心的布局缓存会记住旧模块的标识。

## 这一版做了什么

以原始代码为基线，只动图标，其余（类结构、Info.plist、安装路径、架构策略）
保持原样：

- `-iconGlyph` 返回 nil 时，控制中心会**直接丢弃整个模块**，在设置里看起来
  就是「根本没装」。所以每个模块的图标都以一张 **编译进二进制的 184 字节 PNG**
  兜底（`CCFallbackGlyph.h`）：不走 bundle 查找、不走 asset catalog、
  不需要主线程，任何时刻都能返回有效图。
- `NetworkModeCC` 的 `UIGraphicsBeginImageContextWithOptions(size, NO, 0.0)` 改成
  显式 `2.0`。`0.0` 表示「取主屏 scale」，非主线程取不到 → 上下文创建失败 →
  nil 图 → 模块被丢弃。这是「4G5G 加不上」的直接原因。
- `ScreenshotCleanCC` 的图标回退用了 `[NSBundle mainBundle]`，那指向 SpringBoard，
  永远取不到模块自己的资源；改为 `bundleForClass:`。
- `PersonalHotspotCC` 的图标改为首次调用时解析并缓存，不再每帧新建
  `UIImageSymbolConfiguration`（那是发热和掉帧的来源）。

## 编译

```sh
export THEOS=~/theos
make clean package
```

产物：`packages/com.example.ccall.roothide_1.1.4_iphoneos-arm64.deb`

`ARCHS = arm64`：Linux 工具链生成的 arm64e 目标会被 ld64 判为
"incompatible arm64e ABI compiler"，打成 fat binary 会让 dyld 在 A12+ 机型上
优先挑到那个坏切片。arm64 切片在 arm64e 的 SpringBoard 里可以正常加载。

## 图标

`tools/make_icons.py` 生成全部图标（180px `@3x` + 120px `@2x`，白色模板图）：

| 模块 | 图形 |
| --- | --- |
| 个人热点 | 设备 + 三道信号弧 |
| 截图清理 | 相框 + 对勾 |
| Quantumult X | 圆环 + 闪电 |
| Shadowrocket | 火箭 |
| 4G / 5G 切换 | 粗体 4G / 5G |

改样式直接改脚本重跑，然后 `make clean package`。

## 排错

装完没出现，逐条确认：

1. `dpkg -l | grep ccsupport` —— 没有 CCSupport 的话 5 个模块全都不存在。
2. `ls /var/jb/Library/ControlCenter/Bundles/` —— 应该有 5 个 `.bundle`。
3. 重启设备，不要只 respring。
4. 设置里能看见但控制中心没有 → 移除旧条目重新添加。
