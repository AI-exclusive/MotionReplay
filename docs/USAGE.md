# 使用说明

## 1. 构建与运行

### 环境

- Mac + Xcode 27（工程使用 Xcode 16+ 的同步文件夹组 `PBXFileSystemSynchronizedRootGroup`，建议与 iOS 27 SDK 配套的 Xcode）。
- 真机 iPhone（建议 iOS 17+；目标版本 iOS 27.2.1 或设备实际最新版）。
- 当前工程是在 Windows 上**只做静态生成**的，没有经过 Xcode 编译或真机运行；首次打开若遇编译/签名问题，以 Xcode 报错为准修正。

### 步骤

1. 打开 `MotionReplay.xcodeproj`。
2. 选择 `MotionReplay` target → Signing & Capabilities：
   - 选择你的 Development Team；
   - 把 Bundle Identifier 从 `com.example.MotionReplay` 改为你自己的唯一 ID。
3. 连接 iPhone，选择真机运行（不要用模拟器做传感器验证；模拟器没有完整 IMU/计步数据，需真机验证）。
4. 首次运行：
   - 允许定位（When In Use 即可，录制时请保持 App 在前台开始）；
   - 首次采集计步/运动数据时允许「运动与健身」；
   - 若后台录制，系统状态栏会出现定位指示。
5. 确认 Info.plist 已包含：`NSLocationWhenInUseUsageDescription`、`NSMotionUsageDescription`、`UIBackgroundModes: location`（工程已配置）；`PrivacyInfo.xcprivacy` 已声明 System Boot Time 使用原因 `35F9.1`。

> 最低系统版本：工程设置为 iOS 17.0；若要更低版本，需要替换 iOS 17 的 MapKit/SwiftUI API（`Map(position:)`、`MapPolyline`、`ContentUnavailableView`、`@Observable` 未用但部分 API 仍为 iOS 17+）。

## 2. 录制

1. 「录制」页 → 检查定位权限与系统定位服务；未授权时点「请求定位权限」。
2. 可选填会话名称 →「开始录制」。
3. 开始后：
   - 定位：`CLLocationManager`，精度 `bestForNavigation`，无距离过滤，`activityType = .fitness`，关闭自动暂停，开启后台定位与蓝色指示；
   - Device Motion / 原始加速度计 / 原始陀螺仪：50 Hz 目标间隔；
   - 计步：`CMPedometer`。
4. 录制中可锁屏或切到后台，但**不要上滑结束 App**；如果要验证后台持续率，请在停止 Xcode 调试器后从主屏幕图标启动（Xcode 调试器附身会阻止系统挂起 App，从而掩盖后台问题）。
5. 「停止并保存」：
   - 停止定位、运动与计步采集；
   - 排空写盘队列；
   - 写回 `metadata.json` 的结束时间和样本计数；
   - 在「会话」页出现该会话。

### 权限与后台

- 使用 When In Use + 后台定位模式：在 App 未被系统终止的前提下，后台期间仍可接收定位更新并维持定位会话；iOS 上后台定位可用时会显示状态栏定位指示。
- Core Motion 的后台回调在定位会话活跃时可以继续收到（Apple 开发者论坛有实测讨论；这是社区实测而非官方契约，**需在 iOS 27 真机复测**）。
- 若 App 被系统回收/用户上滑结束，后台定位不会把已结束的 App 重新拉起（When In Use 不自动拉起）；录制会停止，已写入的 JSONL 仍可读取，停止时间可能缺失。
- 上架时后台定位必须对应真实用户功能（本 App 的记录运动路线）；仅为让传感器后台运行而开定位可能触发 App Review 2.5.4。

### 建议的真机验证

- 户外步行/跑步 1–2 分钟，检查定位点数量、Device Motion 数量、原始 IMU 数量是否随时间增长。
- 锁屏 30 秒后回来，检查样本时间轴是否连续、是否有大间隔。
- 观察 `isSimulatedBySoftware` 字段应为 false（正常真实定位）；如果为 true，说明系统正在用软件模拟定位。
- 用导出的 CSV 在桌面抽查 `t` 单调递增、`timestamp` 与 `t` 的差值接近会话起点。

## 3. 会话、回放、图表、分析

- 「会话」页列出本机会话；左滑删除会二次确认并永久删除该会话目录。
- 会话详情四个页签：
  - **回放**：地图显示整条轨迹与当前定位点；时间滑块、播放/暂停（30 Hz 定时推进）、0.5×/1×/2×/4× 倍速、回到起点；下方显示当前时刻的定位与 Device Motion 读数。
  - **图表**：用户加速度、旋转速率、姿态、原始加速度计、原始陀螺仪、定位速度曲线（每条序列最多约 400 个采样点，大样本自动降采样）。
  - **分析**：总时长、距离、平均/最大速度、平均配速、步数、平均/最大步频、海拔累计升降、姿态范围、样本覆盖与模拟定位标记计数。
  - **导出**：导出全部或按时间段裁剪后的文件（见下）。
- 回放只发生在本 App 内，不会改变系统定位。

## 4. 导出与时间段选择

「导出」页：

1. 可选打开「只导出所选时间段」并拖动开始/结束滑块；片段导出会把时间轴重基到 0 秒并重算计步基线。
2. 点「生成导出文件」。
3. 逐个点文件右侧「分享」，通过系统分享面板存到「文件」或发送到 Mac。生成的文件：
   - `session.json`（规范 JSON）
   - `locations.csv`、`device_motion.csv`、`accelerometer.csv`、`gyroscope.csv`、`pedometer.csv`
   - `route.gpx`（标准轨迹）
   - `xcode-location.gpx`（Xcode 仅 `wpt`）
   - `devicectl_route.json`（Mac 脚本用）
   - `README.txt`

字段说明见 [DATA_FORMAT.md](DATA_FORMAT.md)。

## 5. C 层：Mac 端整机定位模拟

### 前提

- 另一台安装 **Xcode 27** 的 Mac（官方 `devicectl` 的 location 子命令需要 Xcode 27；更早版本请用 `xcrun devicectl help device simulate location` 检查是否可用）。
- iPhone：与 Mac 配对并信任（USB 或同一 Wi-Fi）、解锁、设置 → 隐私与安全性 → **开发者模式** 开启并重启。
- 不需要企业证书，不需要越狱。
- 当前设备没有 Mac 时，A/B 层完整可用，导出包保留；C 层需等有 Mac 环境再执行。

### 方式 A：`devicectl` + 工程脚本（按原始时间轴逐点回放）

1. 把 `devicectl_route.json` 和工程 `tools/replay_devicectl.swift` 拷到 Mac。
2. 查看设备与命令帮助：

```bash
xcrun devicectl list devices
xcrun devicectl help device simulate location
```

3. 先 dry-run 检查将执行的命令：

```bash
swift tools/replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json --dry-run
```

4. 正式执行（可按需指定倍速或时间段）：

```bash
swift tools/replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json
swift tools/replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json --rate 2 --start 10 --end 60
```

5. 在 iPhone 上打开 Apple 地图 / 高德 / 百度地图观察定位点；同时可在 Xcode 的 Device Hub 或控制台确认设备状态。
6. 脚本正常结束会自动执行 `clear`；若中途 Ctrl‑C 或异常退出，请手动恢复：

```bash
xcrun devicectl device simulate location clear --device <UDID或设备名>
```

7. 若仍显示模拟位置，重启 iPhone 可恢复真实定位。

**注意**：

- 该脚本逐点调用 `devicectl device simulate location coordinate`，受每次进程启动耗时影响，1 秒一个点可能漂移；实际频率以真机测试为准（开源工具实测 `devicectl` 每轮最多推进约 1 个 waypoint）。更精确的路线回放可研究 `devicectl device simulate location route --route-file`，但其文件格式与时间戳语义需按本机 `help` 验证。
- 模拟位置会持续到 `clear` 或设备重启，期间所有读取 Core Location 的 App（包括天气、地图）都会看到模拟坐标。
- 模拟期间不要用本 App 同时录制，否则会把模拟坐标当成真实轨迹。

### 方式 B：Xcode GPX（Run scheme / 测试）

1. 把 `xcode-location.gpx` 加入 Xcode 工程（只含 `<wpt>`；Xcode 不支持 `<trk>`/`<rte>`）。
2. Edit Scheme → Run → Options → Core Location：勾选 Allow Location Simulation，Default Location 选择该 GPX（或调试区 Simulate Location 按钮选择 GPX）。
3. 运行 App；Apple 帮助描述的是为被调试 App 模拟 Core Location。若要让整机其他 App 跟随，建议用方式 A 的 `devicectl`；Xcode Run scheme 在切换 App 后的整机持续性需真机验证。
4. 也可以把 GPX/目标位置配置到 Test Plan 的 Simulated Location，或在 UI 测试里使用 `XCUIDevice.shared.location`；具体行为以 Xcode 27 文档/实测为准。

### 方式 C：Device Hub

Xcode 27 的 Device Hub 提供设备设置检查器，可对真机/模拟器模拟位置（可结合 WWDC26 Session 260）。若 GUI 参数与 `devicectl` 版本不一致，以 `devicectl help` 为准。

### 没有 Mac 时

- 官方 `devicectl` / Device Hub 路径不可用，本项目不提供伪造的 Windows 官方方案。
- **Windows 本机方案（方式 E，已实测可用）**：`pymobiledevice3` 在 Windows 上直接通过 USB 建立 iOS 17+ 用户态隧道，调用与 Xcode 相同的 DVT LocationSimulation 通道；不需要 Mac。详见下方「方式 E」。
- **iPhone 本机方案（方式 D，推荐的无 Mac 路线）**：用开源 App **Reloc** 导入本工程导出的 `reloc-route.gpx`。详见下方「方式 D」以及 [INSTALL_NO_MAC.md](INSTALL_NO_MAC.md)。

### 方式 E：Windows 本机用 pymobiledevice3（iOS 26.6.2 实测通过）

**实测环境**（2026-12-15）：Windows 11 x64 + Python 3.12 + `pymobiledevice3 11.77.0`；iPhone（ProductType `iPhone17,3`，iOS **26.6.2**，USB 连接、已信任、开发者模式开启）+ `Apple Mobile Device Service` 运行中。**iOS 27 更新后需要重新验证。**

**做法**：`pymobiledevice3` 发现设备后自动建立无根用户态 RemoteXPC 隧道，通过 DVT `LocationSimulation` 设置坐标；实测固定点和 GPX 轨迹回放都能让 iPhone 系统定位切到目标城市，并保持会话。它只改定位，不改 Core Motion。

**前置条件**：

- 电脑安装了 Apple Mobile Device Support（本机已有 `C:\Program Files\Common Files\Apple\Mobile Device Support\`，服务 `Apple Mobile Device Service` 运行中）。
- iPhone 用 USB 连接、解锁并信任电脑、开发者模式开启、已安装 AltStore/运动回放（用于确认状态）。
- 需要 Python 环境里的 `pymobiledevice3` 包。

**本机当前安装位置**（本次任务装的，位于工作区临时目录）：

- 包：`E:\DSH-exclusive\.tmp\pymobiledevice3`（通过 `PYTHONPATH` 使用，未装进系统 Python）
- 工作目录（避免写入用户目录）：`E:\DSH-exclusive\.tmp\home`（设置 `USERPROFILE` 指向它）
- Python：`C:\Users\38127\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`
- 工程自带便捷脚本：[tools/win_simulate_location.ps1](../tools/win_simulate_location.ps1)（自动处理以上环境变量）

**常用命令**（PowerShell 交互窗口；`set`/`play` 会保持会话，**不要按回车、不要关闭窗口**，按回车或关闭窗口会结束模拟；结束务必 `clear` 恢复真实定位）：

```powershell
# 查看已连接设备
.\tools\win_simulate_location.ps1 devices

# 固定到一个坐标（上海人民广场附近；保持窗口开启）
.\tools\win_simulate_location.ps1 set -Lat 31.2304 -Lon 121.4737

# 回放 GPX：读取 <trkpt> 的 lat/lon/time，按原始时间戳间隔逐点发送；结束后等待
.\tools\win_simulate_location.ps1 play -Gpx "E:\DSH-exclusive\07-工具与脚本\MotionReplay\out\route.gpx"

# 清除模拟定位，恢复真实位置
.\tools\win_simulate_location.ps1 clear
```

等效的手动命令（不经过脚本）：

```powershell
$env:USERPROFILE = 'E:\DSH-exclusive\.tmp\home'
$env:PYTHONPATH = 'E:\DSH-exclusive\.tmp\pymobiledevice3'
& 'C:\Users\38127\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe' `
  -m pymobiledevice3 developer dvt simulate-location set -- 31.2304 121.4737
```

**与本工程导出文件配合**：

- 使用导出包里的 **`route.gpx`**：它含 `<trk><trkseg><trkpt lat lon><time>...`，`play` 读取 `trkpt` 与 `<time>`，会按原录制节奏回放。
- **不要**用 `xcode-location.gpx` 给 `pymobiledevice3 play`：那个文件只有 `<wpt>`（Xcode 模拟专用），`play` 只读取 `trkpt`。
- 固定点定位需要保持命令窗口开启（会话断开即失效）；轨迹 `play` 回放完成后若回车退出，模拟位置也会失效，再执行 `clear` 即可。

**已验证的测试结果**（2026-12-15）：

- iPhone 上 Apple 地图/系统定位从湖南株洲真实位置切到上海人民广场附近（31.2304, 121.4737），跨约 900 km，成功显示并保持；
- `play` 用 1 秒间隔的测试 GPX 逐点移动成功（日志显示 `set location to ...` 逐秒推进）；
- `clear` 返回 0，模拟定位已清除。

**限制**：

- 这是非官方工具依赖 Apple 开发者服务协议，iOS 升级（尤其 iOS 27）后可能失效，需要重新测试；失效时回退到真 Mac + Xcode 27 的 `devicectl`。
- 只改系统定位，不改 Core Motion；不能向第三方 App 注入运动传感器数据。
- `pymobiledevice3` 需要保持 USB 连接；断开/锁屏后可能会话失效（需解锁重连）。
- 远距离模拟是否被系统拉回与网络环境有关；本次跨省测试成功，但 iOS 27 需复测。

## 写入 Apple 健康（HealthKit）

在「会话详情 → 导出」页可以把一次已录制的会话写入 Apple 健康，生成：

- **训练记录 `HKWorkout`**：跑步/步行/骑行三种类型可选，开始/结束时间取录制时的墙钟时间；
- **GPS 路线 `HKWorkoutRoute`**：来自会话的有效定位点（需要至少 2 个有效点；每 500 点分批写入）；
- **步数样本 `stepCount`**：由 `CMPedometer` 的累计步数差分成区间样本；没有计步样本但有总步数时写一条整段样本；
- **距离样本 `distanceWalkingRunning` 或 `distanceCycling`**：由相邻定位点距离累加，按区间写入；
- **活动能量估算 `activeEnergyBurned`**：按界面填写的体重 + 距离/时长估算（跑步 1.036、步行 0.53 kcal/kg/km，骑行按 6.8 MET），**不是实测**；体重留空则不写；
- **爬楼层数 `flightsClimbed`**：由计步器的 `floorsAscended` 差值写入；
- 写入来源显示为「运动回放」，多次点击会生成多条记录，可在 健康 App → 头像 → 隐私与访问权限 → 数据 → 运动回放 中删除。

**重要限制与签名要求**：

- 这是把**历史录制会话**写成训练记录，不是实时伪造 Core Motion；第三方 App 能否看到取决于它是否读取 HealthKit。
- HealthKit 需要 App 带 `com.apple.developer.healthkit` entitlement（工程已加 `Config/MotionReplay.entitlements` 与 Info.plist 权限说明）。**免费 Apple ID 的 Personal Team 通常不授予 HealthKit entitlement**；用 AltStore 免费签名可能装得上但授权/写入失败，或者重签失败。若要稳定使用，需要 **Apple Developer Program（付费）** 账号签名/构建。当前免费签名环境下的实际表现需真机验证。
- HealthKit 只保存本机健康数据库，App 不上传；用户需在系统弹出的权限页允许写入。
- 如果目标只是让第三方 App 读数据，它不一定读 HealthKit；高德/百度地图通常不读。HealthKit 写入无法伪造陀螺仪/加速度/实时步频。

### 方式 D：iPhone 本机用 Reloc 模拟（无需 Mac 运行，但需要能安装 Reloc）

**Reloc 的做法（基于对其 1.0.7 源码的阅读）**

- Reloc 是运行在 iPhone/iPad 本机的开源 App（AGPL-3.0-only，iOS/iPadOS 16+）。
- 它通过系统 `CoreAccessories` 在本机创建虚拟外设与 iAP2 端点，完成 iAP2 链路握手、**MFi-v3 鉴权**（`certificate.p7b` + `identity.pk8`），再以 NMEA-0183（`$GPGGA`/`$GPRMC`）流式发送坐标；系统把定位当作外接 GPS 来源，`CLLocation.sourceInformation.isProducedByAccessory` 为 true。
- 因此它**不需要 Mac、VB、代理回环或配对文件**（README 称 v1.0.3 起）；但源码编译需要自备 MFi-v3 凭据，且源码包的 `Reloc/Resources/MFi` 只有 `.gitkeep`。README 称 GitHub Releases 提供可直接签名的未签名 IPA（普通用户无需自己准备凭据）——这一点未在本机验证。
- Reloc 的 GPX 解析读取 `trkpt`/`rtept`/`wpt`，**不读取 `<time>`**；轨迹按 Reloc 设置的速度/配速回放，不是本工程的原始时间轴。
- Reloc 只改定位，不改 Core Motion；远距离（>15 km）模拟可能受系统 Wi‑Fi/基站校验影响，README 给出 `gs-loc.apple.com` / `gs-loc-cn.apple.com` 的防回弹代理规则或关闭 Wi‑Fi/飞行模式的建议；具体限制以其 README 为准。
- 本工程**没有复制 Reloc 源码**，以免引入 AGPL 传染、MFi 凭据缺失和 App Store 审核问题；只做文件格式兼容与文档协同。

**在 iPhone 上安装并使用 Reloc**

1. 用电脑下载 Reloc 的 **GitHub Release 未签名 IPA**（不是源码 zip；不要在 iPhone Safari 直接下载，避免截断/损坏，见 Reloc FAQ）。
2. 用合法自签工具（AltStore / SideStore 等，使用自己的 Apple ID；或借用 Mac 的 Xcode）签名安装到 iPhone；具体签名步骤见 [INSTALL_NO_MAC.md](INSTALL_NO_MAC.md)。安装后到 设置 → 通用 → VPN 与设备管理 信任开发者证书，并按提示开启开发者模式。
3. iPhone 设置 → 隐私与安全性 → 定位服务 → Reloc：设为「始终」，打开「精确位置」。
4. 从本工程 App 导出 `reloc-route.gpx`，点分享发送到 Reloc（或存到「文件」后在 Reloc 内导入）。Reloc 会把它加入路线列表；选择路线、设置速度并开始模拟。
5. 若位置没有切换：按 Reloc 提示执行「一键刷新定位服务」（关闭定位服务约 7 秒再打开，必要时 15–30 秒）。模拟完成后切到 Apple 地图 / 高德 / 百度地图查看。
6. 结束时在 Reloc 中停止并恢复真实定位；若仍有缓存，按提示刷新或重启。

**限制与风险**

- 需要能安装/签名 Reloc；中国大陆网络及非官方签名工具的可用性需自行确认。
- Reloc 的定位生效依赖外设鉴权与系统 `locationd` 的缓存/筛选，iOS 27.2.1 上是否稳定需实测；MFi 凭据不来自本工程。
- 仅适合个人开发调试与协议研究；不要用于打卡、规避规则等用途；Reloc 的 AGPL 条款和 Apple 条款需自行遵守。
- 本工程 iOS App 自身的安装同样需要 IPA 构建与签名：没有 Mac 时可按 [INSTALL_NO_MAC.md](INSTALL_NO_MAC.md) 用 GitHub Actions 的 macOS runner 构建未签名 IPA，再用 AltStore/SideStore 自签安装。

## 6. 真机验证清单（C 层）

- [ ] `xcrun devicectl list devices` 能看到设备且状态正常。
- [ ] `xcrun devicectl help device simulate location` 确认 `coordinate`/`clear`（及可选 `route`）参数与脚本一致。
- [ ] `--dry-run` 打印的命令正确。
- [ ] 正式回放后 Apple 地图定位点移动；记录移动频率与时间误差。
- [ ] 高德/百度地图：确认定位点是否移动、是否拒绝 `isSimulatedBySoftware`、是否出现坐标偏移（WGS‑84 vs GCJ‑02/BD‑09）。
- [ ] 检查目标 App 是否识别模拟定位或拒绝导航；记录实际表现（不同 App/版本可能不同）。
- [ ] 确认模拟定位期间 Core Motion 仍为真实数据（C 层不会改 IMU）。
- [ ] 结束后执行 `clear`，确认地图恢复真实位置。

## 7. 隐私与上架注意

- 定位与运动用途字符串已提供；后台定位仅用于录制真实运动轨迹，录制结束即停止定位。
- 数据默认仅本地存储，导出由用户主动分享；上架时在 App Store Connect 填写隐私标签，并按需声明本地处理的数据类型。
- App 内不含系统定位模拟或第三方 App 注入；C 层是 Mac 端开发者工具，不进入 iOS App 包。
- 不要使用私有 API、企业证书绕过审核或宣传“虚拟定位/伪造 GPS”功能。
- `PrivacyInfo.xcprivacy` 中声明的 `NSPrivacyAccessedAPICategorySystemBootTime` / `35F9.1` 对应 `ProcessInfo.systemUptime` 时间差测量。

## 8. 故障排查

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 开始录制提示定位权限未授予 | 用户拒绝或未弹窗 | 到 设置 → 隐私与安全性 → 定位服务 允许本 App；回到 App 再点开始 |
| 定位点长期为 0 | 室内/GPS 无信号；权限为使用期间但 App 在后台被杀死 | 到户外测试；检查后台定位模式与开发者模式；查看状态栏定位指示 |
| Device Motion 无数据 | 设备/模拟器不支持或权限被拒 | 用真机；检查 设置 → 隐私与安全性 → 运动与健身；检查 `isDeviceMotionAvailable` |
| 计步无数据 | 设备不支持或运动权限拒绝 | 检查 `CMPedometer.isStepCountingAvailable()` 等可用性；真机测试；允许运动权限 |
| 导出文件分享不显示 | 临时目录文件未生成或按钮未刷新 | 重新点「生成导出文件」；确认底部错误提示 |
| Mac 脚本报 `devicectl` 无此子命令 | Xcode 版本过旧或参数不同 | 升级到 Xcode 27；运行 `xcrun devicectl help device simulate location` 核对参数 |
| 模拟定位不恢复 | 脚本被中断或未执行 clear | `xcrun devicectl device simulate location clear --device <UDID>`，或重启 iPhone |
| 地图 App 不跟随 | App 过滤模拟定位/坐标偏移/导航未开始 | 换 Apple 地图对照；检查 `isSimulatedBySoftware`；用已知坐标核对偏移；在目标 App 内开始导航 |

## 9. 未完成/需后续验证

- 本工程尚未在 Mac/Xcode 上实际编译、签名、真机运行；以上步骤基于官方文档与代码静态设计。
- `devicectl` 的 `route` 文件格式、时间戳/变速语义未在工程中使用；脚本采用逐点 `coordinate` 并已做 `--dry-run`。
- Xcode GPX `<time>` 的精确插值行为、真机上 Xcode Run scheme 的整机持续性需实测。
- 目标 App（Apple 地图/高德/百度）对模拟定位的接受度与坐标系偏移需实测。
- `CMMotionManager` 同时开启 deviceMotion + 原始加速度计/陀螺仪的实际采样率/稳定性需真机验证；`CMMotionManager` 是否需要运动权限弹窗以真机为准（`NSMotionUsageDescription` 已保留）。
- `CMSensorRecorder` 后台备份、HealthKit 导入导出、Apple Watch 支持未实现。
- 超长会话（例如超过 20 分钟、50 Hz 多数据流）会一次性读入内存回放，打开详情页可能较慢；如后续需要更长录制，可改为分块加载。
