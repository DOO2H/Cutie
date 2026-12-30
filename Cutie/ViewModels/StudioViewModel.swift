import Foundation
import SwiftUI

@MainActor
final class StudioViewModel: ObservableObject {
    @Published var selectedVoiceId: UUID?
    @Published var inputMode: SourceInputMode = .recordOrFile

    // Source audio (when mode == .recordOrFile)
    @Published var sourceAudioURL: URL?
    @Published var sourceAudioLabel: String = ""
    @Published var sourceAudioDuration: TimeInterval = 0
    @Published var sourceInputKind: String = "تسجيل مباشر"

    // Source text (when mode == .textToSpeech)
    @Published var inputText: String = ""

    // Settings persisted via UserDefaults
    @Published var settings: ConversionSettings = ConversionSettings() {
        didSet { saveSettings() }
    }

    // Server Configuration
    @Published var spaceURL: String {
        didSet { UserDefaults.standard.set(spaceURL, forKey: "cutie.spaceURL") }
    }
    @Published var apiEndpoint: String {
        didSet { UserDefaults.standard.set(apiEndpoint, forKey: "cutie.apiEndpoint") }
    }
    @Published var hfToken: String {
        didSet { UserDefaults.standard.set(hfToken, forKey: "cutie.hfToken") }
    }

    // Execution state
    @Published var stage: ConversionStage = .idle
    @Published var latestOutput: GeneratedOutput?
    @Published var isTestingConnection = false
    @Published var connectionStatusMessage: String?

    private let client = SeedVCClient()
    private var activeTask: Task<Void, Never>?

    init() {
        self.spaceURL = UserDefaults.standard.string(forKey: "cutie.spaceURL") ?? SeedVCClient.defaultSpaceURL
        self.apiEndpoint = UserDefaults.standard.string(forKey: "cutie.apiEndpoint") ?? ""
        self.hfToken = UserDefaults.standard.string(forKey: "cutie.hfToken") ?? ""

        if let data = UserDefaults.standard.data(forKey: "cutie.settings"),
           let decoded = try? JSONDecoder().decode(ConversionSettings.self, from: data) {
            self.settings = decoded
        }

        if let first = StorageManager.shared.voices.first {
            self.selectedVoiceId = first.id
        }
    }

    var selectedVoice: SavedVoice? {
        guard let id = selectedVoiceId else { return StorageManager.shared.voices.first }
        return StorageManager.shared.voices.first(where: { $0.id == id }) ?? StorageManager.shared.voices.first
    }

    func applyPreset(_ preset: QualityPreset) {
        settings.preset = preset
        settings.diffusionSteps = preset.diffusionSteps
        settings.inferenceCfgRate = preset.cfgRate
    }

    func setSourceAudio(url: URL, label: String, kind: String) async {
        sourceAudioURL = url
        sourceAudioLabel = label
        sourceInputKind = kind
        sourceAudioDuration = await AudioProcessor.audioDuration(of: url)
        LogManager.shared.log(.info, category: "Studio", "تم تجهيز صوت المصدر: \(label) (\(Formatters.durationString(sourceAudioDuration)))")
    }

    func clearSourceAudio() {
        sourceAudioURL = nil
        sourceAudioLabel = ""
        sourceAudioDuration = 0
    }

    func cancelConversion() {
        activeTask?.cancel()
        activeTask = nil
        stage = .idle
        LogManager.shared.log(.warning, category: "Studio", "تم إلغاء عملية التحويل بواسطة المستخدم")
    }

    func testSpaceConnection() {
        isTestingConnection = true
        connectionStatusMessage = nil
        Task {
            do {
                let schema = try await client.discoverSchema(
                    spaceURL: spaceURL,
                    preferredEndpoint: apiEndpoint,
                    hfToken: hfToken
                )
                connectionStatusMessage = "متصل بنجاح! نقطة الاتصال: \(schema.apiPrefix)/call/\(schema.endpointName) (\(schema.parameters.count) معامل)"
            } catch {
                connectionStatusMessage = "تعذر الاتصال: \(error.localizedDescription)"
            }
            isTestingConnection = false
        }
    }

    func startConversion() {
        guard let voice = selectedVoice else {
            stage = .failed("يرجى إضافة أو اختيار صوت مستهدف (Reference) أولاً")
            return
        }

        if inputMode == .recordOrFile && sourceAudioURL == nil {
            stage = .failed("يرجى تسجيل صوتك أو اختيار ملف صوتي/فيديو أولاً")
            return
        }

        if inputMode == .textToSpeech && inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stage = .failed("يرجى كتابة النص الذي تريد تحويله")
            return
        }

        activeTask?.cancel()
        activeTask = Task {
            do {
                let refOriginalURL = StorageManager.shared.url(for: voice)
                stage = .preparing("جاري تحضير الصوت المرجعي وتنقيته...")

                // 1. Prepare Reference WAV
                let refWAV = try await AudioProcessor.convertToWAV(
                    inputURL: refOriginalURL,
                    normalize: settings.normalizeBeforeSend
                )

                // 2. Prepare Source WAV (either from mic/file or local TTS)
                let srcWAV: URL
                let outputTitle: String
                let actualKind: String
                let textPreview: String?

                switch inputMode {
                case .recordOrFile:
                    guard let srcURL = sourceAudioURL else {
                        throw AudioProcessorError.noAudioTrack
                    }
                    stage = .preparing("جاري تجهيز ملف صوتك للرفع...")
                    srcWAV = try await AudioProcessor.convertToWAV(
                        inputURL: srcURL,
                        normalize: settings.normalizeBeforeSend
                    )
                    outputTitle = "\(voice.name) — \(sourceAudioLabel.isEmpty ? "مقطع صوتي" : sourceAudioLabel)"
                    actualKind = sourceInputKind
                    textPreview = nil

                case .textToSpeech:
                    stage = .preparing("جاري توليد الصوت من النص محلياً...")
                    let ttsRaw = try await AudioProcessor.synthesizeTextToWAV(
                        text: inputText,
                        voiceIdentifier: settings.ttsVoiceIdentifier,
                        rate: settings.ttsSpeechRate
                    )
                    srcWAV = try await AudioProcessor.convertToWAV(
                        inputURL: ttsRaw,
                        normalize: true
                    )
                    let shortText = String(inputText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(28))
                    outputTitle = "\(voice.name) — \(shortText)"
                    actualKind = "كتابة نص"
                    textPreview = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                }

                // 3. Call Seed-VC on Hugging Face
                let rawResultURL = try await client.convertVoice(
                    sourceAudioURL: srcWAV,
                    referenceAudioURL: refWAV,
                    settings: settings,
                    spaceURL: spaceURL,
                    preferredEndpoint: apiEndpoint,
                    hfToken: hfToken
                ) { newStage in
                    Task { @MainActor in
                        self.stage = newStage
                    }
                }

                // 4. Export to User's Preferred Format (M4A or WAV)
                stage = .exporting(settings.exportFormat)
                let finalExportURL = try await AudioProcessor.exportAudio(
                    inputURL: rawResultURL,
                    format: settings.exportFormat
                )

                // 5. Save in Outputs Library (with original source for A/B comparison)
                let savedOutput = try await StorageManager.shared.addOutput(
                    convertedFileURL: finalExportURL,
                    originalSourceURL: srcWAV,
                    title: outputTitle,
                    voiceName: voice.name,
                    inputKind: actualKind,
                    sourceTextPreview: textPreview,
                    format: settings.exportFormat,
                    diffusionSteps: settings.diffusionSteps
                )

                latestOutput = savedOutput
                stage = .completed
                LogManager.shared.log(.success, category: "Studio", "اكتملت عملية الاستنساخ بنجاح! جاهز للتشغيل والمشاركة.")
            } catch is CancellationError {
                stage = .idle
            } catch {
                stage = .failed(error.localizedDescription)
                LogManager.shared.log(.error, category: "Studio", "فشل الاستنساخ: \(error.localizedDescription)")
            }
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: "cutie.settings")
        }
    }
}
