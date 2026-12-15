import Foundation
import Combine
import CoreLocation

/// 自有 App 内的回放控制器：按统一单调时间轴推进，驱动地图位置与传感器读数。
final class ReplayModel: ObservableObject {
    let session: LoadedSession
    let duration: Double
    let trackCoordinates: [CLLocationCoordinate2D]

    @Published var currentTime: Double = 0
    @Published var isPlaying = false
    @Published var playbackRate: Double = 1.0
    @Published private(set) var currentLocation: InterpolatedLocation?
    @Published private(set) var currentMotion: MotionSample?

    private var timer: Timer?
    private var lastTick: TimeInterval = 0

    init(session: LoadedSession) {
        self.session = session
        self.duration = max(session.duration, 0.01)
        let coordinates = session.locations.map {
            CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
        }
        self.trackCoordinates = Self.downsampled(coordinates, maxCount: 1500)
        updatePlaybackData()
    }

    deinit {
        timer?.invalidate()
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard !isPlaying else { return }
        if currentTime >= duration - 0.001 {
            currentTime = 0
            updatePlaybackData()
        }
        isPlaying = true
        lastTick = ProcessInfo.processInfo.systemUptime
        startTimer()
    }

    func pause() {
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    func seek(to time: Double) {
        currentTime = min(max(time, 0), duration)
        lastTick = ProcessInfo.processInfo.systemUptime
        updatePlaybackData()
    }

    func setRate(_ rate: Double) {
        playbackRate = rate
        lastTick = ProcessInfo.processInfo.systemUptime
    }

    private func startTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        guard isPlaying else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let delta = max(0, now - lastTick)
        lastTick = now
        let next = currentTime + delta * playbackRate
        if next >= duration {
            currentTime = duration
            updatePlaybackData()
            pause()
        } else {
            currentTime = next
            updatePlaybackData()
        }
    }

    private func updatePlaybackData() {
        currentLocation = AnalysisEngine.interpolatedLocation(in: session, at: currentTime)
        currentMotion = AnalysisEngine.nearestMotion(in: session, at: currentTime)
    }

    private static func downsampled(_ coordinates: [CLLocationCoordinate2D], maxCount: Int) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maxCount, maxCount > 2 else { return coordinates }
        let step = max(1, coordinates.count / maxCount)
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(maxCount + 1)
        var index = 0
        while index < coordinates.count {
            result.append(coordinates[index])
            index += step
        }
        if let last = coordinates.last {
            result.append(last)
        }
        return result
    }
}
