import SwiftUI
import MapKit
import CoreLocation

struct ReplayView: View {
    @StateObject private var model: ReplayModel

    init(session: LoadedSession) {
        _model = StateObject(wrappedValue: ReplayModel(session: session))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                MapReplayView(
                    coordinates: model.trackCoordinates,
                    current: model.currentLocation?.coordinate
                )
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                playbackCard
                currentDataCard

                NoticeBanner(
                    text: "此回放只在本 App 内进行，不会改变系统定位。若要让 Apple 地图/高德/百度跟随，请使用「导出」页生成回放包，在 Mac 上用 Xcode 27 的 devicectl 执行整机定位模拟。",
                    systemImage: "info.circle",
                    tint: .blue
                )
            }
            .padding()
        }
        .onDisappear {
            model.pause()
        }
    }

    private var playbackCard: some View {
        SectionCard("回放控制") {
            HStack {
                Text(Format.duration(model.currentTime))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Spacer()
                Text(Format.duration(model.duration))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: Binding(
                    get: { model.currentTime },
                    set: { model.seek(to: $0) }
                ),
                in: 0...max(model.duration, 0.01)
            )

            HStack(spacing: 12) {
                Button {
                    model.toggle()
                } label: {
                    Label(model.isPlaying ? "暂停" : "播放", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    model.pause()
                    model.seek(to: 0)
                } label: {
                    Label("回到起点", systemImage: "backward.end.fill")
                }
                .buttonStyle(.bordered)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("播放倍速")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("播放倍速", selection: Binding(
                    get: { model.playbackRate },
                    set: { model.setRate($0) }
                )) {
                    ForEach([0.5, 1.0, 2.0, 4.0], id: \.self) { rate in
                        Text(String(format: "%.1f×", rate)).tag(rate)
                    }
                }
                .pickerStyle(.segmented)
            }

            if model.session.locations.isEmpty {
                Text("此会话没有定位点，地图上不会显示轨迹。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if model.session.deviceMotion.isEmpty {
                Text("此会话没有 Device Motion 数据，传感器读数会显示为空。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var currentDataCard: some View {
        SectionCard("当前时刻") {
            if let location = model.currentLocation {
                InfoRow(label: "纬度, 经度", value: Format.coordinate(lat: location.lat, lon: location.lon))
                InfoRow(label: "海拔", value: String(format: "%.1f m", location.altitude))
                InfoRow(label: "速度（插值）", value: Format.speed(location.speed))
            } else {
                Text("当前时间没有定位数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            if let motion = model.currentMotion {
                InfoRow(label: "用户加速度 (g)", value: String(format: "%.3f, %.3f, %.3f", motion.userAccX, motion.userAccY, motion.userAccZ))
                InfoRow(label: "旋转速率 (rad/s)", value: String(format: "%.3f, %.3f, %.3f", motion.rotX, motion.rotY, motion.rotZ))
                InfoRow(label: "姿态 roll/pitch/yaw (°)", value: String(
                    format: "%.1f / %.1f / %.1f",
                    motion.roll * 180 / .pi,
                    motion.pitch * 180 / .pi,
                    motion.yaw * 180 / .pi
                ))
                InfoRow(label: "重力 (g)", value: String(format: "%.2f, %.2f, %.2f", motion.gravityX, motion.gravityY, motion.gravityZ))
            } else {
                Text("当前时间没有 Device Motion 数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct MapReplayView: View {
    let coordinates: [CLLocationCoordinate2D]
    let current: CLLocationCoordinate2D?
    @State private var camera: MapCameraPosition

    init(coordinates: [CLLocationCoordinate2D], current: CLLocationCoordinate2D?) {
        self.coordinates = coordinates
        self.current = current
        _camera = State(initialValue: .region(Self.region(for: coordinates)))
    }

    var body: some View {
        Map(position: $camera) {
            if coordinates.count >= 2 {
                MapPolyline(coordinates: coordinates)
                    .stroke(
                        Color.accentColor,
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    )
            }
            if let current {
                Annotation("当前位置", coordinate: current) {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: 24, height: 24)
                            .shadow(radius: 2)
                        Circle()
                            .fill(Color.red)
                            .frame(width: 14, height: 14)
                    }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                camera = .region(Self.region(for: coordinates))
            } label: {
                Image(systemName: "scope")
                    .font(.headline)
                    .padding(10)
                    .background(.regularMaterial, in: Circle())
            }
            .padding(12)
            .accessibilityLabel("回到整条轨迹")
        }
        .overlay(alignment: .topLeading) {
            if coordinates.isEmpty {
                Text("无定位轨迹")
                    .font(.footnote)
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding(10)
            }
        }
    }

    static func region(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 35.0, longitude: 105.0),
                span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 40)
            )
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let latDelta = max((maxLat - minLat) * 1.4, 0.002)
        let lonDelta = max((maxLon - minLon) * 1.4, 0.002)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: min(latDelta, 180),
                longitudeDelta: min(lonDelta, 360)
            )
        )
    }
}
