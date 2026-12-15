import Foundation
import CoreLocation

/// Core Location 录制封装。
/// - 权限：When In Use 即可在 App 存活期间持续录制；配合后台定位模式可在切后台后继续收到更新。
/// - 采样点由 `CLLocationManagerDelegate` 回调给出，转换为相对 `timebase` 的单调时间。
final class LocationRecorder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var timebase: Timebase?

    var onSample: ((LocationSample) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onError: ((String) -> Void)?

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    var locationServicesEnabled: Bool {
        CLLocationManager.locationServicesEnabled()
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
    }

    func requestAuthorization() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func start(timebase: Timebase) {
        self.timebase = timebase
        guard CLLocationManager.locationServicesEnabled() else {
            onError?("系统定位服务已关闭，请到 设置 → 隐私与安全性 → 定位服务 中开启。")
            return
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            onError?("定位权限未授予，请到 设置 中允许本 App 使用定位。")
        @unknown default:
            onError?("未知的定位权限状态。")
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        timebase = nil
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let timebase else { return }
        let now = Date()
        let uptimeNow = ProcessInfo.processInfo.systemUptime
        for location in locations {
            guard let sample = Self.makeSample(
                from: location,
                timebase: timebase,
                now: now,
                uptimeNow: uptimeNow
            ) else { continue }
            onSample?(sample)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .locationUnknown {
            // 暂时定位不到是正常现象，等待下一次回调即可。
            return
        }
        onError?("定位错误：\(error.localizedDescription)")
    }

    // MARK: - Sample conversion

    /// 把 `CLLocation` 转成相对会话起点的样本。
    ///
    /// `CLLocation.timestamp` 是墙钟时间，而 Core Motion 的 `timestamp` 是开机后秒数。
    /// 在回调时刻用「当前 uptime - 当前墙钟与样本墙钟之差」把 GPS 样本映射到同一开机时钟上；
    /// 同时保留原始 `timestamp` 作为 `wallTime` 供 GPX 导出。
    static func makeSample(
        from location: CLLocation,
        timebase: Timebase,
        now: Date,
        uptimeNow: TimeInterval
    ) -> LocationSample? {
        guard location.horizontalAccuracy >= 0 else { return nil }
        let age = max(0, now.timeIntervalSince(location.timestamp))
        let sampleUptime = uptimeNow - age
        let relative = max(0, sampleUptime - timebase.uptimeStart)
        let source = location.sourceInformation
        return LocationSample(
            t: relative,
            wallTime: location.timestamp.timeIntervalSince1970,
            lat: location.coordinate.latitude,
            lon: location.coordinate.longitude,
            altitude: location.altitude,
            horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy,
            speed: location.speed,
            speedAccuracy: location.speedAccuracy,
            course: location.course,
            courseAccuracy: location.courseAccuracy,
            floor: location.floor?.level,
            isSimulatedBySoftware: source?.isSimulatedBySoftware ?? false,
            isProducedByAccessory: source?.isProducedByAccessory ?? false
        )
    }
}
