import SwiftUI

struct AnalysisView: View {
    let summary: AnalysisSummary

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("概览") {
                    LazyVGrid(columns: columns, spacing: 12) {
                        StatCard(title: "时长", value: Format.duration(summary.duration), systemImage: "clock")
                        StatCard(title: "距离", value: Format.distance(summary.distanceMeters), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        StatCard(title: "平均速度", value: Format.speed(summary.averageSpeedMPS), systemImage: "speedometer")
                        StatCard(title: "最大速度", value: Format.speed(summary.maxSpeedMPS), systemImage: "bolt.fill")
                        StatCard(title: "平均配速", value: Format.pace(summary.averagePaceSecondsPerKM), systemImage: "timer")
                        StatCard(title: "步数", value: summary.steps > 0 ? Format.count(summary.steps) : "—", systemImage: "figure.walk")
                        StatCard(title: "平均步频", value: Format.cadence(summary.averageCadence), systemImage: "metronome")
                        StatCard(title: "最大步频", value: Format.cadence(summary.maxCadence), systemImage: "waveform")
                    }
                }

                SectionCard("海拔与姿态") {
                    InfoRow(label: "累计爬升", value: String(format: "%.1f m", summary.elevationGain))
                    InfoRow(label: "累计下降", value: String(format: "%.1f m", summary.elevationLoss))
                    if let min = summary.rollMinDeg, let max = summary.rollMaxDeg {
                        InfoRow(label: "Roll 范围", value: String(format: "%.1f° ~ %.1f°", min, max))
                    }
                    if let min = summary.pitchMinDeg, let max = summary.pitchMaxDeg {
                        InfoRow(label: "Pitch 范围", value: String(format: "%.1f° ~ %.1f°", min, max))
                    }
                    if let min = summary.yawMinDeg, let max = summary.yawMaxDeg {
                        InfoRow(label: "Yaw 范围", value: String(format: "%.1f° ~ %.1f°", min, max))
                    }
                    Text("姿态范围来自 Device Motion 的姿态角；Yaw 使用 xArbitraryZVertical 参考系，未做磁北校准。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                SectionCard("数据覆盖") {
                    InfoRow(label: "GPS 定位点", value: Format.count(summary.locationCount))
                    InfoRow(label: "Device Motion 样本", value: Format.count(summary.motionCount))
                    InfoRow(label: "原始加速度计样本", value: Format.count(summary.accelerometerCount))
                    InfoRow(label: "原始陀螺仪样本", value: Format.count(summary.gyroscopeCount))
                    InfoRow(label: "计步更新样本", value: Format.count(summary.pedometerCount))
                    InfoRow(label: "带 isSimulatedBySoftware 的定位点", value: Format.count(summary.simulatedLocationCount))
                    InfoRow(label: "来自外部配件的定位点", value: Format.count(summary.accessoryLocationCount))
                    Divider()
                    InfoRow(label: "开始时间", value: Format.dateTime(summary.startWall))
                    InfoRow(label: "结束时间", value: Format.dateTime(summary.endWall))
                }

                NoticeBanner(
                    text: "距离按相邻定位点的球面距离累计，未做卡尔曼滤波或轨迹纠偏；海拔变化受 GPS 垂直精度影响，仅作参考。",
                    systemImage: "exclamationmark.circle",
                    tint: .orange
                )
            }
            .padding()
        }
    }
}
