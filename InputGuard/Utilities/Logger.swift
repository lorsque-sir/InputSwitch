import Foundation
import os

/// 同时写系统日志（os.Logger）和滚动文件日志：~/Library/Logs/InputGuard/inputguard.log
/// 文件日志用于事后排查偶发问题；超过 2MB 轮转，保留 inputguard.log.1 / .2 两个归档。
final class Logger {
    static let shared = Logger()

    private let osLog = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.inputguard", category: "InputGuard")
    private let queue = DispatchQueue(label: "com.inputguard.logger", qos: .utility)
    private let maxFileSize: UInt64 = 2 * 1024 * 1024
    private let maxArchives = 2
    private let logDirectoryURL: URL
    private let logFileURL: URL
    private let dateFormatter: DateFormatter

    var logFilePath: String { logFileURL.path }

    private init() {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        logDirectoryURL = library.appendingPathComponent("Logs/InputGuard", isDirectory: true)
        logFileURL = logDirectoryURL.appendingPathComponent("inputguard.log")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        dateFormatter = formatter

        try? FileManager.default.createDirectory(at: logDirectoryURL, withIntermediateDirectories: true)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let header = "===== InputGuard \(version) (\(build)) launched pid=\(ProcessInfo.processInfo.processIdentifier) ====="
        queue.async { [logFileURL] in
            if !FileManager.default.fileExists(atPath: logFileURL.path) {
                FileManager.default.createFile(atPath: logFileURL.path, contents: Data((header + "\n").utf8))
            } else {
                Self.appendLocked(header + "\n", to: logFileURL)
            }
        }
    }

    func log(_ message: String) {
        osLog.info("\(message, privacy: .private)")
        #if DEBUG
        print("[InputGuard] \(message)")
        #endif
        enqueue(level: "INFO", message: message)
    }

    func error(_ message: String) {
        osLog.error("\(message, privacy: .private)")
        #if DEBUG
        print("[InputGuard ERROR] \(message)")
        #endif
        enqueue(level: "ERROR", message: message)
    }

    private func enqueue(level: String, message: String) {
        let timestamp = dateFormatter.string(from: Date())
        let line = "\(timestamp) [\(level)] \(message)\n"
        queue.async { [weak self] in
            guard let self else { return }
            self.rotateIfNeededLocked()
            Self.appendLocked(line, to: self.logFileURL)
        }
    }

    /// 以下 *Locked 方法只能在 queue 上调用
    private func rotateIfNeededLocked() {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: logFileURL.path),
              let size = attrs[.size] as? NSNumber, size.uint64Value >= maxFileSize else {
            return
        }
        let oldest = logFileURL.appendingPathExtension(String(maxArchives))
        try? fm.removeItem(at: oldest)
        var index = maxArchives - 1
        while index >= 1 {
            let source = logFileURL.appendingPathExtension(String(index))
            let destination = logFileURL.appendingPathExtension(String(index + 1))
            if fm.fileExists(atPath: source.path) {
                try? fm.removeItem(at: destination)
                try? fm.moveItem(at: source, to: destination)
            }
            index -= 1
        }
        try? fm.moveItem(at: logFileURL, to: logFileURL.appendingPathExtension("1"))
    }

    private static func appendLocked(_ text: String, to url: URL) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: Data(text.utf8))
            return
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(text.utf8))
    }
}