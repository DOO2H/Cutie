import Foundation
import UIKit

@MainActor
final class LogManager: ObservableObject {
    static let shared = LogManager()

    @Published private(set) var entries: [LogEntry] = []
    private let maxEntries = 500

    private init() {
        log(.info, category: "System", "تم تشغيل Cutie Studio (iOS \(UIDevice.current.systemVersion))")
    }

    func log(_ level: LogLevel, category: String, _ message: String) {
        let entry = LogEntry(level: level, category: category, message: message)
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    nonisolated static func record(_ level: LogLevel, category: String, _ message: String) {
        Task { @MainActor in
            LogManager.shared.log(level, category: category, message)
        }
    }

    func clear() {
        entries.removeAll()
        log(.info, category: "System", "تم مسح السجل")
    }

    func exportAllText() -> String {
        entries.map(\.exportLine).joined(separator: "\n")
    }

    func copyToClipboard() {
        UIPasteboard.general.string = exportAllText()
        log(.success, category: "System", "تم نسخ السجل إلى الحافظة")
    }
}
