import Foundation
import AVFoundation

@MainActor
final class StorageManager: ObservableObject {
    static let shared = StorageManager()

    @Published var voices: [SavedVoice] = []
    @Published var outputs: [GeneratedOutput] = []

    let documentsURL: URL
    let voicesDir: URL
    let outputsDir: URL
    let tempDir: URL

    private let voicesIndexURL: URL
    private let outputsIndexURL: URL

    private init() {
        let fm = FileManager.default
        documentsURL = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        voicesDir = documentsURL.appendingPathComponent("Voices", isDirectory: true)
        outputsDir = documentsURL.appendingPathComponent("Outputs", isDirectory: true)
        tempDir = fm.temporaryDirectory.appendingPathComponent("CutieTemp", isDirectory: true)

        voicesIndexURL = documentsURL.appendingPathComponent("voices_index.json")
        outputsIndexURL = documentsURL.appendingPathComponent("outputs_index.json")

        createDirectories()
        loadIndices()
    }

    private func createDirectories() {
        let fm = FileManager.default
        for dir in [voicesDir, outputsDir, tempDir] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    func url(for voice: SavedVoice) -> URL {
        voicesDir.appendingPathComponent(voice.fileName)
    }

    func url(for output: GeneratedOutput) -> URL {
        outputsDir.appendingPathComponent(output.fileName)
    }

    func originalSourceURL(for output: GeneratedOutput) -> URL? {
        guard let name = output.originalSourceFileName else { return nil }
        let u = outputsDir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    // MARK: - Persistence
    private func loadIndices() {
        if let data = try? Data(contentsOf: voicesIndexURL),
           let decoded = try? JSONDecoder().decode([SavedVoice].self, from: data) {
            voices = decoded.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
        }
        if let data = try? Data(contentsOf: outputsIndexURL),
           let decoded = try? JSONDecoder().decode([GeneratedOutput].self, from: data) {
            outputs = decoded.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
        }
        LogManager.shared.log(.info, category: "Storage", "تم تحميل \(voices.count) صوت مرجعي و \(outputs.count) مخرج محفوظ")
    }

    func saveVoicesIndex() {
        if let data = try? JSONEncoder().encode(voices) {
            try? data.write(to: voicesIndexURL, options: .atomic)
        }
    }

    func saveOutputsIndex() {
        if let data = try? JSONEncoder().encode(outputs) {
            try? data.write(to: outputsIndexURL, options: .atomic)
        }
    }

    // MARK: - Voices CRUD
    func addVoice(from localAudioURL: URL, name: String, sourceKind: String, isNormalized: Bool = false) async throws -> SavedVoice {
        let ext = localAudioURL.pathExtension.isEmpty ? "m4a" : localAudioURL.pathExtension.lowercased()
        let fileName = "voice_\(UUID().uuidString.prefix(8)).\(ext)"
        let destURL = voicesDir.appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: localAudioURL, to: destURL)

        let duration = await AudioProcessor.audioDuration(of: destURL)
        let size = Self.fileSize(at: destURL)

        let voice = SavedVoice(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "صوت جديد" : name,
            fileName: fileName,
            format: ext.uppercased(),
            duration: duration,
            fileSizeBytes: size,
            dateAdded: Date(),
            sourceKind: sourceKind,
            isNormalized: isNormalized
        )

        voices.insert(voice, at: 0)
        saveVoicesIndex()
        LogManager.shared.log(.success, category: "Voices", "تم حفظ الصوت '\(voice.name)' (\(voice.formattedDuration) | \(voice.format) | \(voice.formattedSize))")
        return voice
    }

    func replaceVoiceFile(voiceId: UUID, with newURL: URL, isNormalized: Bool) async throws {
        guard let idx = voices.firstIndex(where: { $0.id == voiceId }) else { return }
        let oldURL = url(for: voices[idx])
        let ext = newURL.pathExtension.isEmpty ? "wav" : newURL.pathExtension.lowercased()
        let newFileName = "voice_\(UUID().uuidString.prefix(8)).\(ext)"
        let destURL = voicesDir.appendingPathComponent(newFileName)

        try FileManager.default.copyItem(at: newURL, to: destURL)
        try? FileManager.default.removeItem(at: oldURL)

        voices[idx].fileName = newFileName
        voices[idx].format = ext.uppercased()
        voices[idx].duration = await AudioProcessor.audioDuration(of: destURL)
        voices[idx].fileSizeBytes = Self.fileSize(at: destURL)
        voices[idx].isNormalized = isNormalized
        saveVoicesIndex()

        LogManager.shared.log(.success, category: "Voices", "تم تحديث/قص الصوت '\(voices[idx].name)' -> \(voices[idx].formattedDuration)")
    }

    func renameVoice(_ voice: SavedVoice, newName: String) {
        guard let idx = voices.firstIndex(where: { $0.id == voice.id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        voices[idx].name = trimmed
        saveVoicesIndex()
    }

    func deleteVoice(_ voice: SavedVoice) {
        try? FileManager.default.removeItem(at: url(for: voice))
        voices.removeAll { $0.id == voice.id }
        saveVoicesIndex()
        LogManager.shared.log(.info, category: "Voices", "تم حذف الصوت '\(voice.name)'")
    }

    // MARK: - Outputs CRUD
    func addOutput(
        convertedFileURL: URL,
        originalSourceURL: URL?,
        title: String,
        voiceName: String,
        inputKind: String,
        sourceTextPreview: String?,
        format: ExportFormat,
        diffusionSteps: Int
    ) async throws -> GeneratedOutput {
        let baseId = UUID()
        let outFileName = "cutie_\(baseId.uuidString.prefix(8)).\(format.fileExtension)"
        let destURL = outputsDir.appendingPathComponent(outFileName)

        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: convertedFileURL, to: destURL)

        var savedOrigName: String? = nil
        if let src = originalSourceURL, FileManager.default.fileExists(atPath: src.path) {
            let ext = src.pathExtension.isEmpty ? "wav" : src.pathExtension.lowercased()
            let origName = "src_\(baseId.uuidString.prefix(8)).\(ext)"
            let origDest = outputsDir.appendingPathComponent(origName)
            try? FileManager.default.copyItem(at: src, to: origDest)
            savedOrigName = origName
        }

        let duration = await AudioProcessor.audioDuration(of: destURL)
        let size = Self.fileSize(at: destURL)

        let item = GeneratedOutput(
            id: baseId,
            title: title,
            voiceName: voiceName,
            inputKind: inputKind,
            sourceTextPreview: sourceTextPreview,
            fileName: outFileName,
            originalSourceFileName: savedOrigName,
            format: format,
            duration: duration,
            fileSizeBytes: size,
            dateCreated: Date(),
            diffusionSteps: diffusionSteps
        )

        outputs.insert(item, at: 0)
        saveOutputsIndex()
        LogManager.shared.log(.success, category: "Outputs", "تم حفظ المخرج '\(item.title)' بصيغة \(format.rawValue) (\(item.formattedSize))")
        return item
    }

    func deleteOutput(_ output: GeneratedOutput) {
        try? FileManager.default.removeItem(at: url(for: output))
        if let orig = originalSourceURL(for: output) {
            try? FileManager.default.removeItem(at: orig)
        }
        outputs.removeAll { $0.id == output.id }
        saveOutputsIndex()
        LogManager.shared.log(.info, category: "Outputs", "تم حذف المخرج '\(output.title)'")
    }

    func clearTempFiles() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil) {
            for item in items { try? fm.removeItem(at: item) }
        }
        LogManager.shared.log(.info, category: "Storage", "تم تنظيف الملفات المؤقتة")
    }

    var totalStorageSizeText: String {
        let total = voices.reduce(Int64(0)) { $0 + $1.fileSizeBytes } +
                    outputs.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        return Formatters.fileSizeString(total)
    }

    static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}
