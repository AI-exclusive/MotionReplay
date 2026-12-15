import Foundation
import CoreMotion

/// Core Motion 录制封装。
/// 只创建一个 `CMMotionManager`，按固定间隔同时采集：
/// - Device Motion（姿态、旋转速率、用户加速度、重力、磁场）
/// - 原始加速度计
/// - 原始陀螺仪
final class MotionRecorder {
    private let manager = CMMotionManager()
    private let queue: OperationQueue
    private let stateLock = NSLock()
    private var timebase: Timebase?
    private var isRunning = false

    var onMotion: ((MotionSample) -> Void)?
    var onAccelerometer: ((RawIMUSample) -> Void)?
    var onGyroscope: ((RawIMUSample) -> Void)?
    var onError: ((String) -> Void)?

    var isDeviceMotionAvailable: Bool {
        manager.isDeviceMotionAvailable
    }

    var isAccelerometerAvailable: Bool {
        manager.isAccelerometerAvailable
    }

    var isGyroAvailable: Bool {
        manager.isGyroAvailable
    }

    init() {
        let operationQueue = OperationQueue()
        operationQueue.name = "com.example.MotionReplay.motion-recorder"
        operationQueue.maxConcurrentOperationCount = 1
        operationQueue.qualityOfService = .userInitiated
        queue = operationQueue

        manager.deviceMotionUpdateInterval = 1.0 / 50.0
        manager.accelerometerUpdateInterval = 1.0 / 50.0
        manager.gyroUpdateInterval = 1.0 / 50.0
    }

    func start(timebase: Timebase) {
        self.timebase = timebase
        setRunning(true)

        guard manager.isDeviceMotionAvailable else {
            reportError("设备不支持 Device Motion。")
            return
        }

        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, error in
            guard let self else { return }
            guard self.running else { return }
            if let error {
                self.reportError("Device Motion：\(error.localizedDescription)")
                return
            }
            guard let motion, let timebase = self.timebase else { return }
            let sample = Self.makeMotionSample(from: motion, timebase: timebase)
            self.onMotion?(sample)
        }

        if manager.isAccelerometerAvailable {
            manager.startAccelerometerUpdates(to: queue) { [weak self] data, error in
                guard let self else { return }
                guard self.running else { return }
                if let error {
                    self.reportError("加速度计：\(error.localizedDescription)")
                    return
                }
                guard let data, let timebase = self.timebase else { return }
                let sample = RawIMUSample(
                    t: max(0, data.timestamp - timebase.uptimeStart),
                    timestamp: data.timestamp,
                    x: data.acceleration.x,
                    y: data.acceleration.y,
                    z: data.acceleration.z
                )
                self.onAccelerometer?(sample)
            }
        }

        if manager.isGyroAvailable {
            manager.startGyroUpdates(to: queue) { [weak self] data, error in
                guard let self else { return }
                guard self.running else { return }
                if let error {
                    self.reportError("陀螺仪：\(error.localizedDescription)")
                    return
                }
                guard let data, let timebase = self.timebase else { return }
                let sample = RawIMUSample(
                    t: max(0, data.timestamp - timebase.uptimeStart),
                    timestamp: data.timestamp,
                    x: data.rotationRate.x,
                    y: data.rotationRate.y,
                    z: data.rotationRate.z
                )
                self.onGyroscope?(sample)
            }
        }
    }

    func stop() {
        setRunning(false)
        manager.stopDeviceMotionUpdates()
        manager.stopAccelerometerUpdates()
        manager.stopGyroUpdates()

        // 确保停止前已经排队的回调执行完，再让调用方关闭文件句柄。
        let semaphore = DispatchSemaphore(value: 0)
        queue.addOperation { semaphore.signal() }
        semaphore.wait()
        timebase = nil
    }

    private func setRunning(_ value: Bool) {
        stateLock.lock()
        isRunning = value
        stateLock.unlock()
    }

    private var running: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return isRunning
    }

    // MARK: - Conversion

    private static func makeMotionSample(from motion: CMDeviceMotion, timebase: Timebase) -> MotionSample {
        MotionSample(
            t: max(0, motion.timestamp - timebase.uptimeStart),
            timestamp: motion.timestamp,
            qx: motion.attitude.quaternion.x,
            qy: motion.attitude.quaternion.y,
            qz: motion.attitude.quaternion.z,
            qw: motion.attitude.quaternion.w,
            roll: motion.attitude.roll,
            pitch: motion.attitude.pitch,
            yaw: motion.attitude.yaw,
            rotX: motion.rotationRate.x,
            rotY: motion.rotationRate.y,
            rotZ: motion.rotationRate.z,
            userAccX: motion.userAcceleration.x,
            userAccY: motion.userAcceleration.y,
            userAccZ: motion.userAcceleration.z,
            gravityX: motion.gravity.x,
            gravityY: motion.gravity.y,
            gravityZ: motion.gravity.z,
            magX: motion.magneticField.field.x,
            magY: motion.magneticField.field.y,
            magZ: motion.magneticField.field.z
        )
    }

    private func reportError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onError?(message)
        }
    }
}
