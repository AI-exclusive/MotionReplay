import SwiftUI

struct ExportView: View {
    let session: LoadedSession

    @State private var clipEnabled = false
    @State private var rangeStart: Double = 0
    @State private var rangeEnd: Double = 0
    @State private var exportFiles: [ExportFile] = []
    @State private var errorMessage: String?
    @State private var isExporting = false
    @State private var healthKind: HealthWorkoutKind = .running
    @State private var healthWeightText = "65"
    @State private var healthMessage: String?
    @State private var healthError: String?
    @State private var isWritingHealth = false

    init(session: LoadedSession) {
        self.session = session
        let initialDuration = max(session.duration, 0.1)
        _rangeStart = State(initialValue: 0)
        _rangeEnd = State(initialValue: initialDuration)
    }

    private var duration: Double {
        max(session.duration, 0.1)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("当前会话") {
                    InfoRow(label: "名称", value: session.metadata.name)
                    InfoRow(label: "时长", value: Format.duration(session.duration))
                    InfoRow(label: "定位点", value: Format.count(session.locations.count))
                    InfoRow(label: "Device Motion", value: Format.count(session.deviceMotion.count))
                    InfoRow(label: "加速度计 / 陀螺仪", value: "\(Format.count(session.accelerometer.count)) / \(Format.count(session.gyroscope.count))")
                    InfoRow(label: "计步样本", value: Format.count(session.pedometer.count))
                }

                SectionCard("写入 Apple 健康") {
                    Text("把这次会话写入 Apple 健康，生成一次训练记录 + GPS 路线 + 步数 + 距离 + 活动能量估算 + 爬楼。只保存在本机健康数据库，来源会显示「运动回放」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Picker("运动类型", selection: $healthKind) {
                        ForEach(HealthWorkoutKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: healthKind) { _, _ in
                        healthMessage = nil
                        healthError = nil
                    }

                    HStack {
                        Text("体重（kg，用于估算活动能量）")
                            .font(.subheadline)
                        Spacer()
                        TextField("可选", text: $healthWeightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        writeToHealth()
                    } label: {
                        HStack {
                            Image(systemName: "heart.text.square")
                            Text(isWritingHealth ? "正在写入 Apple 健康…" : "写入 Apple 健康")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isWritingHealth)

                    if let healthMessage {
                        NoticeBanner(
                            text: healthMessage,
                            systemImage: "checkmark.circle.fill",
                            tint: .green
                        )
                    }
                    if let healthError {
                        NoticeBanner(
                            text: healthError,
                            systemImage: "exclamationmark.triangle.fill",
                            tint: .red
                        )
                    }
                    Text("提示：活动能量是按体重与距离/时间做的估算，不是实测；多次写入会产生多条记录。删除：健康 App → 右上角头像 → 隐私与访问权限 → 数据 → 运动回放。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SectionCard("时间段选择") {
                    Toggle("只导出所选时间段", isOn: $clipEnabled)
                        .onChange(of: clipEnabled) { _, _ in
                            exportFiles = []
                        }

                    if clipEnabled {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("开始：\(Format.duration(rangeStart))")
                                Spacer()
                                Text("结束：\(Format.duration(rangeEnd))")
                            }
                            .font(.subheadline)
                            .monospacedDigit()

                            Slider(value: $rangeStart, in: 0...duration)
                                .onChange(of: rangeStart) { _, newValue in
                                    if newValue > rangeEnd {
                                        rangeEnd = newValue
                                    }
                                    exportFiles = []
                                }
                            Slider(value: $rangeEnd, in: 0...duration)
                                .onChange(of: rangeEnd) { _, newValue in
                                    if newValue < rangeStart {
                                        rangeStart = newValue
                                    }
                                    exportFiles = []
                                }

                            Text("导出片段会把时间轴重基到 0 秒，并重新计算距离/计步基线；GPX 时间保持原来的绝对时间。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        generate()
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up.on.square")
                            Text(isExporting ? "正在生成…" : "生成导出文件")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isExporting)
                }

                if let errorMessage, !errorMessage.isEmpty {
                    NoticeBanner(
                        text: errorMessage,
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .red
                    )
                }

                if !exportFiles.isEmpty {
                    SectionCard("已生成文件") {
                        Text("点击右侧分享按钮，通过系统分享面板保存到「文件」或发送到其他设备。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        VStack(spacing: 8) {
                            ForEach(exportFiles) { file in
                                ExportFileRow(file: file)
                                if file.id != exportFiles.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }

                SectionCard("生成的文件") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("session.json — 完整会话数据（规范格式）")
                        Text("各数据流 CSV — locations / device_motion / accelerometer / gyroscope / pedometer")
                        Text("route.gpx — 标准 GPX 轨迹")
                        Text("reloc-route.gpx — 可分享到 Reloc 导入的轨迹（iPhone 本机模拟方案）")
                        Text("xcode-location.gpx — Xcode 位置模拟专用（仅 wpt 标签）")
                        Text("devicectl_route.json — Mac 端 devicectl 回放清单")
                        Text("README.txt — 导出包说明与 C 层步骤")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                SectionCard("C 层整机定位回放（需要 Mac + Xcode 27）") {
                    Text("""
                    整机定位模拟不在这个 App 内执行，必须由另一台安装 Xcode 27 的 Mac 通过 Apple 开发者调试通道操作：

                    1. iPhone 开启 设置 → 隐私与安全性 → 开发者模式，重启并解锁。
                    2. iPhone 与 Mac 用 USB 或同一 Wi-Fi 配对并信任（可在 Xcode 27 Device Hub 或终端完成）。
                    3. 把 devicectl_route.json 和工程里的 tools/replay_devicectl.swift 拷到 Mac。
                    4. 终端先看设备与演练：
                       xcrun devicectl list devices
                       swift tools/replay_devicectl.swift --device <UDID> --manifest devicectl_route.json --dry-run
                    5. 正式回放：
                       swift tools/replay_devicectl.swift --device <UDID> --manifest devicectl_route.json
                    6. 在 iPhone 上打开 Apple 地图 / 高德 / 百度地图观察位置移动。
                    7. 结束后恢复真实定位：
                       xcrun devicectl device simulate location clear --device <UDID>

                    也可以把 xcode-location.gpx 加进 Xcode 工程，用 Run scheme 或测试计划的位置模拟执行。官方模拟只改变定位，不会改变 Core Motion；目标 App 是否接受模拟位置、实际移动频率需真机验证。

                    没有 Mac 时的本机替代：在 iPhone 上另行安装开源 App Reloc（需自签，AGPL-3.0），把 reloc-route.gpx 分享给它导入，再在 Reloc 里开始路线模拟。Reloc 用虚拟外设方式让系统把坐标当作外设 GPS，不依赖 Mac；但它按 Reloc 的配速设置回放，不读取 GPX 时间戳，且需要开启开发者模式；详见 docs/USAGE.md。
                    """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
        }
    }

    private func generate() {
        errorMessage = nil
        isExporting = true
        defer { isExporting = false }
        do {
            let from: Double?
            let to: Double?
            if clipEnabled {
                let lower = min(rangeStart, rangeEnd)
                let upper = max(rangeStart, rangeEnd)
                guard upper - lower > 0.05 else {
                    errorMessage = "所选时间段太短，请拉出至少 0.1 秒的区间。"
                    return
                }
                from = lower
                to = upper
            } else {
                from = nil
                to = nil
            }
            exportFiles = try ExportService.exportAll(session: session, from: from, to: to)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func writeToHealth() {
        healthMessage = nil
        healthError = nil
        isWritingHealth = true
        let trimmedWeight = healthWeightText.trimmingCharacters(in: .whitespacesAndNewlines)
        let weight: Double?
        if trimmedWeight.isEmpty {
            weight = nil
        } else if let parsed = Double(trimmedWeight.replacingOccurrences(of: ",", with: ".")), parsed > 0 {
            weight = parsed
        } else {
            healthError = "体重格式不正确，请填数字（kg），或留空。"
            isWritingHealth = false
            return
        }
        HealthKitExporter.export(session: session, kind: healthKind, weightKg: weight) { result in
            DispatchQueue.main.async {
                self.isWritingHealth = false
                switch result {
                case .success(let value):
                    var parts: [String] = [
                        "已写入：\(value.kind.title) \(Format.duration(value.duration))",
                        "距离 \(Format.distance(value.distanceMeters))",
                        "步数 \(Format.count(value.steps))"
                    ]
                    if let kcal = value.activeEnergyKcal, kcal > 0 {
                        parts.append(String(format: "活动能量约 %.0f kcal（估算）", kcal))
                    } else {
                        parts.append("活动能量未写入")
                    }
                    if value.flightsAscended > 0 {
                        parts.append("爬楼 \(value.flightsAscended) 层")
                    }
                    if value.wroteRoute {
                        parts.append("GPS 路线 \(value.routePointCount) 点")
                    } else {
                        parts.append("GPS 路线未写入（\(value.routePointCount) 点）")
                    }
                    var message = parts.joined(separator: " · ")
                    if value.routePointCount == 0 {
                        message += "\n该会话没有足够的有效定位点，未生成路线。"
                    }
                    if !value.warnings.isEmpty {
                        message += "\n注意：" + value.warnings.joined(separator: "；")
                    }
                    self.healthMessage = message
                case .failure(let error):
                    self.healthError = error.localizedDescription
                }
            }
        }
    }
}

private struct ExportFileRow: View {
    let file: ExportFile

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.subheadline.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Format.bytes(file.size))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ShareLink(item: file.url) {
                Label("分享", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
    }

    private var iconName: String {
        if file.name.hasSuffix(".gpx") { return "map" }
        if file.name.hasSuffix(".json") { return "curlybraces" }
        if file.name.hasSuffix(".csv") { return "tablecells" }
        return "doc.text"
    }
}
