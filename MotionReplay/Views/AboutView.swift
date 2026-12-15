import SwiftUI

struct AboutView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionCard("这个 App 能做什么") {
                        Text("""
                        录制一段真实运动的 GPS 轨迹、设备运动（姿态/旋转速率/加速度）、原始加速度计、原始陀螺仪和计步数据；随后在 App 内按原始单调时间轴同步回放，查看地图轨迹、传感器曲线与配速/距离/步频/姿态分析。
                        """)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    SectionCard("分层与边界") {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("A 数据录制：Core Location + Core Motion", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("B 自有 App 内回放与分析：地图 + 曲线 + 统计", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("C 整机定位模拟：导出数据，由 Mac 端 Xcode 27 devicectl / Device Hub 执行", systemImage: "desktopcomputer")
                                .foregroundStyle(.orange)
                            Label("D 第三方 App 运动数据注入：非越狱不可行，未实现", systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                        }
                        .font(.subheadline)
                    }

                    SectionCard("C 层：整机定位回放的前提") {
                        Text("""
                        整机定位模拟只能通过 Apple 的开发者调试通道完成，不是 App 内 API，也不是越狱方案：

                        1. 一台安装 Xcode 27 的 Mac；
                        2. iPhone 与 Mac 用 USB 或同一 Wi-Fi 配对并信任；
                        3. iPhone 打开 设置 → 隐私与安全性 → 开发者模式；
                        4. 从「会话 → 导出」拿到 session.json / xcode-location.gpx / devicectl_route.json；
                        5. 在 Mac 上运行工程 tools/replay_devicectl.swift，或使用 Xcode 的 GPX 模拟；
                        6. 结束后执行 devicectl 的 clear 命令恢复真实定位。

                        当前设备如果没有 Mac，A/B 层（录制、回放、分析、导出）仍然可以完整使用；C 层需要之后在 Mac 上执行导出的回放包。
                        """)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    SectionCard("Core Motion 的限制") {
                        Text("""
                        非越狱环境下，没有任何公开 API 能让一个 App 改系统定位，或向其他 App 注入伪造的加速度计/陀螺仪/姿态数据。Xcode / devicectl 的模拟只作用于 Core Location，不会改变 Core Motion。

                        因此本 App 的传感器回放只发生在我们自己的 App 内；第三方导航 App 只能接收被模拟的定位，无法接收本 App 录制的 IMU 数据。
                        """)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    SectionCard("没有 Mac 时的本机定位方案") {
                        Text("""
                        官方 devicectl 整机模拟需要 Mac + Xcode 27。没有 Mac 时，可以将导出的 route.gpx / reloc-route.gpx 分享给开源 App Reloc（需自行签名安装，AGPL-3.0）：

                        • Reloc 在本机创建虚拟外设（iAP2/MFi-v3 + NMEA），系统将其当作外接 GPS；
                        • 在 Reloc 中导入 GPX 路线并开始定位，再切到地图/导航 App；
                        • 它不读取 GPX 的 <time>，按 Reloc 自身配速回放，因此不保证原始时间轴配速；
                        • Reloc 源码构建需要 MFi-v3 凭据，GitHub Releases 提供未签名 IPA；使用时需开发者模式，仅建议用于个人调试/测试；
                        • 本 App 不集成 Reloc 代码，避免 AGPL 与 MFi 凭据、App Store 审核问题。
                        """)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    SectionCard("隐私与数据") {
                        Text("""
                        • 所有会话数据只保存在本机的 Application Support/MotionReplay/Sessions 目录，不联网上传。
                        • 导出文件写到临时目录，由用户通过系统分享面板主动分享。
                        • 定位用途：录制真实运动轨迹；运动用途：记录加速度、陀螺仪、姿态与步数。
                        • 录制期间切到后台时，系统状态栏会显示定位使用指示；请在结束录制后停止定位。
                        """)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }

                    NoticeBanner(
                        text: "提示：本 App 的 iOS 工程在 Windows 上无法编译或真机调试，需要在安装 Xcode 的 Mac 上构建。详细数据格式和 C 层步骤见工程 docs/ 目录。",
                        systemImage: "exclamationmark.triangle",
                        tint: .orange
                    )
                }
                .padding()
            }
            .navigationTitle("说明")
        }
    }
}
