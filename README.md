# MotionReplay — 运动数据复现与分析

SwiftUI iOS 工具：录制真实运动的 GPS 轨迹、Device Motion、原始加速度计/陀螺仪和计步数据；在 App 内按统一单调时间轴同步回放，提供地图、传感器曲线、配速/距离/步频/姿态分析；并导出用于 Mac 端 Xcode 27 `devicectl` 整机定位回放的素材包。

## 分层实现

| 层 | 实现 | 说明 |
| --- | --- | --- |
| A 数据录制 | ✅ | Core Location + Core Motion（`CMMotionManager` / `CMPedometer`）；JSONL 本地落盘；支持导出时按时间段裁剪 |
| B 自有 App 回放 | ✅ | MapKit 轨迹 + Swift Charts 曲线 + 回放控制 + 分析/导出 |
| C 整机定位模拟 | ✅ 导出与 Mac 脚本 | 导出 `xcode-location.gpx`（仅 `wpt`）与 `devicectl_route.json`；Mac 上用 Xcode 27 `devicectl` 或 Xcode GPX 模拟。**需要 Mac + Xcode 27** |
| C2 iPhone 本机模拟 | ✅ 导出 + 文档 | 导出 `reloc-route.gpx`，可导入第三方开源 App **Reloc**（虚拟外设/iAP2，无需 Mac，需自行签名安装 Reloc；按 Reloc 配速回放，不保留原始时间戳） |
| C3 Windows 本机模拟 | ✅ 已实测（iOS 26.6.2） | 用 `pymobiledevice3` 走 USB 用户态隧道 + DVT LocationSimulation；直接回放 `route.gpx`；无需 Mac。iOS 27 需重测 |
| Apple 健康写入 | ⚠️ 代码已加入，待重新构建验证 | 在导出页把会话写成一次训练：Workout + 路线 + 步数/距离/活动能量估算/爬楼；需要 HealthKit entitlement（免费个人签名可能不支持，详见 docs/USAGE.md） |
| D 第三方 App 运动数据注入 | ❌ 不实现 | 非越狱无公开 API；文档保留替代方案说明 |

## 目录

```
MotionReplay/
├── MotionReplay.xcodeproj/        Xcode 工程（使用 Xcode 16+ 的同步文件夹组，建议 Xcode 27）
├── Config/Info.plist              权限与后台定位配置
├── MotionReplay/
│   ├── MotionReplayApp.swift
│   ├── Models/Models.swift
│   ├── Services/                  采集、存储、导出、分析、回放
│   ├── Views/                     SwiftUI 页面
│   ├── Assets.xcassets/
│   └── PrivacyInfo.xcprivacy
├── tools/replay_devicectl.swift   Mac 端 devicectl 回放脚本
└── docs/
    ├── DATA_FORMAT.md             数据格式说明
    ├── USAGE.md                   使用说明与验证清单
    └── INSTALL_NO_MAC.md          无 Mac 时构建、签字安装与 Reloc 协同步骤
```

## 快速开始

1. 在 Mac 上安装 Xcode 27（或可打开同步文件夹工程的 Xcode 版本），打开 `MotionReplay.xcodeproj`。
2. 在 target 的 Signing & Capabilities 里选择你的 Team，并把 `PRODUCT_BUNDLE_IDENTIFIER`（当前是 `com.example.MotionReplay`）改成你自己的唯一标识。
3. 选择真机 iPhone（建议 iOS 17+；目标版本 iOS 27.2.1）运行。首次使用允许定位与运动权限。
4. 录制 → 停止保存 → 会话 → 回放 / 图表 / 分析 / 导出。
5. C 层：把导出包里的 `devicectl_route.json` 和 `tools/replay_devicectl.swift` 放到 Mac，按 [docs/USAGE.md](docs/USAGE.md) 执行；结束时务必 `devicectl ... clear`。
6. 没有 Mac 时：按 [docs/INSTALL_NO_MAC.md](docs/INSTALL_NO_MAC.md) 用 GitHub Actions（或云端 Mac）构建未签名 IPA，再自签安装；C 层可把 `reloc-route.gpx` 导入开源 App Reloc 在本机模拟（详见文档与限制）。
7. **Windows 直接做 C 层**（已实测 iOS 26.6.2）：`.\tools\win_simulate_location.ps1 set -Lat 31.2304 -Lon 121.4737` 或 `play -Gpx out\route.gpx`，结束用 `clear`。需要保持 USB 连接和命令窗口开启；详见 [docs/USAGE.md](docs/USAGE.md) 的「方式 E」。

## 重要说明与已知边界

- **当前工程是在 Windows 上生成的，未经过 Xcode 编译与真机验证**；首次在 Mac 上打开可能需要处理签名、Swift 版本或个别 API 细节。请以 Mac 构建报错为准修正。
- C 层依赖 Apple 的开发者调试通道（Xcode 27 / Device Hub / `devicectl`），**不是 App 内 API**；`devicectl device simulate location` 的具体参数与 `route` 子命令以本机 Xcode 27 的 `xcrun devicectl help device simulate location` 为准（需验证）。
- C 层只模拟 Core Location，不会改变 Core Motion；非越狱下无法向第三方 App 注入伪造传感器数据。
- Xcode 的 GPX 位置模拟只支持 `<wpt>` 标签，不支持 `<rte>` / `<trk>`；因此单独导出 `xcode-location.gpx`。Apple 帮助未说明 `<time>` 的插值细节，需按 Xcode 27 实测。
- 模拟定位不会自动恢复：脚本正常结束会执行 `clear`，中断时请手动执行 `xcrun devicectl device simulate location clear --device <UDID>`。
- 关于 Reloc 的调研结论：它在本机通过 `CoreAccessories` 虚拟外设 + iAP2 + MFi-v3 鉴权 + NMEA 实现系统级定位，源码构建需要 MFi-v3 凭据（`certificate.p7b` / `identity.pk8`），README 称 Release 提供可直接签名的未签名 IPA；项目为 AGPL-3.0-only。**本工程没有复制 Reloc 代码，也没有附带 MFi 凭据**，只导出可被 Reloc 导入的 `reloc-route.gpx`。
- 数据默认只保存在本机 Application Support；无网络上传。

更完整的数据字段见 [docs/DATA_FORMAT.md](docs/DATA_FORMAT.md)，构建、权限、C 层步骤和验证清单见 [docs/USAGE.md](docs/USAGE.md)。
