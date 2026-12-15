import Foundation

enum GPXWriter {
    /// 标准 GPX 1.1 轨迹文件（`trk` / `trkseg` / `trkpt`），用于分享和其他工具。
    /// 注意：Xcode 的位置模拟不支持 `trk`，只认 `wpt`，所以另提供 `xcodeWaypointsGPX`。
    static func standardGPX(for session: LoadedSession) -> String {
        let name = xmlEscape(session.metadata.name)
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<gpx version=\"1.1\" creator=\"MotionReplay\" xmlns=\"http://www.topografix.com/GPX/1/1\">")
        lines.append("  <metadata>")
        lines.append("    <name>\(name)</name>")
        lines.append("    <time>\(iso8601(session.metadata.wallStart))</time>")
        lines.append("  </metadata>")
        lines.append("  <trk>")
        lines.append("    <name>\(name)</name>")
        lines.append("    <trkseg>")
        for sample in session.locations {
            lines.append("      <trkpt lat=\"\(coordinate(sample.lat))\" lon=\"\(coordinate(sample.lon))\">")
            lines.append("        <ele>\(coordinate(sample.altitude))</ele>")
            lines.append("        <time>\(iso8601(sample.date))</time>")
            lines.append("      </trkpt>")
        }
        lines.append("    </trkseg>")
        lines.append("  </trk>")
        lines.append("</gpx>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Xcode 位置模拟专用 GPX：只使用 `wpt` 标签。
    /// 官方 Xcode 帮助明确说明不支持 `rte` / `trk` 标签。
    static func xcodeWaypointsGPX(for session: LoadedSession) -> String {
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<gpx version=\"1.1\" creator=\"MotionReplay\" xmlns=\"http://www.topografix.com/GPX/1/1\">")
        lines.append("  <metadata>")
        lines.append("    <name>\(xmlEscape(session.metadata.name)) — Xcode waypoints</name>")
        lines.append("    <time>\(iso8601(session.metadata.wallStart))</time>")
        lines.append("  </metadata>")
        for sample in session.locations {
            lines.append("  <wpt lat=\"\(coordinate(sample.lat))\" lon=\"\(coordinate(sample.lon))\">")
            lines.append("    <ele>\(coordinate(sample.altitude))</ele>")
            lines.append("    <time>\(iso8601(sample.date))</time>")
            lines.append("  </wpt>")
        }
        lines.append("</gpx>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func coordinate(_ value: Double) -> String {
        String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
