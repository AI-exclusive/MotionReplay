import Foundation
import CoreLocation

struct AnalysisSummary {
    let duration: Double
    let distanceMeters: Double
    let averageSpeedMPS: Double
    let maxSpeedMPS: Double
    let averagePaceSecondsPerKM: Double?
    let elevationGain: Double
    let elevationLoss: Double
    let steps: Int
    let averageCadence: Double?
    let maxCadence: Double?
    let locationCount: Int
    let motionCount: Int
    let accelerometerCount: Int
    let gyroscopeCount: Int
    let pedometerCount: Int
    let simulatedLocationCount: Int
    let accessoryLocationCount: Int
    let rollMinDeg: Double?
    let rollMaxDeg: Double?
    let pitchMinDeg: Double?
    let pitchMaxDeg: Double?
    let yawMinDeg: Double?
    let yawMaxDeg: Double?
    let startWall: Date
    let endWall: Date
}

enum AnalysisEngine {
    static func summary(for session: LoadedSession) -> AnalysisSummary {
        let locations = session.locations
        let duration = session.duration

        // 距离：按相邻有效定位点的球面距离累加。
        var distance = 0.0
        var segmentSpeeds: [Double] = []
        if locations.count >= 2 {
            for index in 1..<locations.count {
                let a = locations[index - 1]
                let b = locations[index]
                let segmentDistance = distanceBetween(a, b)
                if segmentDistance.isFinite && segmentDistance >= 0 && segmentDistance < 5000 {
                    distance += segmentDistance
                }
                let dt = b.t - a.t
                if dt > 0 && segmentDistance.isFinite && segmentDistance >= 0 {
                    segmentSpeeds.append(segmentDistance / dt)
                }
            }
        }

        let reportedSpeeds = locations
            .map { $0.speed }
            .filter { $0.isFinite && $0 >= 0 }
        let maxSpeed = reportedSpeeds.max() ?? segmentSpeeds.max() ?? 0
        let averageSpeed = duration > 0 ? distance / duration : 0
        let pace = distance > 1 ? duration / (distance / 1000.0) : nil

        // 海拔：只统计垂直精度有效的点。
        var gain = 0.0
        var loss = 0.0
        if locations.count >= 2 {
            for index in 1..<locations.count {
                let a = locations[index - 1]
                let b = locations[index]
                guard a.verticalAccuracy >= 0, b.verticalAccuracy >= 0 else { continue }
                let delta = b.altitude - a.altitude
                if delta > 0 { gain += delta } else { loss += -delta }
            }
        }

        let cadenceValues = session.pedometer
            .compactMap { $0.currentCadence }
            .filter { $0.isFinite && $0 > 0 }
        let averageCadence: Double?
        if !cadenceValues.isEmpty {
            averageCadence = cadenceValues.reduce(0, +) / Double(cadenceValues.count)
        } else if duration > 0, let lastSteps = session.pedometer.last?.steps, lastSteps > 0 {
            averageCadence = Double(lastSteps) / duration * 60.0
        } else {
            averageCadence = nil
        }

        let motion = session.deviceMotion
        let roll = motion.map { $0.roll * 180 / .pi }
        let pitch = motion.map { $0.pitch * 180 / .pi }
        let yaw = motion.map { $0.yaw * 180 / .pi }

        let startWall = session.metadata.wallStart
        let endWall = session.metadata.wallEnd ?? startWall.addingTimeInterval(duration)

        return AnalysisSummary(
            duration: duration,
            distanceMeters: distance,
            averageSpeedMPS: averageSpeed,
            maxSpeedMPS: maxSpeed,
            averagePaceSecondsPerKM: pace,
            elevationGain: gain,
            elevationLoss: loss,
            steps: session.pedometer.last?.steps ?? 0,
            averageCadence: averageCadence,
            maxCadence: cadenceValues.max(),
            locationCount: session.locations.count,
            motionCount: session.deviceMotion.count,
            accelerometerCount: session.accelerometer.count,
            gyroscopeCount: session.gyroscope.count,
            pedometerCount: session.pedometer.count,
            simulatedLocationCount: session.locations.filter { $0.isSimulatedBySoftware }.count,
            accessoryLocationCount: session.locations.filter { $0.isProducedByAccessory }.count,
            rollMinDeg: roll.min(),
            rollMaxDeg: roll.max(),
            pitchMinDeg: pitch.min(),
            pitchMaxDeg: pitch.max(),
            yawMinDeg: yaw.min(),
            yawMaxDeg: yaw.max(),
            startWall: startWall,
            endWall: endWall
        )
    }

    static func interpolatedLocation(in session: LoadedSession, at time: Double) -> InterpolatedLocation? {
        let locations = session.locations
        guard let first = locations.first else { return nil }
        if time <= first.t {
            return InterpolatedLocation(t: first.t, lat: first.lat, lon: first.lon, altitude: first.altitude, speed: first.speed)
        }
        guard let last = locations.last else { return nil }
        if time >= last.t {
            return InterpolatedLocation(t: last.t, lat: last.lat, lon: last.lon, altitude: last.altitude, speed: last.speed)
        }

        var low = 0
        var high = locations.count - 1
        while low + 1 < high {
            let mid = (low + high) / 2
            if locations[mid].t <= time {
                low = mid
            } else {
                high = mid
            }
        }
        let a = locations[low]
        let b = locations[high]
        let span = b.t - a.t
        let fraction = span > 0 ? min(max((time - a.t) / span, 0), 1) : 0
        return InterpolatedLocation(
            t: time,
            lat: a.lat + (b.lat - a.lat) * fraction,
            lon: a.lon + (b.lon - a.lon) * fraction,
            altitude: a.altitude + (b.altitude - a.altitude) * fraction,
            speed: a.speed + (b.speed - a.speed) * fraction
        )
    }

    static func nearestMotion(in session: LoadedSession, at time: Double) -> MotionSample? {
        let samples = session.deviceMotion
        guard !samples.isEmpty else { return nil }
        if time <= samples[0].t { return samples[0] }
        if let last = samples.last, time >= last.t { return last }

        var low = 0
        var high = samples.count - 1
        while low + 1 < high {
            let mid = (low + high) / 2
            if samples[mid].t <= time {
                low = mid
            } else {
                high = mid
            }
        }
        let before = samples[low]
        let after = samples[high]
        return abs(time - before.t) <= abs(after.t - time) ? before : after
    }

    private static func distanceBetween(_ a: LocationSample, _ b: LocationSample) -> Double {
        let locationA = CLLocation(latitude: a.lat, longitude: a.lon)
        let locationB = CLLocation(latitude: b.lat, longitude: b.lon)
        return locationA.distance(from: locationB)
    }

}
