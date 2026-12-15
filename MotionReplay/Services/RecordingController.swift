import Foundation
import Combine
import CoreLocation
import UIKit

/// 录制流程的总控：创建会话、启动/停止三个采集器、维护 UI 状态并保存元数据。
final class RecordingController: ObservableObject {
    @Published var isRecording = false
    @Published var elapsed: TimeInterval = 0
    @Published var locationAuthStatus: CLAuthorizationStatus = .notDetermined
    @Published var locationServicesEnabled = true
    @Published var latestLocation: LocationSample?
    @Published var latestMotion: MotionSample?
    @Published var distanceMeters: Double = 0
    @Published var steps: Int = 0
    @Published var cadence: Double?
    @Published var counts = SessionCounts()
    @Published var lastError: String?
    @Published var statusMessage: String = ""
    @Published var isStarting = false

    private let store = SessionStore.shared
    private let locationRecorder = LocationRecorder()
    private let motionRecorder = MotionRecorder()
    private let pedometerRecorder = PedometerRecorder()

    private let writerLock = NSLock()
    private var writer: SessionWriter?

    private var metadata: SessionMetadata?
    private var timebase: Timebase?
    private var timer: Timer?
    private var lastLocationForDistance: CLLocation?
    private var lastMotionUIUpdate: TimeInterval = 0

    init() {
        locationRecorder.onSample = { [weak self] sample in
            DispatchQueue.main.async {
                self?.receiveLocation(sample)
            }
        }
        locationRecorder.onAuthorizationChange = { [weak self] status in
            DispatchQueue.main.async {
                self?.locationAuthStatus = status
                if status == .denied || status == .restricted {
                    self?.lastError = "定位权限被拒绝，请到系统设置中允许本 App 使用定位。"
                }
            }
        }
        locationRecorder.onError = { [weak self] message in
            DispatchQueue.main.async {
                self?.lastError = message
            }
        }

        motionRecorder.onMotion = { [weak self] sample in
            self?.receiveMotion(sample)
        }
        motionRecorder.onAccelerometer = { [weak self] sample in
            self?.append(sample, to: .accelerometer)
        }
        motionRecorder.onGyroscope = { [weak self] sample in
            self?.append(sample, to: .gyroscope)
        }
        motionRecorder.onError = { [weak self] message in
            DispatchQueue.main.async {
                self?.lastError = message
            }
        }

        pedometerRecorder.onSample = { [weak self] sample in
            self?.append(sample, to: .pedometer)
            DispatchQueue.main.async {
                guard let self, self.isRecording else { return }
                self.steps = sample.steps
                self.cadence = sample.currentCadence
            }
        }
        pedometerRecorder.onError = { [weak self] message in
            DispatchQueue.main.async {
                self?.lastError = message
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Permissions

    func refreshPermissionStatus() {
        locationAuthStatus = locationRecorder.authorizationStatus
        locationServicesEnabled = locationRecorder.locationServicesEnabled
    }

    func requestLocationPermission() {
        lastError = nil
        refreshPermissionStatus()
        switch locationAuthStatus {
        case .notDetermined:
            locationRecorder.requestAuthorization()
            statusMessage = "请在系统弹窗中允许定位；授权后再次点「开始录制」。"
        case .denied, .restricted:
            lastError = "定位权限被拒绝，请到 设置 → 隐私与安全性 → 定位服务 中允许本 App。"
        case .authorizedWhenInUse, .authorizedAlways:
            statusMessage = "定位权限已就绪。"
        @unknown default:
            break
        }
    }

    // MARK: - Recording lifecycle

    func start(name: String) {
        guard !isRecording, !isStarting else { return }
        lastError = nil
        refreshPermissionStatus()

        guard locationServicesEnabled else {
            lastError = "系统定位服务已关闭，请到 设置 → 隐私与安全性 → 定位服务 中开启。"
            return
        }

        switch locationAuthStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            break
        case .notDetermined:
            locationRecorder.requestAuthorization()
            statusMessage = "请先允许定位权限；授权后再次点「开始录制」。"
            return
        case .denied, .restricted:
            lastError = "定位权限被拒绝，请到系统设置中允许本 App 使用定位。"
            return
        @unknown default:
            lastError = "未知的定位权限状态。"
            return
        }

        isStarting = true
        defer { isStarting = false }

        let timebase = Timebase.now()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? Self.defaultName(for: timebase.wallStart) : trimmedName

        do {
            let (newMetadata, newWriter) = try store.createSession(named: finalName, timebase: timebase)
            setWriter(newWriter)
            self.metadata = newMetadata
            self.timebase = timebase

            elapsed = 0
            latestLocation = nil
            latestMotion = nil
            distanceMeters = 0
            steps = 0
            cadence = nil
            counts = SessionCounts()
            lastLocationForDistance = nil
            lastMotionUIUpdate = 0
            lastError = nil
            statusMessage = "录制中：可切到后台，但请不要上滑结束 App。"
            isRecording = true

            locationRecorder.start(timebase: timebase)
            motionRecorder.start(timebase: timebase)
            pedometerRecorder.start(timebase: timebase)

            UIApplication.shared.isIdleTimerDisabled = true
            startTimer()
        } catch {
            setWriter(nil)
            lastError = "无法创建会话：\(error.localizedDescription)"
            statusMessage = ""
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        timer?.invalidate()
        timer = nil

        locationRecorder.stop()
        motionRecorder.stop()
        pedometerRecorder.stop()

        let finalCounts = finishWriter()
        counts = finalCounts

        if var meta = metadata, let timebase {
            let endUptime = ProcessInfo.processInfo.systemUptime
            meta.uptimeEnd = endUptime
            meta.wallEnd = timebase.wallDate(forUptime: endUptime)
            meta.counts = finalCounts
            do {
                try store.writeMetadata(meta)
            } catch {
                lastError = "元数据保存失败：\(error.localizedDescription)"
            }
        }

        metadata = nil
        self.timebase = nil
        UIApplication.shared.isIdleTimerDisabled = false
        statusMessage = "已保存，可在「会话」页回看。"
        NotificationCenter.default.post(name: .sessionsDidChange, object: nil)
    }

    // MARK: - Sample handlers

    private func receiveLocation(_ sample: LocationSample) {
        guard isRecording else { return }
        append(sample, to: .locations)
        latestLocation = sample

        let current = CLLocation(latitude: sample.lat, longitude: sample.lon)
        if let previous = lastLocationForDistance {
            let delta = previous.distance(from: current)
            if delta.isFinite && delta >= 0 && delta < 1000 {
                distanceMeters += delta
            }
        }
        lastLocationForDistance = current
    }

    private func receiveMotion(_ sample: MotionSample) {
        append(sample, to: .motion)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMotionUIUpdate >= 0.2 else { return }
        lastMotionUIUpdate = now
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRecording else { return }
            self.latestMotion = sample
        }
    }

    // MARK: - Timer

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard isRecording, let timebase else { return }
        elapsed = max(0, ProcessInfo.processInfo.systemUptime - timebase.uptimeStart)
        counts = currentCounts()
    }

    // MARK: - Writer helpers

    private func setWriter(_ newWriter: SessionWriter?) {
        writerLock.lock()
        writer = newWriter
        writerLock.unlock()
    }

    private func append<T: Encodable>(_ value: T, to file: SessionFile) {
        writerLock.lock()
        let currentWriter = writer
        writerLock.unlock()
        currentWriter?.append(value, to: file)
    }

    private func currentCounts() -> SessionCounts {
        writerLock.lock()
        let currentWriter = writer
        writerLock.unlock()
        return currentWriter?.currentCounts ?? SessionCounts()
    }

    private func finishWriter() -> SessionCounts {
        writerLock.lock()
        let currentWriter = writer
        writer = nil
        writerLock.unlock()
        return currentWriter?.finish() ?? SessionCounts()
    }

    // MARK: - Formatting

    private static func defaultName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return "运动 \(formatter.string(from: date))"
    }
}
