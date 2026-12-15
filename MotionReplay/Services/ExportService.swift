import Foundation

struct ExportFile: Identifiable {
    let id = UUID()
    let name: String
    let url: URL
    let size: Int
}

enum ExportError: LocalizedError {
    case emptyRange
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyRange:
            return "所选时间段为空，请调整开始和结束时间。"
        case .writeFailed(let name):
            return "写入导出文件失败：\(name)"
        }
    }
}

enum ExportService {
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// 导出全部格式；如果给出 `from`/`to`（相对会话开始的秒数），先截取并重基时间轴。
    static func exportAll(session: LoadedSession, from: Double? = nil, to: Double? = nil) throws -> [ExportFile] {
        let clipped: Bool
        let target: LoadedSession
        if let from, let to {
            guard let trimmed = trimmedSession(session, from: from, to: to) else {
                throw ExportError.emptyRange
            }
            target = trimmed
            clipped = true
        } else {
            target = session
            clipped = false
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MotionReplayExports", isDirectory: true)
            .appendingPathComponent("\(target.metadata.id.uuidString)-\(timestamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var files: [ExportFile] = []

        // 1. Canonical JSON
        let export = SessionExport(
            formatVersion: 1,
            generator: "MotionReplay iOS",
            exportedAt: Date(),
            metadata: target.metadata,
            timebase: target.timebase,
            locations: target.locations,
            deviceMotion: target.deviceMotion,
            accelerometer: target.accelerometer,
            gyroscope: target.gyroscope,
            pedometer: target.pedometer
        )
        let jsonEncoder = JSONEncoder()
        jsonEncoder.dateEncodingStrategy = .iso8601
        jsonEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let jsonData = try jsonEncoder.encode(export)
        files.append(try writeData(jsonData, name: "session.json", to: directory))

        // 2. CSVs
        files.append(try writeText(locationsCSV(target.locations), name: "locations.csv", to: directory))
        files.append(try writeText(deviceMotionCSV(target.deviceMotion), name: "device_motion.csv", to: directory))
        files.append(try writeText(rawIMUCSV(target.accelerometer), name: "accelerometer.csv", to: directory))
        files.append(try writeText(rawIMUCSV(target.gyroscope), name: "gyroscope.csv", to: directory))
        files.append(try writeText(pedometerCSV(target.pedometer), name: "pedometer.csv", to: directory))

        // 3. GPX
        files.append(try writeText(GPXWriter.standardGPX(for: target), name: "route.gpx", to: directory))
        files.append(try writeText(GPXWriter.standardGPX(for: target), name: "reloc-route.gpx", to: directory))
        files.append(try writeText(GPXWriter.xcodeWaypointsGPX(for: target), name: "xcode-location.gpx", to: directory))

        // 4. devicectl replay manifest（我们自己的格式，供 Mac 端 Swift 脚本使用）
        let manifest = DeviceCtlReplayManifest(
            formatVersion: 1,
            generator: "MotionReplay iOS",
            sessionID: target.metadata.id,
            duration: target.duration,
            points: target.locations.map {
                DeviceCtlReplayManifest.Point(t: $0.t, lat: $0.lat, lon: $0.lon)
            }
        )
        let manifestEncoder = JSONEncoder()
        manifestEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try manifestEncoder.encode(manifest)
        files.append(try writeData(manifestData, name: "devicectl_route.json", to: directory))

        // 5. README
        files.append(try writeText(readme(session: target, clipped: clipped), name: "README.txt", to: directory))

        return files
    }

    // MARK: - Trimming

    static func trimmedSession(_ session: LoadedSession, from start: Double, to end: Double) -> LoadedSession? {
        let total = session.duration
        let lower = max(0, min(start, total))
        let upper = max(lower, min(end, total))
        guard upper - lower > 0.001 else { return nil }

        func shiftLocation(_ sample: LocationSample) -> LocationSample {
            var copy = sample
            copy.t = max(0, sample.t - lower)
            return copy
        }
        func shiftMotion(_ sample: MotionSample) -> MotionSample {
            var copy = sample
            copy.t = max(0, sample.t - lower)
            return copy
        }
        func shiftRaw(_ sample: RawIMUSample) -> RawIMUSample {
            var copy = sample
            copy.t = max(0, sample.t - lower)
            return copy
        }

        let locations = session.locations.filter { $0.t >= lower && $0.t <= upper }.map(shiftLocation)
        let motion = session.deviceMotion.filter { $0.t >= lower && $0.t <= upper }.map(shiftMotion)
        let accelerometer = session.accelerometer.filter { $0.t >= lower && $0.t <= upper }.map(shiftRaw)
        let gyroscope = session.gyroscope.filter { $0.t >= lower && $0.t <= upper }.map(shiftRaw)

        // 计步数据是累计值：减去片段开始前的基线，使片段从 0 开始。
        let baseline = session.pedometer.last { $0.t <= lower }
        let baseSteps = baseline?.steps ?? 0
        let baseDistance = baseline?.distance ?? 0
        let baseFloorsUp = baseline?.floorsAscended ?? 0
        let baseFloorsDown = baseline?.floorsDescended ?? 0
        let pedometer: [PedometerSample] = session.pedometer
            .filter { $0.t >= lower && $0.t <= upper }
            .map { sample in
                var copy = sample
                copy.t = max(0, sample.t - lower)
                return PedometerSample(
                    t: copy.t,
                    startWall: sample.startWall,
                    endWall: sample.endWall,
                    steps: max(0, sample.steps - baseSteps),
                    distance: sample.distance.map { max(0, $0 - baseDistance) },
                    currentPace: sample.currentPace,
                    averageActivePace: sample.averageActivePace,
                    currentCadence: sample.currentCadence,
                    floorsAscended: sample.floorsAscended.map { max(0, $0 - baseFloorsUp) },
                    floorsDescended: sample.floorsDescended.map { max(0, $0 - baseFloorsDown) }
                )
            }

        let newUptimeStart = session.metadata.uptimeStart + lower
        let newWallStart = session.timebase.wallDate(forUptime: newUptimeStart)
        let newDuration = upper - lower
        let newID = UUID()
        let counts = SessionCounts(
            locations: locations.count,
            deviceMotion: motion.count,
            accelerometer: accelerometer.count,
            gyroscope: gyroscope.count,
            pedometer: pedometer.count
        )
        let notes = session.metadata.notes + String(
            format: "\n导出片段：%.2f–%.2f 秒（相对原会话）",
            locale: posix,
            lower,
            upper
        )
        let metadata = SessionMetadata(
            id: newID,
            name: session.metadata.name + "（片段）",
            wallStart: newWallStart,
            uptimeStart: newUptimeStart,
            wallEnd: newWallStart.addingTimeInterval(newDuration),
            uptimeEnd: newUptimeStart + newDuration,
            deviceModel: session.metadata.deviceModel,
            systemVersion: session.metadata.systemVersion,
            appVersion: session.metadata.appVersion,
            notes: notes,
            counts: counts
        )
        return LoadedSession(
            metadata: metadata,
            locations: locations,
            deviceMotion: motion,
            accelerometer: accelerometer,
            gyroscope: gyroscope,
            pedometer: pedometer
        )
    }

    // MARK: - CSV

    private static func locationsCSV(_ samples: [LocationSample]) -> String {
        let headers = [
            "t_seconds", "wall_time", "latitude", "longitude", "altitude_m",
            "horizontal_accuracy_m", "vertical_accuracy_m", "speed_mps",
            "speed_accuracy_mps", "course_deg", "course_accuracy_deg",
            "floor", "is_simulated_by_software", "is_produced_by_accessory"
        ]
        let rows = samples.map { s in
            [
                number(s.t),
                GPXWriter.iso8601(s.date),
                number(s.lat),
                number(s.lon),
                number(s.altitude),
                number(s.horizontalAccuracy),
                number(s.verticalAccuracy),
                number(s.speed),
                number(s.speedAccuracy),
                number(s.course),
                number(s.courseAccuracy),
                s.floor.map(String.init) ?? "",
                s.isSimulatedBySoftware ? "true" : "false",
                s.isProducedByAccessory ? "true" : "false"
            ]
        }
        return csv(headers: headers, rows: rows)
    }

    private static func deviceMotionCSV(_ samples: [MotionSample]) -> String {
        let headers = [
            "t_seconds", "timestamp_boot_seconds",
            "quaternion_x", "quaternion_y", "quaternion_z", "quaternion_w",
            "roll_rad", "pitch_rad", "yaw_rad",
            "rotation_rate_x_rad_s", "rotation_rate_y_rad_s", "rotation_rate_z_rad_s",
            "user_acceleration_x_g", "user_acceleration_y_g", "user_acceleration_z_g",
            "gravity_x_g", "gravity_y_g", "gravity_z_g",
            "magnetic_field_x_uT", "magnetic_field_y_uT", "magnetic_field_z_uT"
        ]
        let rows = samples.map { s in
            [
                number(s.t), number(s.timestamp),
                number(s.qx), number(s.qy), number(s.qz), number(s.qw),
                number(s.roll), number(s.pitch), number(s.yaw),
                number(s.rotX), number(s.rotY), number(s.rotZ),
                number(s.userAccX), number(s.userAccY), number(s.userAccZ),
                number(s.gravityX), number(s.gravityY), number(s.gravityZ),
                number(s.magX), number(s.magY), number(s.magZ)
            ]
        }
        return csv(headers: headers, rows: rows)
    }

    private static func rawIMUCSV(_ samples: [RawIMUSample]) -> String {
        let headers = ["t_seconds", "timestamp_boot_seconds", "x", "y", "z"]
        let rows = samples.map { s in
            [number(s.t), number(s.timestamp), number(s.x), number(s.y), number(s.z)]
        }
        return csv(headers: headers, rows: rows)
    }

    private static func pedometerCSV(_ samples: [PedometerSample]) -> String {
        let headers = [
            "t_seconds", "start_wall_time", "end_wall_time", "steps", "distance_m",
            "current_pace_s_per_m", "average_active_pace_s_per_m", "current_cadence_steps_per_s",
            "floors_ascended", "floors_descended"
        ]
        let rows = samples.map { s in
            [
                number(s.t),
                GPXWriter.iso8601(Date(timeIntervalSince1970: s.startWall)),
                GPXWriter.iso8601(Date(timeIntervalSince1970: s.endWall)),
                String(s.steps),
                optionalNumber(s.distance),
                optionalNumber(s.currentPace),
                optionalNumber(s.averageActivePace),
                optionalNumber(s.currentCadence),
                s.floorsAscended.map(String.init) ?? "",
                s.floorsDescended.map(String.init) ?? ""
            ]
        }
        return csv(headers: headers, rows: rows)
    }

    private static func csv(headers: [String], rows: [[String]]) -> String {
        var lines = [headers.map(escapeCSV).joined(separator: ",")]
        lines.append(contentsOf: rows.map { row in
            row.map(escapeCSV).joined(separator: ",")
        })
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func escapeCSV(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    private static func number(_ value: Double) -> String {
        String(format: "%.9f", locale: posix, value)
    }

    private static func optionalNumber(_ value: Double?) -> String {
        guard let value else { return "" }
        return number(value)
    }

    // MARK: - Files

    private static func writeText(_ text: String, name: String, to directory: URL) throws -> ExportFile {
        guard let data = text.data(using: .utf8) else {
            throw ExportError.writeFailed(name)
        }
        return try writeData(data, name: name, to: directory)
    }

    private static func writeData(_ data: Data, name: String, to directory: URL) throws -> ExportFile {
        let url = directory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ExportError.writeFailed(name)
        }
        return ExportFile(name: name, url: url, size: data.count)
    }

    // MARK: - README

    private static func readme(session: LoadedSession, clipped: Bool) -> String {
        let name = session.metadata.name
        let duration = session.duration
        let id = session.metadata.id.uuidString
        let start = GPXWriter.iso8601(session.metadata.wallStart)
        return """
        MotionReplay 导出包
        ====================
        会话：\(name)
        会话 ID：\(id)
        开始时间（UTC）：\(start)
        时长（秒）：\(String(format: "%.2f", locale: posix, duration))
        是否时间段片段：\(clipped ? "是（时间轴已重基到 0）" : "否")

        文件说明
        --------
        session.json          完整会话（元数据 + 各数据流），回放与分析用
        locations.csv         GPS 采样
        device_motion.csv     Device Motion（姿态、旋转速率、用户加速度、重力、磁场）
        accelerometer.csv     原始加速度计采样（g）
        gyroscope.csv         原始陀螺仪采样（rad/s）
        pedometer.csv         计步数据（累计值）
        route.gpx             标准 GPX 1.1 轨迹（trk/trkseg/trkpt）
        reloc-route.gpx       同上，专门用于分享到 Reloc（iPhone 本机虚拟外设定位）
        xcode-location.gpx    Xcode 位置模拟专用（只含 wpt；Xcode 不支持 trk/rte）
        devicectl_route.json  供 Mac 端 tools/replay_devicectl.swift 使用的回放清单

        时间基准
        --------
        所有 t_seconds 均为相对会话开始的单调秒数；Core Motion 的原始 timestamp 为开机后秒数。
        GPX 里的 <time> 使用原始 UTC 墙钟时间。

        C 层整机定位模拟（需要另一台 Mac + Xcode 27）
        --------------------------------------------
        1. 在 Mac 上安装 Xcode 27，把 iPhone 用 USB 或同一 Wi-Fi 配对并信任。
        2. iPhone：设置 → 隐私与安全性 → 开发者模式 → 打开并重启。
        3. 把本导出包和工程里的 tools/replay_devicectl.swift 放到 Mac 上。
        4. 在 Mac 终端运行（先 dry-run 看命令）：
           xcrun devicectl list devices
           swift tools/replay_devicectl.swift --device <UDID> --manifest devicectl_route.json --dry-run
           swift tools/replay_devicectl.swift --device <UDID> --manifest devicectl_route.json
        5. 回放期间打开 Apple 地图 / 高德 / 百度地图观察位置移动。
        6. 结束务必恢复真实定位：
           xcrun devicectl device simulate location clear --device <UDID>
        注意：官方整机模拟只改定位，不会改 Core Motion；实际支持情况、移动频率和
        目标 App 是否接受模拟位置需要在真机验证（详见工程 docs/USAGE.md）。

        iPhone 本机模拟（没有 Mac 时的替代，需自行安装 Reloc）
        -----------------------------------------------------
        Reloc 是第三方开源 App（AGPL-3.0），用虚拟外设/iAP2 让系统把 NMEA 当外设 GPS。
        把 reloc-route.gpx 分享/存到 iPhone，用 Reloc 打开导入，选路线并开始定位；
        它按自身配速设置回放几何轨迹，不读取 GPX 的 <time>，因此不保证原始时间轴配速。
        详细步骤、限制与风险见工程 docs/USAGE.md 的「C 层方式 D」。

        Windows 本机模拟（需要电脑 + USB，已实测 iOS 26.6.2）
        ---------------------------------------------------
        在已连接、已信任、开发者模式开启的 Windows 电脑上，可用 pymobiledevice3 走
        DVT LocationSimulation 模拟定位；本工程 tools/win_simulate_location.ps1 封装了它：
          .\\tools\\win_simulate_location.ps1 play -Gpx route.gpx   （按 trkpt 的 <time> 回放）
          .\\tools\\win_simulate_location.ps1 clear                 （恢复真实定位）
        iOS 27 更新后需要重新验证。详见 docs/USAGE.md 的「方式 E」。
        """
    }
}
