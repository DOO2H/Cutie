import Foundation

// MARK: - Export Format
enum ExportFormat: String, CaseIterable, Codable, Identifiable {
    case m4a = "M4A"
    case wav = "WAV"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .m4a: return "m4a"
        case .wav: return "wav"
        }
    }

    var displayTitle: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .wav: return "WAV (خام)"
        }
    }

    var subtitle: String {
        switch self {
        case .m4a: return "الأفضل للآيفون، أندرويد، واتساب والكمبيوتر (حجم صغير وجودة عالية)"
        case .wav: return "صوت غير مضغوط بجودة استوديو خام (حجم أكبر)"
        }
    }
}

// MARK: - Source Input Mode
enum SourceInputMode: String, CaseIterable, Identifiable {
    case recordOrFile = "صوت"
    case textToSpeech = "كتابة"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recordOrFile: return "تسجيل / ملف صوتي"
        case .textToSpeech: return "كتابة نص (TTS)"
        }
    }

    var icon: String {
        switch self {
        case .recordOrFile: return "mic.fill"
        case .textToSpeech: return "text.quote"
        }
    }
}

// MARK: - Quality Presets
enum QualityPreset: String, CaseIterable, Identifiable, Codable {
    case fast = "fast"
    case balanced = "balanced"
    case studio = "studio"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "سريع"
        case .balanced: return "متوازن"
        case .studio: return "احترافي"
        }
    }

    var subtitle: String {
        switch self {
        case .fast: return "15 خطوة"
        case .balanced: return "25 خطوة"
        case .studio: return "45 خطوة"
        }
    }

    var diffusionSteps: Int {
        switch self {
        case .fast: return 15
        case .balanced: return 25
        case .studio: return 45
        }
    }

    var cfgRate: Double {
        switch self {
        case .fast: return 0.65
        case .balanced: return 0.70
        case .studio: return 0.75
        }
    }
}

// MARK: - Seed-VC Conversion Parameters
struct ConversionSettings: Codable, Equatable {
    var preset: QualityPreset = .balanced
    var diffusionSteps: Int = 25
    var lengthAdjust: Double = 1.0
    var inferenceCfgRate: Double = 0.7
    var f0Condition: Bool = false
    var autoF0Adjust: Bool = true
    var pitchShift: Int = 0
    var exportFormat: ExportFormat = .m4a
    var normalizeBeforeSend: Bool = true
    var ttsSpeechRate: Float = 0.48
    var ttsVoiceIdentifier: String = ""
}

// MARK: - Saved Reference Voice
struct SavedVoice: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var fileName: String
    var format: String
    var duration: TimeInterval
    var fileSizeBytes: Int64
    var dateAdded: Date
    var sourceKind: String // "فيديو" / "ملف صوتي" / "تسجيل مباشر"
    var isNormalized: Bool

    var formattedDuration: String {
        Formatters.durationString(duration)
    }

    var formattedSize: String {
        Formatters.fileSizeString(fileSizeBytes)
    }

    var formattedDate: String {
        Formatters.arabicDateString(dateAdded)
    }
}

// MARK: - Generated Output Item
struct GeneratedOutput: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var voiceName: String
    var inputKind: String // "تسجيل مباشر" / "ملف صوتي" / "كتابة نص"
    var sourceTextPreview: String?
    var fileName: String
    var originalSourceFileName: String? // Stored to allow A/B compare!
    var format: ExportFormat
    var duration: TimeInterval
    var fileSizeBytes: Int64
    var dateCreated: Date
    var diffusionSteps: Int

    var formattedDuration: String {
        Formatters.durationString(duration)
    }

    var formattedSize: String {
        Formatters.fileSizeString(fileSizeBytes)
    }

    var formattedDate: String {
        Formatters.arabicDateString(dateCreated)
    }
}

// MARK: - Conversion Progress Stage
enum ConversionStage: Equatable {
    case idle
    case preparing(String)
    case uploading(Double)
    case queued(String)
    case processing(String)
    case downloading
    case exporting(ExportFormat)
    case completed
    case failed(String)

    var progressValue: Double {
        switch self {
        case .idle: return 0.0
        case .preparing: return 0.12
        case .uploading(let p): return 0.15 + (p * 0.20)
        case .queued: return 0.42
        case .processing: return 0.68
        case .downloading: return 0.86
        case .exporting: return 0.94
        case .completed: return 1.0
        case .failed: return 0.0
        }
    }

    var statusText: String {
        switch self {
        case .idle: return "جاهز للتحويل"
        case .preparing(let msg): return msg
        case .uploading: return "جاري رفع الملفات إلى Seed-VC..."
        case .queued(let msg): return msg
        case .processing(let msg): return msg
        case .downloading: return "جاري تحميل الصوت المستنسخ..."
        case .exporting(let fmt): return "جاري التصدير بصيغة \(fmt.displayTitle)..."
        case .completed: return "تم استنساخ الصوت بنجاح!"
        case .failed(let err): return "خطأ: \(err)"
        }
    }

    var isActive: Bool {
        switch self {
        case .idle, .completed, .failed: return false
        default: return true
        }
    }
}

// MARK: - Log Entry
enum LogLevel: String, CaseIterable, Codable {
    case info = "INFO"
    case network = "NET"
    case success = "OK"
    case warning = "WARN"
    case error = "ERR"
}

struct LogEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let level: LogLevel
    let category: String
    let message: String

    init(level: LogLevel, category: String, message: String) {
        self.id = UUID()
        self.timestamp = Date()
        self.level = level
        self.category = category
        self.message = message
    }

    var formattedTime: String {
        Formatters.logTimeFormatter.string(from: timestamp)
    }

    var exportLine: String {
        "[\(formattedTime)] [\(level.rawValue)] [\(category)] \(message)"
    }
}

// MARK: - Formatters
enum Formatters {
    static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static func arabicDateString(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    static func durationString(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func fileSizeString(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
