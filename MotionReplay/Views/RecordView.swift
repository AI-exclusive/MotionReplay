import SwiftUI
import UIKit
import CoreLocation

struct RecordView: View {
    @ObservedObject var controller: RecordingController
    @State private var sessionName = ""
    @Environment(\.openURL) private var openURL

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    permissionCard

                    if controller.isRecording {
                        recordingCard
                    } else {
                        startCard
                    }

                    if let error = controller.lastError, !error.isEmpty {
                        NoticeBanner(text: error, systemImage: "exclamationmark.triangle.fill", tint: .red)
                    }
                    if !controller.statusMessage.isEmpty {
                        NoticeBanner(text: controller.statusMessage, systemImage: "info.circle", tint: .blue)
                    }

                    liveStatsSection

                    if let location = controller.latestLocation {
                        latestLocationCard(location)
                    }

                    if let motion = controller.latestMotion {
                        latestMotionCard(motion)
                    }

                    NoticeBanner(
                        text: "录制期间可锁屏或切到后台，但请不要上滑结束 App。后台继续采集依赖定位后台会话；结束录制后系统状态栏的定位指示应消失。",
                        systemImage: "antenna.radiowaves.left.and.right",
                        tint: .secondary
                    )
                }
                .padding()
            }
            .navigationTitle("运动回放")
            .onAppear {
                controller.refreshPermissionStatus()
            }
        }
    }

    // MARK: - Cards

    private var permissionCard: some View {
        SectionCard("权限") {
            InfoRow(label: "系统定位服务", value: controller.locationServicesEnabled ? "已开启" : "已关闭")
            InfoRow(label: "定位权限", value: Format.locationAuth(controller.locationAuthStatus))
            HStack(spacing: 12) {
                Button {
                    controller.requestLocationPermission()
                } label: {
                    Label("请求定位权限", systemImage: "location")
                }
                .buttonStyle(.bordered)

                if controller.locationAuthStatus == .denied || controller.locationAuthStatus == .restricted {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Label("去设置", systemImage: "gearshape")
                    }
                    .buttonStyle(.bordered)
                }
            }
            Text("运动与健身权限（计步、设备运动）会在首次开始采集时由系统弹窗请求。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var startCard: some View {
        SectionCard("新会话") {
            TextField("会话名称（可选，例如：晚间跑步）", text: $sessionName)
                .textFieldStyle(.roundedBorder)
                .disabled(controller.isStarting)
            Button {
                controller.start(name: sessionName)
            } label: {
                HStack {
                    Image(systemName: "play.fill")
                    Text(controller.isStarting ? "正在创建…" : "开始录制")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(controller.isStarting)
            Text("开始后会记录定位、Device Motion、原始加速度计、原始陀螺仪和计步数据。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var recordingCard: some View {
        SectionCard("录制中") {
            HStack(spacing: 10) {
                Circle()
                    .fill(.red)
                    .frame(width: 12, height: 12)
                Text("正在录制")
                    .font(.headline)
                Spacer()
                Text(Format.duration(controller.elapsed))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
            }
            Button(role: .destructive) {
                controller.stop()
            } label: {
                HStack {
                    Image(systemName: "stop.fill")
                    Text("停止并保存")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text("停止后会关闭定位更新、写回元数据并保存到本机会话列表。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var liveStatsSection: some View {
        SectionCard("实时数据") {
            LazyVGrid(columns: columns, spacing: 12) {
                StatCard(title: "时长", value: Format.duration(controller.elapsed), systemImage: "clock")
                StatCard(title: "距离（近似）", value: Format.distance(controller.distanceMeters), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                StatCard(title: "步数", value: controller.steps > 0 ? Format.count(controller.steps) : "—", systemImage: "figure.walk")
                StatCard(title: "步频", value: Format.cadence(controller.cadence), systemImage: "metronome")
                StatCard(title: "定位点", value: Format.count(controller.counts.locations), systemImage: "location")
                StatCard(title: "Device Motion", value: Format.count(controller.counts.deviceMotion), subtitle: "姿态/加速度/旋转", systemImage: "gyroscope")
                StatCard(title: "原始加速度计", value: Format.count(controller.counts.accelerometer), systemImage: "waveform.path.ecg")
                StatCard(title: "原始陀螺仪", value: Format.count(controller.counts.gyroscope), systemImage: "rotate.3d")
                StatCard(title: "计步更新", value: Format.count(controller.counts.pedometer), systemImage: "shoeprints.fill")
            }
        }
    }

    private func latestLocationCard(_ sample: LocationSample) -> some View {
        SectionCard("最新定位") {
            InfoRow(label: "纬度, 经度", value: Format.coordinate(lat: sample.lat, lon: sample.lon))
            InfoRow(label: "海拔", value: String(format: "%.1f m", sample.altitude))
            InfoRow(label: "水平精度", value: String(format: "±%.1f m", sample.horizontalAccuracy))
            InfoRow(label: "速度", value: Format.speed(sample.speed))
            InfoRow(label: "航向", value: sample.course >= 0 ? String(format: "%.0f°", sample.course) : "—")
            InfoRow(label: "相对时间", value: String(format: "%.1f s", sample.t))
            if sample.isSimulatedBySoftware || sample.isProducedByAccessory {
                NoticeBanner(
                    text: sample.isSimulatedBySoftware
                        ? "当前定位带有 isSimulatedBySoftware 标记：系统正在使用软件模拟位置。"
                        : "当前定位来自外部配件（isProducedByAccessory）。",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
        }
    }

    private func latestMotionCard(_ sample: MotionSample) -> some View {
        SectionCard("最新运动传感器") {
            InfoRow(label: "用户加速度 (g)", value: String(format: "%.3f, %.3f, %.3f", sample.userAccX, sample.userAccY, sample.userAccZ))
            InfoRow(label: "旋转速率 (rad/s)", value: String(format: "%.3f, %.3f, %.3f", sample.rotX, sample.rotY, sample.rotZ))
            InfoRow(label: "姿态 roll/pitch/yaw (°)", value: String(
                format: "%.1f / %.1f / %.1f",
                sample.roll * 180 / .pi,
                sample.pitch * 180 / .pi,
                sample.yaw * 180 / .pi
            ))
            InfoRow(label: "重力 (g)", value: String(format: "%.2f, %.2f, %.2f", sample.gravityX, sample.gravityY, sample.gravityZ))
        }
    }
}
