<p align="center">
  <img src="Assets/AirControl.png" width="120" alt="风控 · AirControl">
</p>

# 风控 · AirControl

[中文](#中文) · [English](#english)

## 中文

**AI 生成说明**　项目作者提出功能需求并决定交互方式。OpenAI Codex 根据这些需求生成和迭代了代码、界面与文档，应用图标由 OpenAI 图像生成工具制作。

风控是为 **2017 款 15 英寸 MacBook Pro（A1707，MacBookPro14,3）** 开发的 macOS 菜单栏工具。它读取 AppleSMC 的温度和转速，按自定义曲线分别计算两个风扇的目标转速。界面使用 SwiftUI 和 AppKit，风扇写入由一个独立的 C 服务完成。

在 macOS 13.7.8 的 Intel MacBookPro14,3 上开发和验证。最低系统版本为 macOS 13。A1707 也包含其他年份的机型，其他机型和 Apple 芯片 Mac 未验证。可用 `sysctl -n hw.model` 查看机型标识符。

### 构建与安装

需要 Xcode Command Line Tools。安装工具后，在项目根目录运行：

```sh
./build.sh
```

脚本生成 `风控.app`，包含多尺寸图标和本地临时签名。将应用移到「应用程序」后打开。应用使用中文界面，启动时只监测。登录启动可在「风扇控制」页开启。移动或更新应用时，请先退出运行中的版本。

### 第一次使用

1. 退出其他正在控制风扇的软件。点击菜单栏风扇图标，在「风扇控制」选择「静音」或「降温」。
2. 检查两侧的转速来源和实时读数。新安装默认选择「降温」，窗口平滑为 5 秒。
3. 打开「双风扇控制」。首次需要管理员授权安装后台服务。服务安装成功后，日常开关和预设切换无需重新授权。
4. 关闭总开关或退出应用会让两侧恢复系统自动控制。睡眠时会暂时释放控制，唤醒后仅在睡前已开启、读数有效且风扇处于自动模式时恢复控制。登录启动只打开应用，需手动开启双风扇控制。

### 如何配置

| 页面 | 用途 |
| --- | --- |
| 物理传感器 | 按部件分组，支持搜索名称、分组和 SMC 键。CPU 使用 `TC0F`，独显使用 `TG0D`。 |
| 自定义传感器 | 取多个温度输入的最大值，例如四个 CPU 核心中的最高温度。 |
| 自定义曲线 | 将温度映射为转速百分比。节点间线性插值，范围外沿用最近端点。 |
| 混合控制 | 取多条曲线或已有混合控制的最大输出百分比。 |
| 风扇控制 | 为左右风扇各自选择曲线或混合控制，设置平滑窗口并保存为预设。 |

传感器由本机 AppleSMC 动态枚举。本机的 45 个 `sp78` 键中，40 个提供温度读数，5 个列在「诊断项」，仅供查看。测点位置参考 [iStat 的 MacBookPro14,3 记录](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/iStat.txt) 和 [SMC 键说明](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt)。

默认有 CPU 和 GPU 各两条曲线。「静音」取两条静音曲线的较高值，「降温」同理。要保存新的组合，选择左右来源和窗口时间后点「新增」。预设引用曲线和混合控制，编辑这些来源会影响所有引用它们的预设。

**0% 对应该风扇的最低转速，100% 对应最高转速。** 两侧使用各自的硬件范围。窗口平滑对最终输出做滑动平均，可关闭或选择 3、5、10、15、30 秒。CPU 或独显达到 90 °C 时，已接管的风扇立即全速。

### 服务和卸载

应用用当前用户的 LaunchAgent 实现登录启动。风扇写入服务由 launchd 按需启动，核对连接用户和转速范围。连接断开或连续 5 秒没有收到指令时，服务尝试将接管的风扇恢复为自动控制。

卸载前，关闭「双风扇控制」和「登录时启动」，点击「移除控制服务」并完成管理员授权，再退出应用并移到废纸篓。应用的设置由 macOS 的 UserDefaults 保存。

## English

**AI disclosure** — The project author defined the requirements and chose how the app should work. OpenAI Codex generated and iterated on the code, interface and documentation. OpenAI's image generation tool created the app icon.

AirControl is a macOS menu bar utility for the **15-inch MacBook Pro (2017, A1707, MacBookPro14,3)**. It reads temperatures and fan speeds through AppleSMC and computes separate targets for the two fans. The native interface uses SwiftUI and AppKit. A small C service handles fan writes.

Developed and tested on an Intel MacBookPro14,3 running macOS 13.7.8. Requires macOS 13 or later. A1707 also covers other model years. Other models and Apple silicon Macs are untested. Run `sysctl -n hw.model` to check your model identifier.

### Build and install

Install the Xcode Command Line Tools, then run this command from the project root:

```sh
./build.sh
```

The script builds an ad hoc signed `风控.app` with a multi-resolution icon. Move it to Applications and open it. The interface is in Chinese. The app starts in monitoring mode. Enable **登录时启动** (Launch at Login) under **风扇控制** (Fan Control) if desired. Quit the running copy before moving or updating it.

### First use

1. Quit other fan controllers. Click the menu bar fan icon and choose **静音** (Quiet) or **降温** (Cooling) in **风扇控制**.
2. Check both fans' sources and live readings. A fresh installation selects Cooling with a five-second smoothing window.
3. Turn on **双风扇控制** (Dual Fan Control). The first activation requires administrator approval to install the helper. Subsequent toggles and preset changes use the installed service.
4. Turn the switch off or quit the app to return both fans to automatic control. The app releases control during sleep. On wake, it resumes only if control was active before sleep, readings are valid and both fans are in automatic mode. Launch at Login starts monitoring only. Turn on Dual Fan Control when you want to take over.

### Configuration

| Tab | Function |
| --- | --- |
| 物理传感器 · Physical sensors | Browse by component or search by name, group or SMC key. The CPU source is `TC0F` and the discrete GPU source is `TG0D`. |
| 自定义传感器 · Custom sensors | Take the maximum of several temperatures, such as the hottest of the four CPU cores. |
| 自定义曲线 · Curves | Map temperature to a speed percentage. Values interpolate linearly between nodes and hold the nearest endpoint outside the range. |
| 混合控制 · Mixes | Take the highest percentage from several curves or existing mixes. |
| 风扇控制 · Fan control | Assign a curve or mix to each fan, set the smoothing window and save a preset. |

The app discovers sensors through AppleSMC. On the tested Mac, 40 of the 45 `sp78` keys supply temperature readings. The other five appear under **诊断项** (Diagnostics) for reference only. Sensor locations follow the [iStat MacBookPro14,3 listing](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/iStat.txt) and [SMC key descriptions](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt).

The four built-in curves cover Quiet and Cooling for both CPU and GPU. Each mix takes the higher of the two matching curve outputs. To save a new combination, set the two sources and smoothing window, then click **新增** (New). Presets reference curves and mixes. Editing a source affects every preset that uses it.

**0% means the fan's minimum speed and 100% its maximum.** Each side uses its own hardware range. Smoothing averages the final output over a rolling window of 3, 5, 10, 15 or 30 seconds. You can also turn it off. At 90 °C on the CPU or discrete GPU, controlled fans immediately run at full speed.

### Service and removal

A per-user LaunchAgent handles login startup. The on-demand launchd helper checks the connecting user and the fan speed limits. On disconnect or after five seconds without a command, it attempts to return controlled fans to automatic mode.

To uninstall, turn off **双风扇控制** and **登录时启动**, select **移除控制服务** (Remove Control Service) and approve the removal. Quit the app and move it to the Trash. macOS UserDefaults stores the app settings.
