# L-Pulse

<img src="Resources/AppIcon.png" width="120" align="right" alt="L-Pulse 图标">

L-Pulse 是一个 macOS 菜单栏工具箱：实时网速、CPU、内存、风扇和清洁工具集中在一个浮窗里。项目使用单仓库多模块结构，无第三方依赖。

## 功能

- 在菜单栏显示实时下载和上传速率。
- 点击菜单栏速率，展开或收起统一浮窗。
- 在浮窗顶部切换网络、CPU、内存、风扇页面（无风扇的机型不显示风扇页签）。
- 网络页面显示总速率和流量最高的 5 个进程。
- CPU 页面显示总占用和各核心占用。
- 内存页面显示总占用、已用内存、可用内存和内存构成。
- 风扇页面显示各风扇的实际转速和最大转速。
- 设置页的「清洁」页签提供键盘清洁（锁定键盘输入）和屏幕清洁（全屏黑面板），用于擦拭设备。
- 右键点击网络进程，经确认后结束该进程。
- 设置页提供开机自启开关、清洁入口、版本和许可证信息。
- macOS 26 及以上使用原生液态玻璃，旧系统使用普通材质。

## 截图

<p align="center">
  <img src="docs/screenshots/panel.png" width="360" alt="L-Pulse 浮窗">
</p>

## 环境要求

- macOS 13 及以上。
- Swift 5.9 及以上，或 Xcode 命令行工具。
- 无第三方依赖。

## 构建与运行

```bash
# Debug 构建
swift build

# 以裸二进制启动，仅供调试
swift run

# 构建 L-Pulse.app，并添加 ad-hoc 签名
./build-app.sh

# 生成 GPL 分发所需的源码包
./build-app.sh source
```

`make build` / `make bundle` / `make test` 分别对应构建、打包和测试；`make test` 会自动探测 Testing 宏插件，Command Line Tools 机器上不用手抄参数。

`swift run` 不会加载 `Resources/Info.plist`。验证菜单栏和浮窗行为时，使用 `L-Pulse.app`。

## 使用说明

启动后只显示菜单栏速率，不自动打开浮窗。左键点击菜单栏速率可切换浮窗。拖动浮窗空白处可移动位置，点击其他应用会收起浮窗。

点击浮窗右上角的 `×` 只会收起浮窗。菜单栏总速率由网卡字节计数器（sysctl）驱动，常驻运行；每进程 nettop 采样只在浮窗停在网络页时以 1 秒一轮运行；CPU、内存、风扇只在浮窗停在对应页签时才采样。浮窗收起后所有按需采样停止，且视图树会被释放，不会有不可见窗口在后台空转。右键点击菜单栏速率，再选择“退出 L-Pulse”，才会退出应用。

右键点击进程并选择“结束进程…”，确认后会发送 `SIGTERM`。系统进程或其他用户的进程可能因权限不足而无法结束。

键盘清洁优先用 `CGEventTap` 在事件分发层吞掉按键，需要「系统设置 → 隐私与安全性 → 辅助功能」授权；未授权时会自动降级为透明遮罩，`Cmd+Tab`、媒体键等系统级快捷键仍可能响应。屏幕清洁只把屏幕变黑，不锁键盘。两种清洁模式都从设置页的「清洁」页签进入，从清洁界面里的结束按钮或菜单栏右键菜单的「结束清洁」退出。

## 模块结构

```text
L-Pulse/
├── Package.swift
├── Sources/
│   ├── App/
│   │   ├── LPulseApp.swift           # 宿主入口、模块装配和菜单栏管理
│   │   ├── PanelView.swift           # 统一浮窗与模块切换
│   │   ├── SettingsView.swift        # 设置页
│   │   └── StatusRateView.swift      # 菜单栏上下行速率
│   ├── TrafficWindow/
│   │   ├── TrafficFeature.swift      # 流量模块入口
│   │   ├── TrafficMonitor.swift      # nettop 采样、速率计算和进程管理
│   │   └── ContentView.swift         # 流量页面
│   ├── CPU/
│   │   ├── CPUFeature.swift          # CPU 模块入口
│   │   ├── CPUMonitor.swift          # Mach 处理器计数器采样
│   │   └── CPUView.swift             # CPU 页面
│   ├── Memory/
│   │   ├── MemoryFeature.swift       # 内存模块入口
│   │   ├── MemoryMonitor.swift       # VM 统计采样
│   │   └── MemoryView.swift          # 内存页面
│   ├── Fan/
│   │   ├── FanFeature.swift          # 风扇模块入口
│   │   ├── SMC.swift                 # IOKit 读 SMC 键与数值解码
│   │   ├── FanMonitor.swift          # 转速采样
│   │   └── FanView.swift             # 风扇页面
│   ├── Cleaning/
│   │   ├── CleaningFeature.swift     # 清洁模块入口
│   │   ├── KeyboardLock.swift        # CGEventTap 键盘事件锁定
│   │   ├── Accessibility.swift       # 辅助功能授权检查
│   │   └── CleaningWindows.swift     # 键盘遮罩与全屏黑面板
│   ├── PanelUI/                      # 浮窗背景、配色等共享 UI
│   └── ProcessKit/                   # 进程结束等共享工具
├── Tests/LPulseTests/                # 纯函数单测（解析、差值、解码）
├── Resources/                        # 应用配置和图标
├── Scripts/                          # 图标生成脚本
├── Makefile                          # build / test / bundle / clean 快捷入口
└── build-app.sh                      # 应用与源码打包
```

`LPulse` 是 executable target，`TrafficWindow`、`CPU`、`Memory`、`Fan` 和 `Cleaning` 是 library target。宿主只依赖各模块公开的 Feature 类，内部采样和界面类型不会暴露给宿主。各模块在编译时链接，不支持动态加载或热更新。

## 流量采样

总速率（菜单栏与浮窗顶部）不依赖 nettop：模块每 0.5 秒用一次 `sysctl(NET_RT_IFLIST2)` 读取所有非回环网卡的累计字节数（`InterfaceTrafficSampler`），差值除以实际间隔得到速率。这是一次进程内的系统调用，接近零成本；也正因此进程重启、接口复位导致计数器回退时，本次差值按 0 处理，网络静默时速率归零。

浮窗网络页的"每进程 top 5"来自 nettop，只在浮窗可见且停在网络页时以 1 秒一轮运行：

```bash
/usr/bin/nettop -n -P -x -L 1 -J bytes_in,bytes_out
```

`-n` 不能省：它关闭地址到域名的反解析。`-J bytes_in,bytes_out` 的输出里没有地址列，而默认的反解析会让单次采样卡约 5 秒。解析按表头列名定位，nettop 调整 `-J` 的列序不会算出错速率。nettop 每次启动都要付一次进程开销（约 0.07s CPU），常驻流式模式更贵（实测 140%+），所以它必须按需启停，不要改成常驻。

采样在后台串行队列执行，界面在主线程更新。`nettop` 无需 root，但会暴露进程名和流量，不要把真实采样数据写入日志。

## 测试

```bash
make test
```

`Tests/LPulseTests` 只覆盖纯函数：nettop 输出解析、速率计算、CPU 计数器差值、内存快照计算、SMC 数值解码，不对真实采样写断言。只有 Command Line Tools 的机器上需要附加 Testing 宏插件参数，`make test` 会自动处理。

## 许可证

本项目使用 [GNU General Public License v3.0](LICENSE)，版权 © 2026 Thunder。

对外分发二进制时，需要同时提供对应源码。先运行 `./build-app.sh`，再运行 `./build-app.sh source`。后者会打包当前目录，并排除构建产物和应用包。
