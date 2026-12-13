import Foundation

/// The log in ~/Library/Logs/BudsSwitchMac/budsswitch.log: every frame in and out as hex, plus events.
/// Lines starting with "DEBUG " are written only while the debug switch is on.
final class AppLog {
    static let shared = AppLog()

    static let debugKey = "debugLogging"
    private static let maxBytes: UInt64 = 5 * 1024 * 1024

    let directory: URL
    let fileURL: URL
    private let queue = DispatchQueue(label: "BudsSwitchMac.log")
    private let formatter: DateFormatter
    private var handle: FileHandle?

    var debugEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.debugKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.debugKey) }
    }

    private init() {
        directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/BudsSwitchMac", isDirectory: true)
        fileURL = directory.appendingPathComponent("budsswitch.log")
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    }

    func write(_ line: String) {
        let stamped = "\(formatter.string(from: Date())) \(line)\n"
        queue.async { self.append(stamped) }
    }

    func debug(_ line: String) {
        if debugEnabled { write("DEBUG \(line)") }
    }

    private func append(_ text: String) {
        do {
            if handle == nil {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                if !FileManager.default.fileExists(atPath: fileURL.path) {
                    FileManager.default.createFile(atPath: fileURL.path, contents: nil)
                }
                handle = try FileHandle(forWritingTo: fileURL)
                try handle?.seekToEnd()
            }
            try handle?.write(contentsOf: Data(text.utf8))
            if let size = try handle?.offset(), size > Self.maxBytes { rotate() }
        } catch {
            NSLog("BudsSwitchMac log write failed: \(error)")
            handle = nil
        }
    }

    /// Keeps one previous file, budsswitch.1.log.
    private func rotate() {
        try? handle?.close()
        handle = nil
        let old = directory.appendingPathComponent("budsswitch.1.log")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: fileURL, to: old)
    }
}
