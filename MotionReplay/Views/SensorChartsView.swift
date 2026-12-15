import SwiftUI
import Charts
import Foundation

struct ChartSample: Identifiable {
    let id = UUID()
    let t: Double
    let value: Double
    let series: String
}

enum ChartDataBuilder {
    static func acceleration(_ samples: [MotionSample]) -> [ChartSample] {
        downsample(
            samples,
            names: ["用户加速度 X", "用户加速度 Y", "用户加速度 Z"],
            t: { $0.t },
            values: { ($0.userAccX, $0.userAccY, $0.userAccZ) }
        )
    }

    static func rotationRate(_ samples: [MotionSample]) -> [ChartSample] {
        downsample(
            samples,
            names: ["旋转 X", "旋转 Y", "旋转 Z"],
            t: { $0.t },
            values: { ($0.rotX, $0.rotY, $0.rotZ) }
        )
    }

    static func attitude(_ samples: [MotionSample]) -> [ChartSample] {
        downsample(
            samples,
            names: ["Roll", "Pitch", "Yaw"],
            t: { $0.t },
            values: {
                ($0.roll * 180 / .pi, $0.pitch * 180 / .pi, $0.yaw * 180 / .pi)
            }
        )
    }

    static func rawIMU(_ samples: [RawIMUSample]) -> [ChartSample] {
        downsample(
            samples,
            names: ["X", "Y", "Z"],
            t: { $0.t },
            values: { ($0.x, $0.y, $0.z) }
        )
    }

    static func speed(_ samples: [LocationSample]) -> [ChartSample] {
        let valid = samples.filter { $0.speed.isFinite && $0.speed >= 0 }
        let step = max(1, valid.count / 500)
        var result: [ChartSample] = []
        var index = 0
        while index < valid.count {
            let sample = valid[index]
            result.append(ChartSample(t: sample.t, value: sample.speed, series: "速度"))
            index += step
        }
        if let last = valid.last, (valid.count - 1) % step != 0 {
            result.append(ChartSample(t: last.t, value: last.speed, series: "速度"))
        }
        return result
    }

    private static func downsample<T>(
        _ items: [T],
        names: [String],
        t: (T) -> Double,
        values: (T) -> (Double, Double, Double),
        maxPerSeries: Int = 400
    ) -> [ChartSample] {
        guard !items.isEmpty, names.count == 3 else { return [] }
        let step = max(1, items.count / maxPerSeries)
        var result: [ChartSample] = []
        func append(_ item: T) {
            let triple = values(item)
            let time = t(item)
            result.append(ChartSample(t: time, value: triple.0, series: names[0]))
            result.append(ChartSample(t: time, value: triple.1, series: names[1]))
            result.append(ChartSample(t: time, value: triple.2, series: names[2]))
        }
        var index = 0
        while index < items.count {
            append(items[index])
            index += step
        }
        if let last = items.last, (items.count - 1) % step != 0 {
            append(last)
        }
        return result
    }
}

struct SensorChartsView: View {
    let session: LoadedSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if session.deviceMotion.isEmpty
                    && session.accelerometer.isEmpty
                    && session.gyroscope.isEmpty
                    && session.locations.isEmpty {
                    ContentUnavailableView(
                        "没有可绘制的数据",
                        systemImage: "chart.xyaxis.line",
                        description: Text("此会话没有定位或运动传感器样本。")
                    )
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    if !session.deviceMotion.isEmpty {
                        chartCard(
                            title: "用户加速度（g）",
                            points: ChartDataBuilder.acceleration(session.deviceMotion)
                        )
                        chartCard(
                            title: "旋转速率（rad/s）",
                            points: ChartDataBuilder.rotationRate(session.deviceMotion)
                        )
                        chartCard(
                            title: "姿态（度）",
                            points: ChartDataBuilder.attitude(session.deviceMotion)
                        )
                    }
                    if !session.accelerometer.isEmpty {
                        chartCard(
                            title: "原始加速度计（g）",
                            points: ChartDataBuilder.rawIMU(session.accelerometer)
                        )
                    }
                    if !session.gyroscope.isEmpty {
                        chartCard(
                            title: "原始陀螺仪（rad/s）",
                            points: ChartDataBuilder.rawIMU(session.gyroscope)
                        )
                    }
                    if !session.locations.isEmpty {
                        chartCard(
                            title: "定位速度（m/s）",
                            points: ChartDataBuilder.speed(session.locations)
                        )
                    }
                }
            }
            .padding()
        }
    }

    private func chartCard(title: String, points: [ChartSample]) -> some View {
        SectionCard(title) {
            if points.isEmpty {
                Text("没有数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(points) { point in
                        LineMark(
                            x: .value("时间 (s)", point.t),
                            y: .value("值", point.value)
                        )
                        .foregroundStyle(by: .value("序列", point.series))
                        .interpolationMethod(.linear)
                    }
                }
                .chartLegend(position: .bottom)
                .frame(height: 220)
            }
        }
    }
}
