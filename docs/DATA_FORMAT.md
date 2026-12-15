# 数据格式说明

## 1. 时间基准（关键）

所有回放与分析都以**相对会话开始的单调秒数** `t` 为唯一时间轴：

- 会话开始时同时记录 `wallStart = Date()` 与 `uptimeStart = ProcessInfo.systemUptime`（开机后秒数）。
- Core Motion 的 `CMLogItem.timestamp` 是**开机后秒数**，样本 `t = timestamp - uptimeStart`。
- GPS 的 `CLLocation.timestamp` 是**墙钟时间**；回调时用 `systemUptime - (Date() - location.timestamp)` 映射到开机时钟，再减 `uptimeStart` 得到 `t`，同时保留原始 `wallTime`（Unix 秒）用于 GPX 导出。
- 这样系统校时/NTP 调整不会打乱传感器与 GPS 的同步播放顺序。

## 2. 本机会话目录

存储位置：`Application Support/MotionReplay/Sessions/<UUID>/`

```
metadata.json          会话元数据
locations.jsonl        GPS 样本（一行一个 JSON）
device_motion.jsonl    Device Motion 样本
accelerometer.jsonl    原始加速度计样本
gyroscope.jsonl        原始陀螺仪样本
pedometer.jsonl        计步样本
```

JSONL 每行是一个紧凑 JSON 对象，UTF-8，换行分隔；写入器串行追加，录制中异常退出时已写入的行仍可读取。

### 2.1 `metadata.json`

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | UUID 字符串 | 会话 ID |
| `name` | String | 会话名称 |
| `wallStart` | ISO8601 | 会话开始的墙钟时间（UTC） |
| `uptimeStart` | Double | 会话开始时的 `systemUptime`（秒） |
| `wallEnd` / `uptimeEnd` | ISO8601 / Double? | 录制结束时间；异常中断时可能为空 |
| `deviceModel`, `systemVersion`, `appVersion` | String | 设备/系统/App 版本 |
| `notes` | String | 备注（导出片段时会追加原区间） |
| `counts` | Object | `locations`, `deviceMotion`, `accelerometer`, `gyroscope`, `pedometer` 样本数 |

### 2.2 `locations.jsonl` (`LocationSample`)

| 字段 | 单位 | 说明 |
| --- | --- | --- |
| `t` | 秒 | 相对会话开始 |
| `wallTime` | Unix 秒 | `CLLocation.timestamp` 原始墙钟时间 |
| `lat`, `lon` | 度 | WGS‑84（Core Location 原始坐标） |
| `altitude` | 米 | 海拔 |
| `horizontalAccuracy`, `verticalAccuracy` | 米 | 小于 0 表示无效（无效水平精度的点不写入） |
| `speed` | m/s | 负值表示无效 |
| `speedAccuracy` | m/s | 速度精度 |
| `course` | 度 | 航向，负值表示无效 |
| `courseAccuracy` | 度 | 航向精度 |
| `floor` | Int? | 楼层（若系统提供） |
| `isSimulatedBySoftware` | Bool | 来自 `CLLocationSourceInformation`，Xcode 调试 GPX 通常为 true |
| `isProducedByAccessory` | Bool | 是否来自外部 GPS 配件（如 MFi 配件/CarPlay） |

### 2.3 `device_motion.jsonl` (`MotionSample`)

| 字段 | 单位 | 说明 |
| --- | --- | --- |
| `t` | 秒 | 相对会话开始 |
| `timestamp` | 秒 | 原始 `CMDeviceMotion.timestamp`（开机后秒数） |
| `qx`, `qy`, `qz`, `qw` | — | 姿态四元数（`xArbitraryZVertical` 参考系） |
| `roll`, `pitch`, `yaw` | 弧度 | 姿态角 |
| `rotX`, `rotY`, `rotZ` | rad/s | 旋转速率 |
| `userAccX/Y/Z` | g | 用户加速度（已去重力） |
| `gravityX/Y/Z` | g | 重力方向 |
| `magX/Y/Z` | µT | 校准后磁场（`magneticField.field`） |

采样间隔设置为 1/50 s（50 Hz）；实际频率由设备/系统决定。

### 2.4 `accelerometer.jsonl` / `gyroscope.jsonl` (`RawIMUSample`)

| 字段 | 单位 | 说明 |
| --- | --- | --- |
| `t` | 秒 | 相对会话开始 |
| `timestamp` | 秒 | 原始 `CMLogItem.timestamp`（开机后秒数） |
| `x`, `y`, `z` | 加速度：g；陀螺仪：rad/s | 原始三轴读数 |

### 2.5 `pedometer.jsonl` (`PedometerSample`)

| 字段 | 单位 | 说明 |
| --- | --- | --- |
| `t` | 秒 | 相对会话开始 |
| `startWall`, `endWall` | Unix 秒 | `CMPedometerData` 起止时间 |
| `steps` | 步 | 从会话开始累计 |
| `distance` | 米 | 累计距离（设备支持时） |
| `currentPace` | s/m | 当前配速（注意单位是秒/米） |
| `averageActivePace` | s/m | 平均活跃配速 |
| `currentCadence` | 步/秒 | 当前步频（UI 中换算为步/分） |
| `floorsAscended`, `floorsDescended` | 层 | 累计楼层 |

> 计步数据是系统累计值；分析时用最新值，导出片段时按片段开始前的基线重新归零。

## 3. 导出文件

「会话 → 导出」生成到临时目录，通过系统分享面板保存。若选择时间段，导出前会裁剪并重基时间轴：

- 样本 `t' = t - lower`；
- 新 `uptimeStart' = uptimeStart + lower`，`wallStart'`、`wallEnd'` 对应平移；
- 计步累计值减去片段起点前基线；
- GPX 中的绝对时间保持原值（与新 `wallStart' + t'` 一致）；
- 所有样本中 `wallTime` 保持不变；需要重新映射时按新时间基准计算。

### 3.1 `session.json`

```
{
  "formatVersion": 1,
  "generator": "MotionReplay iOS",
  "exportedAt": "<ISO8601>",
  "metadata": { ...SessionMetadata... },
  "timebase": { "wallStart": "<ISO8601>", "uptimeStart": 12345.67 },
  "locations": [ ...LocationSample... ],
  "deviceMotion": [ ...MotionSample... ],
  "accelerometer": [ ...RawIMUSample... ],
  "gyroscope": [ ...RawIMUSample... ],
  "pedometer": [ ...PedometerSample... ]
}
```

### 3.2 CSV

- `locations.csv`：`t_seconds, wall_time, latitude, longitude, altitude_m, horizontal_accuracy_m, vertical_accuracy_m, speed_mps, speed_accuracy_mps, course_deg, course_accuracy_deg, floor, is_simulated_by_software, is_produced_by_accessory`
- `device_motion.csv`：`t_seconds, timestamp_boot_seconds, quaternion_x/y/z/w, roll_rad, pitch_rad, yaw_rad, rotation_rate_x/y/z_rad_s, user_acceleration_x/y/z_g, gravity_x/y/z_g, magnetic_field_x/y/z_uT`
- `accelerometer.csv` / `gyroscope.csv`：`t_seconds, timestamp_boot_seconds, x, y, z`
- `pedometer.csv`：`t_seconds, start_wall_time, end_wall_time, steps, distance_m, current_pace_s_per_m, average_active_pace_s_per_m, current_cadence_steps_per_s, floors_ascended, floors_descended`

CSV 为 UTF‑8（带 BOM），逗号分隔，CRLF 换行；字段含逗号/引号/换行时按 RFC 4180 加引号。

### 3.3 `route.gpx`

标准 GPX 1.1：`<gpx><metadata/><trk><trkseg><trkpt lat lon><ele/><time/></trkpt>...</trkseg></trk></gpx>`，WGS‑84，时间 UTC ISO8601。

Windows 上可直接用 `pymobiledevice3 developer dvt simulate-location play route.gpx` 按 `<trkpt>` 的 `<time>` 间隔回放（实测 iOS 26.6.2）。

### 3.3.1 `reloc-route.gpx`

与 `route.gpx` 内容相同，只是文件名明确指向 Reloc。Reloc 的 GPX 解析器按 `trkpt`（优先）→ `rtept` → `wpt` 的顺序取点，能读取本文件；但它**不读取 `<time>`**，回放时按 Reloc 内设置的配速推进，因此不能保留原会话的时间戳/变速。

### 3.4 `xcode-location.gpx`

Xcode 位置模拟专用：只包含 `<wpt lat lon><ele/><time/></wpt>`。Apple Xcode 帮助明确说明不支持 `rte` 和 `trk` 标签，所以不能把 `route.gpx` 直接拿去给 Xcode 模拟。

> Apple 帮助未详细说明 `<time>` 在 Xcode GPX 中的插值规则；社区资料称带 `<time>` 时 Xcode 会按时间差移动（需验证）。

### 3.5 `devicectl_route.json`

这是本工程自定义的回放清单，**不是** `devicectl` 自带的 `route` 文件格式：

```json
{
  "formatVersion": 1,
  "generator": "MotionReplay iOS",
  "sessionID": "UUID",
  "duration": 123.45,
  "points": [
    { "t": 0.0, "lat": 31.2304, "lon": 121.4737 }
  ]
}
```

`tools/replay_devicectl.swift` 读取它，按 `t`（及 `--rate` 倍率）逐点调用：

```bash
xcrun devicectl device simulate location coordinate --device <UDID> --latitude <lat> --longitude <lon>
```

正常结束后调用 `clear` 恢复真实定位。具体 `devicectl` 参数以本机 Xcode 27 的 `xcrun devicectl help device simulate location` 为准。

## 4. 单位与参考系速查

| 数据 | 单位 | 参考系/说明 |
| --- | --- | --- |
| 位置 | 度 | WGS‑84 |
| 海拔/距离 | 米 | — |
| 速度 | m/s | 展示时 ×3.6 转 km/h |
| 配速（展示） | 分:秒 /km | 由总时长与总距离计算 |
| 加速度 | g | `userAcceleration` 已去重力；原始加速度计包含重力分量 |
| 旋转速率 | rad/s | — |
| 姿态 | rad（导出 CSV 用 rad，界面/分析用度） | `xArbitraryZVertical`，未做磁北校准 |
| 磁场 | µT | 已校准 |
| 步频（CMPedometer） | 步/秒 | 界面换算为步/分 |

## 5. 已知限制

- 原始加速度计与 Device Motion 同时通过一个 `CMMotionManager` 采集；不同设备/系统上同时开启多个服务的实际采样率可能变化，需真机确认。
- GPS 与 Core Motion 的时间对齐依赖回调时读取的 `systemUptime`；极少数系统时钟异常会自动夹紧到 `>= 0`。
- 未实现 `CMSensorRecorder` 备份和 HealthKit 导入/导出；后台采集依赖定位后台会话。
- 距离、海拔、配速均为基于原始样本的简化计算，未做滤波/纠偏；正式分析请以原始 CSV/JSON 为准。
