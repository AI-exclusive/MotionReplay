import Foundation
import HealthKit
import CoreLocation

enum HealthWorkoutKind: String, CaseIterable, Identifiable {
    case running
    case walking
    case cycling

    var id: String { rawValue }

    var title: String {
        switch self {
        case .running: return "跑步"
        case .walking: return "步行"
        case .cycling: return "骑行"
        }
    }

    var activityType: HKWorkoutActivityType {
        switch self {
        case .running: return .running
        case .walking: return .walking
        case .cycling: return .cycling
        }
    }

    var distanceTypeIdentifier: HKQuantityTypeIdentifier {
        switch self {
        case .cycling: return .distanceCycling
        case .running, .walking: return .distanceWalkingRunning
        }
    }
}

struct HealthExportResult {
    let kind: HealthWorkoutKind
    let duration: TimeInterval
    let distanceMeters: Double
    let steps: Int
    let activeEnergyKcal: Double?
    let flightsAscended: Int
    let routePointCount: Int
    let wroteRoute: Bool
    let warnings: [String]
}

enum HealthKitExportError: LocalizedError {
    case unavailable
    case notAuthorized
    case noDuration
    case workoutSaveFailed(String)
    case noWorkout

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "此设备不支持 Apple 健康（HealthKit 不可用）。"
        case .notAuthorized:
            return "未获得写入 Apple 健康的权限。请到 设置 → 健康 → 数据访问与设备 → 运动回放 中开启写入权限后重试。"
        case .noDuration:
            return "会话时长为 0，无法写入训练记录。"
        case .workoutSaveFailed(let message):
            return "写入训练记录失败：\(message)"
        case .noWorkout:
            return "健康数据保存完成，但未返回训练记录。"
        }
    }
}

/// 把一条已录制的会话写入 Apple 健康：训练记录 + GPS 路线 + 步数/距离/活动能量/爬楼。
/// 注意：
/// - 这是把历史录制数据导出成一次训练，不是实时伪造 Core Motion。
/// - 活动能量是按体重与距离/时间做的估算（非实测），写入的样本来源会显示「运动回放」。
/// - 反复写入会产生多条记录；可在健康 App 中按来源删除。
final class HealthKitExporter {
    private static let store = HKHealthStore()

    static func export(
        session: LoadedSession,
        kind: HealthWorkoutKind,
        weightKg: Double?,
        completion: @escaping (Result<HealthExportResult, Error>) -> Void
    ) {
        guard HKHealthStore.isHealthDataAvailable() else {
            completion(.failure(HealthKitExportError.unavailable))
            return
        }
        let duration = session.duration
        guard duration > 0 else {
            completion(.failure(HealthKitExportError.noDuration))
            return
        }

        var typesToShare: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute()
        ]
        if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
            typesToShare.insert(stepType)
        }
        if let distanceType = HKObjectType.quantityType(forIdentifier: kind.distanceTypeIdentifier) {
            typesToShare.insert(distanceType)
        }
        if let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
            typesToShare.insert(energyType)
        }
        if let flightsType = HKObjectType.quantityType(forIdentifier: .flightsClimbed) {
            typesToShare.insert(flightsType)
        }

        store.requestAuthorization(toShare: typesToShare, read: []) { success, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard success else {
                completion(.failure(HealthKitExportError.notAuthorized))
                return
            }
            performExport(session: session, kind: kind, weightKg: weightKg, completion: completion)
        }
    }

    // MARK: - Perform export

    private static func performExport(
        session: LoadedSession,
        kind: HealthWorkoutKind,
        weightKg: Double?,
        completion: @escaping (Result<HealthExportResult, Error>) -> Void
    ) {
        let startDate = session.metadata.wallStart
        let duration = session.duration
        let endDate = session.metadata.wallEnd ?? startDate.addingTimeInterval(duration)
        let summary = AnalysisEngine.summary(for: session)

        var warnings: [String] = []
        var samples: [HKQuantitySample] = []

        // 1. Steps
        if let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) {
            var stepSamples = makePedometerSamples(
                session: session,
                type: stepType,
                value: { Double($0.steps) },
                startDate: startDate,
                endDate: endDate
            )
            if stepSamples.isEmpty && summary.steps > 0 {
                let quantity = HKQuantity(unit: .count(), doubleValue: Double(summary.steps))
                stepSamples = [HKQuantitySample(type: stepType, quantity: quantity, start: startDate, end: endDate)]
            }
            samples.append(contentsOf: stepSamples)
        }

        // 2. Distance
        let distanceType = HKObjectType.quantityType(forIdentifier: kind.distanceTypeIdentifier)
        if let distanceType {
            var distanceSamples = makeDistanceSamples(
                session: session,
                type: distanceType,
                startDate: startDate,
                endDate: endDate
            )
            if distanceSamples.isEmpty && summary.distanceMeters > 0.1 {
                let quantity = HKQuantity(unit: .meter(), doubleValue: summary.distanceMeters)
                distanceSamples = [HKQuantitySample(type: distanceType, quantity: quantity, start: startDate, end: endDate)]
            }
            samples.append(contentsOf: distanceSamples)
        }

        // 3. Flights climbed
        var floorsAscended = 0
        if let flightsType = HKObjectType.quantityType(forIdentifier: .flightsClimbed) {
            let result = makeFlightSamples(session: session, type: flightsType, startDate: startDate, endDate: endDate)
            samples.append(contentsOf: result.samples)
            floorsAscended = result.total
        }

        // 4. Estimated active energy
        let estimatedKcal = estimateActiveEnergyKcal(
            kind: kind,
            distanceMeters: summary.distanceMeters,
            duration: duration,
            weightKg: weightKg
        )
        var totalEnergy: HKQuantity?
        if let kcal = estimatedKcal, kcal > 0,
           let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
            let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: kcal)
            totalEnergy = quantity
            samples.append(HKQuantitySample(type: energyType, quantity: quantity, start: startDate, end: endDate))
        } else if weightKg == nil || (weightKg ?? 0) <= 0 {
            warnings.append("未填写有效体重，活动能量未写入。")
        }

        // 5. Workout
        var metadata: [String: Any] = [
            HKMetadataKeyIndoorWorkout: NSNumber(value: false),
            HKMetadataKeyExternalUUID: session.metadata.id.uuidString
        ]
        metadata["MotionReplaySessionName"] = session.metadata.name
        let totalDistance = summary.distanceMeters > 0
            ? HKQuantity(unit: .meter(), doubleValue: summary.distanceMeters)
            : nil
        let workout = HKWorkout(
            activityType: kind.activityType,
            start: startDate,
            end: endDate,
            duration: duration,
            totalEnergyBurned: totalEnergy,
            totalDistance: totalDistance,
            metadata: metadata
        )

        store.save(workout) { success, error in
            if let error {
                completion(.failure(HealthKitExportError.workoutSaveFailed(error.localizedDescription)))
                return
            }
            guard success else {
                completion(.failure(HealthKitExportError.workoutSaveFailed("系统未确认保存成功")))
                return
            }

            let saveSamples: () -> Void = {
                let continueWithRoute: () -> Void = {
                    saveWorkoutRoute(
                        session: session,
                        workout: workout,
                        startDate: startDate,
                        endDate: endDate,
                        resultBase: HealthExportResult(
                            kind: kind,
                            duration: duration,
                            distanceMeters: summary.distanceMeters,
                            steps: summary.steps,
                            activeEnergyKcal: estimatedKcal,
                            flightsAscended: floorsAscended,
                            routePointCount: 0,
                            wroteRoute: false,
                            warnings: warnings
                        ),
                        completion: completion
                    )
                }
                guard !samples.isEmpty else {
                    continueWithRoute()
                    return
                }
                store.save(samples as [HKSample]) { _, sampleError in
                    if let sampleError {
                        warnings.append("部分健康样本写入失败：\(sampleError.localizedDescription)")
                    }
                    continueWithRoute()
                }
            }

            saveSamples()
        }
    }

    // MARK: - Route

    private static func saveWorkoutRoute(
        session: LoadedSession,
        workout: HKWorkout,
        startDate: Date,
        endDate: Date,
        resultBase: HealthExportResult,
        completion: @escaping (Result<HealthExportResult, Error>) -> Void
    ) {
        let locations = makeRouteLocations(session: session, startDate: startDate, endDate: endDate)
        guard locations.count >= 2 else {
            let result = HealthExportResult(
                kind: resultBase.kind,
                duration: resultBase.duration,
                distanceMeters: resultBase.distanceMeters,
                steps: resultBase.steps,
                activeEnergyKcal: resultBase.activeEnergyKcal,
                flightsAscended: resultBase.flightsAscended,
                routePointCount: 0,
                wroteRoute: false,
                warnings: resultBase.warnings
            )
            completion(.success(result))
            return
        }

        let builder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        let chunkSize = 500

        func finishRoute() {
            builder.finishRoute(with: workout, metadata: nil) { route, error in
                var warnings = resultBase.warnings
                var wroteRoute = false
                if let error {
                    warnings.append("路线关联失败：\(error.localizedDescription)")
                } else {
                    wroteRoute = route != nil
                }
                let result = HealthExportResult(
                    kind: resultBase.kind,
                    duration: resultBase.duration,
                    distanceMeters: resultBase.distanceMeters,
                    steps: resultBase.steps,
                    activeEnergyKcal: resultBase.activeEnergyKcal,
                    flightsAscended: resultBase.flightsAscended,
                    routePointCount: locations.count,
                    wroteRoute: wroteRoute,
                    warnings: warnings
                )
                completion(.success(result))
            }
        }

        func insertChunk(_ index: Int) {
            let start = index * chunkSize
            if start >= locations.count {
                finishRoute()
                return
            }
            let end = min(start + chunkSize, locations.count)
            let chunk = Array(locations[start..<end])
            builder.insertRouteData(chunk) { success, error in
                if let error {
                    var warnings = resultBase.warnings
                    warnings.append("路线点写入失败：\(error.localizedDescription)")
                    let result = HealthExportResult(
                        kind: resultBase.kind,
                        duration: resultBase.duration,
                        distanceMeters: resultBase.distanceMeters,
                        steps: resultBase.steps,
                        activeEnergyKcal: resultBase.activeEnergyKcal,
                        flightsAscended: resultBase.flightsAscended,
                        routePointCount: locations.count,
                        wroteRoute: false,
                        warnings: warnings
                    )
                    completion(.success(result))
                    return
                }
                insertChunk(index + 1)
            }
        }

        insertChunk(0)
    }

    private static func makeRouteLocations(session: LoadedSession, startDate: Date, endDate: Date) -> [CLLocation] {
        var result: [CLLocation] = []
        result.reserveCapacity(session.locations.count)
        for sample in session.locations {
            guard sample.horizontalAccuracy >= 0 else { continue }
            let date = startDate.addingTimeInterval(sample.t)
            guard date >= startDate, date <= endDate else { continue }
            let location = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: sample.lat, longitude: sample.lon),
                altitude: sample.altitude,
                horizontalAccuracy: max(sample.horizontalAccuracy, 0),
                verticalAccuracy: sample.verticalAccuracy >= 0 ? sample.verticalAccuracy : 0,
                course: sample.course >= 0 ? sample.course : -1,
                speed: sample.speed >= 0 ? sample.speed : -1,
                timestamp: date
            )
            result.append(location)
        }
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    // MARK: - Samples

    private static func makePedometerSamples(
        session: LoadedSession,
        type: HKQuantityType,
        value: (PedometerSample) -> Double,
        startDate: Date,
        endDate: Date
    ) -> [HKQuantitySample] {
        let sorted = session.pedometer.sorted { $0.t < $1.t }
        guard !sorted.isEmpty else { return [] }
        var result: [HKQuantitySample] = []
        var previousValue = 0.0
        var previousDate = startDate
        for sample in sorted {
            let current = max(0, value(sample))
            let delta = max(0, current - previousValue)
            let date = min(max(startDate.addingTimeInterval(sample.t), startDate), endDate)
            if delta > 0, date > previousDate {
                let quantity = HKQuantity(unit: .count(), doubleValue: delta)
                result.append(HKQuantitySample(type: type, quantity: quantity, start: previousDate, end: date))
                previousValue = current
                previousDate = date
            }
        }
        return result
    }

    private static func makeFlightSamples(
        session: LoadedSession,
        type: HKQuantityType,
        startDate: Date,
        endDate: Date
    ) -> (samples: [HKQuantitySample], total: Int) {
        let sorted = session.pedometer.sorted { $0.t < $1.t }
        var result: [HKQuantitySample] = []
        var previousValue = 0
        var previousDate = startDate
        var total = 0
        for sample in sorted {
            guard let floors = sample.floorsAscended else { continue }
            let current = max(0, floors)
            let delta = max(0, current - previousValue)
            let date = min(max(startDate.addingTimeInterval(sample.t), startDate), endDate)
            if delta > 0, date > previousDate {
                let quantity = HKQuantity(unit: .count(), doubleValue: Double(delta))
                result.append(HKQuantitySample(type: type, quantity: quantity, start: previousDate, end: date))
                previousValue = current
                previousDate = date
                total += delta
            }
        }
        return (result, total)
    }

    private static func makeDistanceSamples(
        session: LoadedSession,
        type: HKQuantityType,
        startDate: Date,
        endDate: Date
    ) -> [HKQuantitySample] {
        let locations = session.locations
        guard locations.count >= 2 else { return [] }
        var result: [HKQuantitySample] = []
        for index in 1..<locations.count {
            let previous = locations[index - 1]
            let current = locations[index]
            guard previous.horizontalAccuracy >= 0, current.horizontalAccuracy >= 0 else { continue }
            let a = CLLocation(latitude: previous.lat, longitude: previous.lon)
            let b = CLLocation(latitude: current.lat, longitude: current.lon)
            let delta = a.distance(from: b)
            guard delta.isFinite, delta >= 0, delta < 200 else { continue }
            let start = startDate.addingTimeInterval(previous.t)
            let end = startDate.addingTimeInterval(current.t)
            guard end > start, end > startDate, start < endDate else { continue }
            let quantity = HKQuantity(unit: .meter(), doubleValue: delta)
            result.append(HKQuantitySample(type: type, quantity: quantity, start: max(start, startDate), end: min(end, endDate)))
        }
        return result
    }

    // MARK: - Energy estimate

    private static func estimateActiveEnergyKcal(
        kind: HealthWorkoutKind,
        distanceMeters: Double,
        duration: TimeInterval,
        weightKg: Double?
    ) -> Double? {
        guard let weightKg, weightKg.isFinite, weightKg > 0, duration > 0 else { return nil }
        let km = distanceMeters / 1000.0
        switch kind {
        case .running:
            guard km > 0 else { return nil }
            return weightKg * km * 1.036
        case .walking:
            guard km > 0 else { return nil }
            return weightKg * km * 0.53
        case .cycling:
            return weightKg * (duration / 3600.0) * 6.8
        }
    }
}
