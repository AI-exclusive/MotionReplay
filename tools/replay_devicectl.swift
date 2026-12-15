#!/usr/bin/env swift
//
// replay_devicectl.swift
// MotionReplay 的 C 层回放脚本（在 Mac 上运行）。
//
// 依赖：
//   - macOS + Xcode 27（提供 xcrun devicectl 的 simulate location 子命令）
//   - 已配对的 iPhone，已开启开发者模式并解锁
//
// 用法：
//   swift replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json --dry-run
//   swift replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json
//   swift replay_devicectl.swift --device <UDID或设备名> --manifest devicectl_route.json --rate 2 --start 10 --end 60
//
// 注意：
//   - 这是一个辅助脚本，不是 Apple 官方保证稳定性的 API；请先在 Mac 上运行
//     `xcrun devicectl help device simulate location` 核对你所用 Xcode 的参数。
//   - 默认结束时会执行 clear 恢复真实定位；若加 --keep 则不自动清除，请手动 clear。
//   - 该通道只模拟 Core Location，不会改变 Core Motion。

import Foundation
import Darwin

struct Manifest: Decodable {
    struct Point: Decodable {
        let t: Double
        let lat: Double
        let lon: Double
    }
    let formatVersion: Int?
    let sessionID: String?
    let duration: Double?
    let points: [Point]
}

func usage() {
    print("""
    replay_devicectl.swift — 通过 Xcode 27 devicectl 回放 MotionReplay 导出的轨迹

    必填：
      --device <UDID或设备名>     目标 iPhone（先用 xcrun devicectl list devices 查看）
      --manifest <路径>           MotionReplay 导出的 devicectl_route.json

    可选：
      --rate <倍率>               回放速度倍率，默认 1.0；2.0 表示两倍速
      --start <秒>                从清单中的第几秒开始，默认 0
      --end <秒>                  到第几秒结束，默认到结尾
      --dry-run                   只打印将要执行的命令，不真的修改定位
      --keep                      结束后不自动 clear（不推荐）
      -h, --help                  显示帮助

    结尾恢复真实定位（脚本正常结束会自动执行）：
      xcrun devicectl device simulate location clear --device <UDID>
    """)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func formatCoordinate(_ value: Double) -> String {
    String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
}

@discardableResult
func runDevicectl(_ arguments: [String], dryRun: Bool) -> Int32 {
    let commandLine = ["xcrun", "devicectl"] + arguments
    if dryRun {
        print("[dry-run] " + commandLine.joined(separator: " "))
        return 0
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = ["devicectl"] + arguments
    process.standardOutput = FileHandle.standardOutput
    process.standardError = FileHandle.standardError
    do {
        try process.run()
    } catch {
        fail("无法启动 /usr/bin/xcrun：\(error.localizedDescription)")
    }
    process.waitUntilExit()
    return process.terminationStatus
}

func clearLocation(device: String, dryRun: Bool) {
    let status = runDevicectl(
        ["device", "simulate", "location", "clear", "--device", device],
        dryRun: dryRun
    )
    if status != 0 {
        FileHandle.standardError.write(Data("""
        clear 失败（退出码 \(status)）。请手动执行：
          xcrun devicectl device simulate location clear --device "\(device)"

        """.utf8))
    } else if !dryRun {
        print("已请求清除模拟定位，恢复真实定位。")
    }
}

// MARK: - Argument parsing

var device: String?
var manifestPath: String?
var rate: Double = 1.0
var startTime: Double = 0
var endTime: Double?
var dryRun = false
var keep = false

var iterator = CommandLine.arguments.dropFirst().makeIterator()
while let argument = iterator.next() {
    switch argument {
    case "--device":
        device = iterator.next()
    case "--manifest":
        manifestPath = iterator.next()
    case "--rate":
        guard let raw = iterator.next(), let value = Double(raw), value > 0 else {
            fail("--rate 需要一个大于 0 的数字。")
        }
        rate = value
    case "--start":
        guard let raw = iterator.next(), let value = Double(raw), value >= 0 else {
            fail("--start 需要一个不小于 0 的数字。")
        }
        startTime = value
    case "--end":
        guard let raw = iterator.next(), let value = Double(raw), value >= 0 else {
            fail("--end 需要一个不小于 0 的数字。")
        }
        endTime = value
    case "--dry-run":
        dryRun = true
    case "--keep":
        keep = true
    case "-h", "--help":
        usage()
        exit(0)
    default:
        fail("未知参数：\(argument)\n用 --help 查看用法。")
    }
}

guard let device, !device.isEmpty else {
    fail("缺少 --device。用 xcrun devicectl list devices 查看设备标识。")
}
guard let manifestPath, !manifestPath.isEmpty else {
    fail("缺少 --manifest。请指定导出的 devicectl_route.json。")
}

// MARK: - Load manifest

let manifestURL = URL(fileURLWithPath: manifestPath)
let data: Data
do {
    data = try Data(contentsOf: manifestURL)
} catch {
    fail("无法读取清单 \(manifestPath)：\(error.localizedDescription)")
}

let manifest: Manifest
do {
    manifest = try JSONDecoder().decode(Manifest.self, from: data)
} catch {
    fail("清单 JSON 解析失败：\(error.localizedDescription)")
}

let upperBound = endTime ?? .greatestFiniteMagnitude
let points = manifest.points
    .filter { $0.t >= startTime && $0.t <= upperBound }
    .sorted { $0.t < $1.t }

guard !points.isEmpty else {
    fail("所选时间范围内没有定位点（start=\(startTime), end=\(endTime.map(String.init) ?? "结尾")）。")
}

if let version = manifest.formatVersion, version != 1 {
    FileHandle.standardError.write(Data("警告：清单 formatVersion=\(version)，此脚本按 version 1 解析。\n".utf8))
}

print("""
MotionReplay devicectl 回放
  设备：\(device)
  清单：\(manifestPath)
  点数：\(points.count)
  起止：\(String(format: "%.2f", points.first!.t))s → \(String(format: "%.2f", points.last!.t))s
  倍率：\(rate)x
  模式：\(dryRun ? "dry-run（不会修改定位）" : "实际执行")
""")

// MARK: - Replay

if dryRun {
    for point in points {
        let latitude = formatCoordinate(point.lat)
        let longitude = formatCoordinate(point.lon)
        _ = runDevicectl(
            [
                "device", "simulate", "location", "coordinate",
                "--device", device,
                "--latitude", latitude,
                "--longitude", longitude
            ],
            dryRun: true
        )
    }
    if !keep {
        clearLocation(device: device, dryRun: true)
    }
    exit(0)
}

let baseUptime = ProcessInfo.processInfo.systemUptime
let firstT = points[0].t
var simulatedAny = false

for (index, point) in points.enumerated() {
    let targetOffset = (point.t - firstT) / rate
    let now = ProcessInfo.processInfo.systemUptime
    if targetOffset > now - baseUptime {
        Thread.sleep(forTimeInterval: targetOffset - (now - baseUptime))
    }

    let latitude = formatCoordinate(point.lat)
    let longitude = formatCoordinate(point.lon)
    simulatedAny = true
    let status = runDevicectl(
        [
            "device", "simulate", "location", "coordinate",
            "--device", device,
            "--latitude", latitude,
            "--longitude", longitude
        ],
        dryRun: false
    )
    if status != 0 {
        FileHandle.standardError.write(Data("第 \(index + 1)/\(points.count) 个点下发失败（退出码 \(status)），尝试恢复真实定位…\n".utf8))
        clearLocation(device: device, dryRun: false)
        exit(status)
    }
    if index == 0 || index == points.count - 1 || (index + 1) % 10 == 0 {
        print("→ \(index + 1)/\(points.count)  t=\(String(format: "%.2f", point.t))s  (\(latitude), \(longitude))")
    }
}

if simulatedAny && !keep {
    clearLocation(device: device, dryRun: false)
} else if keep {
    print("已保留模拟定位（--keep）。结束时请手动执行：")
    print("  xcrun devicectl device simulate location clear --device \"\(device)\"")
}
