import Foundation
import CoreLocation

// MARK: - Timebase

/// 会话统一时间基准。
///
/// - `wallStart` 是会话开始时的墙钟时间（用于 GPX 导出与展示）。
/// - `uptimeStart` 是同一时刻的 `ProcessInfo.systemUptime`（开机后秒数）。
/// - 所有样本的 `t` 都是「相对会话开始的单调秒数」，用于回放与分析，避免系统校时影响顺序。
struct Timebase: Codable, Hashable {
    let wallStart: Date
    let uptimeStart: TimeInterval

    init(wallStart: Date, uptimeStart: TimeInterval) {
        self.wallStart = wallStart
        self.uptimeStart = uptimeStart
    }

    static func now() -> Timebase {
        let wall = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        return Timebase(wallStart: wall, uptimeStart: uptime)
    }

    func relative(_ uptime: TimeInterval) -> Double {
        max(0, uptime - uptimeStart)
    }

    func wallDate(forUptime uptime: TimeInterval) -> Date {
        wallStart.addingTimeInterval(uptime - uptimeStart)
    }

    func uptime(forWall date: Date) -> TimeInterval {
        uptimeStart + date.timeIntervalSince(wallStart)
    }
}

// MARK: - Counts

struct SessionCounts: Codable, Equatable, Hashable {
    var locations: Int = 0
    var deviceMotion: Int = 0
    var accelerometer: Int = 0
    var gyroscope: Int = 0
    var pedometer: Int = 0

    var total: Int {
        locations + deviceMotion + accelerometer + gyroscope + pedometer
    }
}

// MARK: - Samples

struct LocationSample: Codable, Hashable {
    var t: Double
    let wallTime: Double
    let lat: Double
    let lon: Double
    let altitude: Double
    let horizontalAccuracy: Double
    let verticalAccuracy: Double
    let speed: Double
    let speedAccuracy: Double
    let course: Double
    let courseAccuracy: Double
    let floor: Int?
    let isSimulatedBySoftware: Bool
    let isProducedByAccessory: Bool

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var date: Date {
        Date(timeIntervalSince1970: wallTime)
    }
}

struct MotionSample: Codable, Hashable {
    var t: Double
    let timestamp: Double
    let qx: Double
    let qy: Double
    let qz: Double
    let qw: Double
    let roll: Double
    let pitch: Double
    let yaw: Double
    let rotX: Double
    let rotY: Double
    let rotZ: Double
    let userAccX: Double
    let userAccY: Double
    let userAccZ: Double
    let gravityX: Double
    let gravityY: Double
    let gravityZ: Double
    let magX: Double
    let magY: Double
    let magZ: Double
}

struct RawIMUSample: Codable, Hashable {
    var t: Double
    let timestamp: Double
    let x: Double
    let y: Double
    let z: Double
}

struct PedometerSample: Codable, Hashable {
    var t: Double
    let startWall: Double
    let endWall: Double
    let steps: Int
    let distance: Double?
    let currentPace: Double?
    let averageActivePace: Double?
    let currentCadence: Double?
    let floorsAscended: Int?
    let floorsDescended: Int?
}

// MARK: - Session metadata

struct SessionMetadata: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var wallStart: Date
    var uptimeStart: Double
    var wallEnd: Date?
    var uptimeEnd: Double?
    let deviceModel: String
    let systemVersion: String
    let appVersion: String
    var notes: String
    var counts: SessionCounts

    var duration: Double {
        guard let end = uptimeEnd else { return 0 }
        return max(0, end - uptimeStart)
    }
}

struct LoadedSession: Identifiable {
    var metadata: SessionMetadata
    var locations: [LocationSample]
    var deviceMotion: [MotionSample]
    var accelerometer: [RawIMUSample]
    var gyroscope: [RawIMUSample]
    var pedometer: [PedometerSample]

    var id: UUID { metadata.id }

    var timebase: Timebase {
        Timebase(wallStart: metadata.wallStart, uptimeStart: metadata.uptimeStart)
    }

    /// 回放总时长：优先使用录制的结束时间；若录制异常中断则退回到最后一条样本的时间。
    var duration: Double {
        let lastLocation = locations.last?.t ?? 0
        let lastMotion = deviceMotion.last?.t ?? 0
        let lastAcc = accelerometer.last?.t ?? 0
        let lastGyro = gyroscope.last?.t ?? 0
        let lastPedometer = pedometer.last?.t ?? 0
        let lastSample = max(lastLocation, lastMotion, lastAcc, lastGyro, lastPedometer)
        return max(metadata.duration, lastSample)
    }

    var computedCounts: SessionCounts {
        SessionCounts(
            locations: locations.count,
            deviceMotion: deviceMotion.count,
            accelerometer: accelerometer.count,
            gyroscope: gyroscope.count,
            pedometer: pedometer.count
        )
    }
}

// MARK: - Replay / export models

struct InterpolatedLocation {
    let t: Double
    let lat: Double
    let lon: Double
    let altitude: Double
    let speed: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct SessionExport: Codable {
    let formatVersion: Int
    let generator: String
    let exportedAt: Date
    let metadata: SessionMetadata
    let timebase: Timebase
    let locations: [LocationSample]
    let deviceMotion: [MotionSample]
    let accelerometer: [RawIMUSample]
    let gyroscope: [RawIMUSample]
    let pedometer: [PedometerSample]
}

/// 供 Mac 端 `tools/replay_devicectl.swift` 使用的回放清单。
/// 它不是 `devicectl` 自带的 `route` 文件格式，而是我们自己的简单格式。
struct DeviceCtlReplayManifest: Codable {
    struct Point: Codable {
        let t: Double
        let lat: Double
        let lon: Double
    }

    let formatVersion: Int
    let generator: String
    let sessionID: UUID
    let duration: Double
    let points: [Point]
}

// MARK: - Notifications

extension Notification.Name {
    static let sessionsDidChange = Notification.Name("com.example.MotionReplay.sessionsDidChange")
}
