import Foundation
import UIKit

enum SessionFile: String, CaseIterable {
    case locations = "locations.jsonl"
    case motion = "device_motion.jsonl"
    case accelerometer = "accelerometer.jsonl"
    case gyroscope = "gyroscope.jsonl"
    case pedometer = "pedometer.jsonl"
}

/// 只追加写的 JSON Lines 会话写入器。
/// 所有文件写入都在同一条串行队列上执行，避免 Core Motion 回调、定位回调和主线程同时写盘。
final class SessionWriter {
    let directory: URL
    private let queue = DispatchQueue(label: "com.example.MotionReplay.session-writer", qos: .utility)
    private let encoder = JSONEncoder()
    private var handles: [SessionFile: FileHandle] = [:]
    private var counts = SessionCounts()
    private var isClosed = false

    init(directory: URL) throws {
        self.directory = directory
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in SessionFile.allCases {
            let url = directory.appendingPathComponent(file.rawValue)
            if !fileManager.fileExists(atPath: url.path) {
                fileManager.createFile(atPath: url.path, contents: nil)
            }
            handles[file] = try FileHandle(forWritingTo: url)
        }
    }

    func append<T: Encodable>(_ value: T, to file: SessionFile) {
        queue.async { [weak self] in
            guard let self, !self.isClosed, let handle = self.handles[file] else { return }
            do {
                var data = try self.encoder.encode(value)
                data.append(0x0A)
                try handle.write(contentsOf: data)
                switch file {
                case .locations: self.counts.locations += 1
                case .motion: self.counts.deviceMotion += 1
                case .accelerometer: self.counts.accelerometer += 1
                case .gyroscope: self.counts.gyroscope += 1
                case .pedometer: self.counts.pedometer += 1
                }
            } catch {
                // 单个样本编码/写入失败不应中断整段录制；这里选择静默丢弃该样本。
            }
        }
    }

    /// 同步排空写入队列、关闭文件句柄，并返回实际写入的样本计数。
    @discardableResult
    func finish() -> SessionCounts {
        queue.sync {
            guard !self.isClosed else { return self.counts }
            self.isClosed = true
            for handle in self.handles.values {
                try? handle.synchronize()
                try? handle.close()
            }
            self.handles.removeAll()
            return self.counts
        }
    }

    var currentCounts: SessionCounts {
        queue.sync { counts }
    }
}

/// 本地会话仓库。会话存放在 Application Support/MotionReplay/Sessions/<UUID>/。
final class SessionStore {
    static let shared = SessionStore()

    private let fileManager = FileManager.default
    private let root: URL

    private init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        root = base
            .appendingPathComponent("MotionReplay", isDirectory: true)
            .appendingPathComponent("Sessions", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func directory(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func createSession(named name: String, timebase: Timebase) throws -> (SessionMetadata, SessionWriter) {
        let id = UUID()
        let sessionDirectory = directory(for: id)
        try fileManager.createDirectory(at: sessionDirectory, withIntermediateDirectories: true)
        let writer = try SessionWriter(directory: sessionDirectory)
        let metadata = SessionMetadata(
            id: id,
            name: name,
            wallStart: timebase.wallStart,
            uptimeStart: timebase.uptimeStart,
            wallEnd: nil,
            uptimeEnd: nil,
            deviceModel: Self.deviceModel(),
            systemVersion: UIDevice.current.systemVersion,
            appVersion: Self.appVersion(),
            notes: "",
            counts: SessionCounts()
        )
        try writeMetadata(metadata)
        return (metadata, writer)
    }

    func writeMetadata(_ metadata: SessionMetadata) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(metadata)
        let url = directory(for: metadata.id).appendingPathComponent("metadata.json")
        try data.write(to: url, options: .atomic)
    }

    func listSessions() -> [SessionMetadata] {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [SessionMetadata] = []
        for url in urls {
            let metadataURL = url.appendingPathComponent("metadata.json")
            guard fileManager.fileExists(atPath: metadataURL.path) else { continue }
            if let metadata = readMetadata(at: metadataURL) {
                result.append(metadata)
            }
        }
        return result.sorted { $0.wallStart > $1.wallStart }
    }

    func loadSession(id: UUID) -> LoadedSession? {
        let sessionDirectory = directory(for: id)
        let metadataURL = sessionDirectory.appendingPathComponent("metadata.json")
        guard var metadata = readMetadata(at: metadataURL) else { return nil }

        let locations = decodeLines(LocationSample.self, from: sessionDirectory.appendingPathComponent(SessionFile.locations.rawValue))
        let motion = decodeLines(MotionSample.self, from: sessionDirectory.appendingPathComponent(SessionFile.motion.rawValue))
        let accelerometer = decodeLines(RawIMUSample.self, from: sessionDirectory.appendingPathComponent(SessionFile.accelerometer.rawValue))
        let gyroscope = decodeLines(RawIMUSample.self, from: sessionDirectory.appendingPathComponent(SessionFile.gyroscope.rawValue))
        let pedometer = decodeLines(PedometerSample.self, from: sessionDirectory.appendingPathComponent(SessionFile.pedometer.rawValue))

        metadata.counts = SessionCounts(
            locations: locations.count,
            deviceMotion: motion.count,
            accelerometer: accelerometer.count,
            gyroscope: gyroscope.count,
            pedometer: pedometer.count
        )
        return LoadedSession(
            metadata: metadata,
            locations: locations,
            deviceMotion: motion,
            accelerometer: accelerometer,
            gyroscope: gyroscope,
            pedometer: pedometer
        )
    }

    func deleteSession(id: UUID) throws {
        let sessionDirectory = directory(for: id)
        if fileManager.fileExists(atPath: sessionDirectory.path) {
            try fileManager.removeItem(at: sessionDirectory)
        }
    }

    // MARK: - Private

    private func readMetadata(at url: URL) -> SessionMetadata? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SessionMetadata.self, from: data)
    }

    private func decodeLines<T: Decodable>(_ type: T.Type, from url: URL) -> [T] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result: [T] = []
        result.reserveCapacity(max(1, data.count / 128))
        for rawLine in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            let line = Data(rawLine)
            guard !line.isEmpty else { continue }
            if let value = try? decoder.decode(T.self, from: line) {
                result.append(value)
            }
        }
        return result
    }

    private static func deviceModel() -> String {
        let device = UIDevice.current
        return "\(device.model) (\(device.name))"
    }

    private static func appVersion() -> String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
