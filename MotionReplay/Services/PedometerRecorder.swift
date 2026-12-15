import Foundation
import CoreMotion

/// CMPedometer 录制封装：步数、距离、当前配速/平均配速、步频、楼层。
final class PedometerRecorder {
    private let pedometer = CMPedometer()
    private let lock = NSLock()
    private var timebase: Timebase?
    private var running = false

    var onSample: ((PedometerSample) -> Void)?
    var onError: ((String) -> Void)?

    var isStepCountingAvailable: Bool {
        CMPedometer.isStepCountingAvailable()
    }

    func start(timebase: Timebase) {
        self.timebase = timebase
        setRunning(true)
        guard CMPedometer.isStepCountingAvailable() else { return }

        pedometer.startUpdates(from: timebase.wallStart) { [weak self] data, error in
            guard let self else { return }
            guard self.isRunning else { return }
            if let error {
                DispatchQueue.main.async { [weak self] in
                    self?.onError?("计步器：\(error.localizedDescription)")
                }
                return
            }
            guard let data, let timebase = self.timebase else { return }
            let sample = PedometerSample(
                t: max(0, ProcessInfo.processInfo.systemUptime - timebase.uptimeStart),
                startWall: data.startDate.timeIntervalSince1970,
                endWall: data.endDate.timeIntervalSince1970,
                steps: data.numberOfSteps.intValue,
                distance: data.distance?.doubleValue,
                currentPace: data.currentPace?.doubleValue,
                averageActivePace: data.averageActivePace?.doubleValue,
                currentCadence: data.currentCadence?.doubleValue,
                floorsAscended: data.floorsAscended?.intValue,
                floorsDescended: data.floorsDescended?.intValue
            )
            self.onSample?(sample)
        }
    }

    func stop() {
        setRunning(false)
        pedometer.stopUpdates()
    }

    private func setRunning(_ value: Bool) {
        lock.lock()
        running = value
        lock.unlock()
    }

    private var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }
}
