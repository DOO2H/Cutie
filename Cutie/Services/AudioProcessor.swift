import Foundation
import AVFoundation
import Accelerate

enum AudioProcessorError: LocalizedError {
    case exportFailed(String)
    case noAudioTrack
    case invalidTimeRange
    case ttsFailed(String)
    case converterFailed(String)
    case micPermissionDenied

    var errorDescription: String? {
        switch self {
        case .exportFailed(let m): return "فشل معالجة الصوت: \(m)"
        case .noAudioTrack: return "الملف المختار لا يحتوي على مسار صوتي"
        case .invalidTimeRange: return "نطاق القص غير صالح (يجب أن تكون المدة ثانية واحدة على الأقل)"
        case .ttsFailed(let m): return "فشل تحويل النص إلى صوت: \(m)"
        case .converterFailed(let m): return "فشل تحويل صيغة الصوت: \(m)"
        case .micPermissionDenied: return "تم رفض إذن الميكروفون، يرجى تفعيله من إعدادات الآيفون"
        }
    }
}

enum AudioProcessor {

    // MARK: - Duration Helper
    static func audioDuration(of url: URL) async -> TimeInterval {
        let asset = AVURLAsset(url: url)
        do {
            let cmDuration = try await asset.load(.duration)
            let secs = CMTimeGetSeconds(cmDuration)
            return secs.isFinite ? max(0, secs) : 0
        } catch {
            if let file = try? AVAudioFile(forReading: url) {
                return Double(file.length) / max(1, file.processingFormat.sampleRate)
            }
            return 0
        }
    }

    // MARK: - Extract Audio from Video (or Trim Audio/Video) to M4A
    static func extractOrTrimToM4A(
        inputURL: URL,
        startTime: TimeInterval? = nil,
        endTime: TimeInterval? = nil
    ) async throws -> URL {
        let asset = AVURLAsset(url: inputURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw AudioProcessorError.noAudioTrack
        }

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioProcessorError.exportFailed("تعذر إنشاء جلسة التصدير AVAssetExportSession")
        }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CutieTemp", isDirectory: true)
            .appendingPathComponent("extract_\(UUID().uuidString.prefix(8)).m4a")
        try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: outURL)

        exportSession.outputURL = outURL
        exportSession.outputFileType = .m4a

        if let start = startTime, let end = endTime {
            guard end - start >= 0.8 else {
                throw AudioProcessorError.invalidTimeRange
            }
            let cmStart = CMTime(seconds: max(0, start), preferredTimescale: 600)
            let cmDur = CMTime(seconds: end - start, preferredTimescale: 600)
            exportSession.timeRange = CMTimeRange(start: cmStart, duration: cmDur)
        }

        LogManager.record(.info, category: "Audio", "جاري استخراج/تحويل الصوت إلى M4A...")

        return try await withCheckedThrowingContinuation { continuation in
            exportSession.exportAsynchronously {
                switch exportSession.status {
                case .completed:
                    LogManager.record(.success, category: "Audio", "تم التصدير إلى M4A بنجاح")
                    continuation.resume(returning: outURL)
                case .failed:
                    let msg = exportSession.error?.localizedDescription ?? "خطأ غير معروف"
                    LogManager.record(.error, category: "Audio", "فشل التصدير: \(msg)")
                    continuation.resume(throwing: AudioProcessorError.exportFailed(msg))
                case .cancelled:
                    continuation.resume(throwing: AudioProcessorError.exportFailed("تم إلغاء العملية"))
                default:
                    continuation.resume(throwing: AudioProcessorError.exportFailed("حالة غير متوقعة"))
                }
            }
        }
    }

    // MARK: - Convert Any Audio to 16-bit PCM WAV (with optional Peak Normalization)
    static func convertToWAV(
        inputURL: URL,
        normalize: Bool = false,
        targetSampleRate: Double = 44100.0
    ) async throws -> URL {
        return try await Task.detached(priority: .userInitiated) {
            let inFile = try AVAudioFile(forReading: inputURL)
            let inFormat = inFile.processingFormat
            let outChannels: AVAudioChannelCount = 1

            guard let processFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: targetSampleRate,
                channels: outChannels,
                interleaved: false
            ) else {
                throw AudioProcessorError.converterFailed("تعذر إنشاء صيغة PCM الهدف")
            }

            guard let converter = AVAudioConverter(from: inFormat, to: processFormat) else {
                throw AudioProcessorError.converterFailed("تعذر إنشاء محوّل الصوت AVAudioConverter")
            }

            let ratio = targetSampleRate / max(1.0, inFormat.sampleRate)
            let estimatedFrames = AVAudioFrameCount(Double(inFile.length) * ratio) + 4096

            // Read and convert in chunks
            var allSamples: [Float] = []
            allSamples.reserveCapacity(Int(estimatedFrames))

            let readChunkSize: AVAudioFrameCount = 8192
            guard let readBuffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: readChunkSize),
                  let convertedChunk = AVAudioPCMBuffer(pcmFormat: processFormat, frameCapacity: AVAudioFrameCount(Double(readChunkSize) * ratio) + 1024) else {
                throw AudioProcessorError.converterFailed("تعذر حجز ذاكرة التحويل")
            }

            var reachedEOF = false
            while !reachedEOF {
                var conversionError: NSError?
                let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
                    if reachedEOF {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    do {
                        try inFile.read(into: readBuffer, frameCount: readChunkSize)
                        if readBuffer.frameLength == 0 {
                            reachedEOF = true
                            outStatus.pointee = .endOfStream
                            return nil
                        }
                        outStatus.pointee = .haveData
                        return readBuffer
                    } catch {
                        reachedEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                }

                convertedChunk.frameLength = 0
                let status = converter.convert(to: convertedChunk, error: &conversionError, withInputFrom: inputBlock)

                if let err = conversionError {
                    throw AudioProcessorError.converterFailed(err.localizedDescription)
                }

                if convertedChunk.frameLength > 0, let ptr = convertedChunk.floatChannelData?[0] {
                    let count = Int(convertedChunk.frameLength)
                    allSamples.append(contentsOf: UnsafeBufferPointer(start: ptr, count: count))
                }

                if status == .endOfStream || status == .error {
                    break
                }
            }

            // Optional Peak Normalization via Accelerate (vDSP)
            if normalize && !allSamples.isEmpty {
                var peak: Float = 0
                vDSP_maxmgv(allSamples, 1, &peak, vDSP_Length(allSamples.count))
                if peak > 0.0005 {
                    var gain: Float = 0.90 / peak
                    vDSP_vsmul(allSamples, 1, &gain, &allSamples, 1, vDSP_Length(allSamples.count))
                    LogManager.record(.info, category: "Audio", String(format: "تم توحيد مستوى الصوت (Normalization) | معامل التضخيم: %.2fx", gain))
                }
            }

            let outURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("CutieTemp", isDirectory: true)
                .appendingPathComponent("audio_\(UUID().uuidString.prefix(8)).wav")
            try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: outURL)

            let wavSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: targetSampleRate,
                AVNumberOfChannelsKey: Int(outChannels),
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]

            let outFile = try AVAudioFile(
                forWriting: outURL,
                settings: wavSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )

            // Write samples in chunks to stay memory-safe on iPhone
            let writeChunk = 32768
            var offset = 0
            while offset < allSamples.count {
                let count = min(writeChunk, allSamples.count - offset)
                guard let chunkBuf = AVAudioPCMBuffer(pcmFormat: processFormat, frameCapacity: AVAudioFrameCount(count)) else {
                    break
                }
                chunkBuf.frameLength = AVAudioFrameCount(count)
                if let dst = chunkBuf.floatChannelData?[0] {
                    allSamples.withUnsafeBufferPointer { srcPtr in
                        dst.update(from: srcPtr.baseAddress!.advanced(by: offset), count: count)
                    }
                }
                try outFile.write(from: chunkBuf)
                offset += count
            }

            return outURL
        }.value
    }

    // MARK: - Export to Chosen User Format (M4A or WAV)
    static func exportAudio(inputURL: URL, format: ExportFormat) async throws -> URL {
        switch format {
        case .m4a:
            return try await extractOrTrimToM4A(inputURL: inputURL)
        case .wav:
            return try await convertToWAV(inputURL: inputURL, normalize: false)
        }
    }

    // MARK: - Synthesize Text to Local WAV (AVSpeechSynthesizer)
    static func synthesizeTextToWAV(
        text: String,
        voiceIdentifier: String?,
        rate: Float = 0.48
    ) async throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AudioProcessorError.ttsFailed("يرجى كتابة نص أولاً")
        }

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CutieTemp", isDirectory: true)
            .appendingPathComponent("tts_\(UUID().uuidString.prefix(8)).wav")
        try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: outURL)

        LogManager.record(.info, category: "TTS", "جاري تحويل النص إلى صوت محلي (\(trimmed.count) حرف)...")

        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = 1.0

        if let id = voiceIdentifier, !id.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: id) {
            utterance.voice = voice
        } else if let arVoice = preferredArabicVoice() {
            utterance.voice = arVoice
        }

        return try await withCheckedThrowingContinuation { continuation in
            var audioFile: AVAudioFile?
            var hasResumed = false
            let lock = NSLock()

            // Keep strong reference to synthesizer during async callback
            var retainedSynth: AVSpeechSynthesizer? = synthesizer

            synthesizer.write(utterance) { buffer in
                lock.lock()
                defer { lock.unlock() }
                if hasResumed { return }

                guard let pcmBuffer = buffer as? AVAudioPCMBuffer else {
                    hasResumed = true
                    retainedSynth = nil
                    continuation.resume(throwing: AudioProcessorError.ttsFailed("نوع بيانات صوتي غير مدعوم"))
                    return
                }

                if pcmBuffer.frameLength == 0 {
                    // Synthesis completed
                    audioFile = nil
                    hasResumed = true
                    retainedSynth = nil
                    if FileManager.default.fileExists(atPath: outURL.path) {
                        LogManager.record(.success, category: "TTS", "تم توليد الصوت من النص بنجاح")
                        continuation.resume(returning: outURL)
                    } else {
                        continuation.resume(throwing: AudioProcessorError.ttsFailed("لم ينتج صوت عن النص، تأكد من تثبيت صوت عربي في إعدادات آبل"))
                    }
                    return
                }

                do {
                    if audioFile == nil {
                        audioFile = try AVAudioFile(
                            forWriting: outURL,
                            settings: pcmBuffer.format.settings,
                            commonFormat: pcmBuffer.format.commonFormat,
                            interleaved: pcmBuffer.format.isInterleaved
                        )
                    }
                    try audioFile?.write(from: pcmBuffer)
                } catch {
                    audioFile = nil
                    hasResumed = true
                    retainedSynth = nil
                    continuation.resume(throwing: AudioProcessorError.ttsFailed(error.localizedDescription))
                }
            }
            _ = retainedSynth
        }
    }

    static func availableVoices() -> [AVSpeechSynthesisVoice] {
        let all = AVSpeechSynthesisVoice.speechVoices()
        let arabic = all.filter { $0.language.lowercased().hasPrefix("ar") }
        let english = all.filter { $0.language.lowercased().hasPrefix("en") }
        return arabic + Array(english.prefix(6))
    }

    static func preferredArabicVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        return voices.first(where: { $0.language == "ar-SA" && $0.quality == .enhanced })
            ?? voices.first(where: { $0.language == "ar-SA" })
            ?? voices.first(where: { $0.language.hasPrefix("ar") })
            ?? AVSpeechSynthesisVoice(language: "ar-SA")
    }
}

// MARK: - Live Audio Recorder
@MainActor
final class AudioRecorderManager: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var normalizedPower: Float = 0
    @Published var lastRecordedURL: URL?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    func startRecording() async throws {
        let granted = await withCheckedContinuation { cont in
            AVAudioSession.sharedInstance().requestRecordPermission { ok in
                cont.resume(returning: ok)
            }
        }
        guard granted else {
            throw AudioProcessorError.micPermissionDenied
        }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CutieTemp", isDirectory: true)
            .appendingPathComponent("rec_\(UUID().uuidString.prefix(8)).wav")
        try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]

        let rec = try AVAudioRecorder(url: outURL, settings: settings)
        rec.isMeteringEnabled = true
        rec.prepareToRecord()
        rec.record()

        recorder = rec
        lastRecordedURL = outURL
        elapsedSeconds = 0
        isRecording = true
        LogManager.shared.log(.info, category: "Mic", "بدأ التسجيل الصوتي المباشر...")

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let rec = self.recorder, rec.isRecording else { return }
                rec.updateMeters()
                self.elapsedSeconds = rec.currentTime
                let db = rec.averagePower(forChannel: 0) // -160 .. 0
                let clamped = max(-55, min(0, db))
                self.normalizedPower = (clamped + 55) / 55
            }
        }
    }

    func stopRecording() -> URL? {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        normalizedPower = 0
        if let url = lastRecordedURL {
            LogManager.shared.log(.success, category: "Mic", "تم إيقاف التسجيل (المدة: \(Formatters.durationString(elapsedSeconds)))")
            return url
        }
        return nil
    }
}

// MARK: - Audio Playback Manager (Supports Single Playback & A/B Compare)
@MainActor
final class AudioPlayerManager: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = AudioPlayerManager()

    @Published var currentlyPlayingURL: URL?
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func togglePlay(url: URL) {
        if currentlyPlayingURL == url && isPlaying {
            pause()
            return
        }
        play(url: url)
    }

    func play(url: URL, seekTo: TimeInterval = 0) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            if seekTo > 0 && seekTo < p.duration {
                p.currentTime = seekTo
            }
            p.play()

            player = p
            currentlyPlayingURL = url
            duration = p.duration
            currentTime = p.currentTime
            isPlaying = true

            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let p = self.player else { return }
                    self.currentTime = p.currentTime
                    self.isPlaying = p.isPlaying
                }
            }
        } catch {
            LogManager.shared.log(.error, category: "Player", "تعذر تشغيل الصوت: \(error.localizedDescription)")
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
        currentlyPlayingURL = nil
        currentTime = 0
        duration = 0
    }

    func seek(to time: TimeInterval) {
        guard let p = player else { return }
        p.currentTime = max(0, min(time, p.duration))
        currentTime = p.currentTime
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.currentTime = 0
            self.timer?.invalidate()
            self.timer = nil
        }
    }
}
