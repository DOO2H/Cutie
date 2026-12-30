import SwiftUI
import PhotosUI

struct StudioView: View {
    @ObservedObject var vm: StudioViewModel
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var player = AudioPlayerManager.shared
    @StateObject private var recorder = AudioRecorderManager()
    @Binding var selectedTab: Int

    @State private var showSourceDocPicker = false
    @State private var pickedSourceVideo: PhotosPickerItem?
    @State private var showAdvancedOptions = false
    @State private var shareURL: URL?
    @State private var compareShowOriginal = false
    @State private var recorderError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // 1. Target / Reference Voice Card
                        referenceVoiceCard

                        // 2. Source Input Card (Dual Mode: Record/File OR Text-to-Speech)
                        sourceInputCard

                        // 3. Quality Presets & Seed-VC Options + Export Format
                        settingsCard

                        // 4. Primary Convert Action & Live Progress Card
                        actionAndProgressCard

                        // 5. Latest Result + A/B Compare Card
                        if let output = vm.latestOutput {
                            latestResultCard(output)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Cutie Studio")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        selectedTab = 3
                    } label: {
                        Image(systemName: "terminal.fill")
                            .foregroundStyle(CutieTheme.accentGradient)
                    }
                }
            }
            .sheet(isPresented: $showSourceDocPicker) {
                MediaDocumentPicker { url in
                    Task {
                        let ext = url.pathExtension.lowercased()
                        let isVid = ["mp4", "mov", "m4v"].contains(ext)
                        do {
                            let ready = isVid ? try await AudioProcessor.extractOrTrimToM4A(inputURL: url) : url
                            await vm.setSourceAudio(url: ready, label: url.lastPathComponent, kind: isVid ? "فيديو" : "ملف صوتي")
                        } catch {
                            LogManager.shared.log(.error, category: "Studio", error.localizedDescription)
                        }
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let url = shareURL {
                    ShareSheet(items: [url])
                }
            }
            .onChange(of: pickedSourceVideo) { item in
                guard let item else { return }
                Task {
                    do {
                        if let vid = try await item.loadTransferable(type: VideoTransferable.self) {
                            let m4a = try await AudioProcessor.extractOrTrimToM4A(inputURL: vid.url)
                            await vm.setSourceAudio(url: m4a, label: "صوت من فيديو", kind: "فيديو")
                        }
                    } catch {
                        LogManager.shared.log(.error, category: "Studio", error.localizedDescription)
                    }
                    pickedSourceVideo = nil
                }
            }
        }
    }

    // MARK: - 1. Reference Voice Selector Card
    private var referenceVoiceCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("1. الصوت المستهدف (للنسخ)", systemImage: "person.wave.2.fill")
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                    Spacer()
                    Button("مكتبة الأصوات") {
                        selectedTab = 1
                    }
                    .font(.caption.bold())
                    .foregroundColor(.pink)
                }

                if let voice = vm.selectedVoice {
                    HStack(spacing: 12) {
                        Button {
                            player.togglePlay(url: storage.url(for: voice))
                        } label: {
                            let isPlaying = player.currentlyPlayingURL == storage.url(for: voice) && player.isPlaying
                            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(CutieTheme.accentGradient)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(voice.name)
                                .font(.headline)
                                .foregroundColor(.white)
                            HStack(spacing: 6) {
                                BadgePill(text: voice.formattedDuration, color: .purple)
                                BadgePill(text: voice.format, color: .pink)
                                BadgePill(text: voice.sourceKind, color: .cyan)
                            }
                        }

                        Spacer()

                        if storage.voices.count > 1 {
                            Menu {
                                ForEach(storage.voices) { v in
                                    Button {
                                        vm.selectedVoiceId = v.id
                                    } label: {
                                        HStack {
                                            Text("\(v.name) (\(v.formattedDuration))")
                                            if v.id == voice.id { Image(systemName: "checkmark") }
                                        }
                                    }
                                }
                            } label: {
                                Text("تغيير")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.12))
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                } else {
                    Button {
                        selectedTab = 1
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                            Text("أضف أول صوت مستهدف (من فيديو أو ملف صوتي)")
                                .font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.purple.opacity(0.22))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - 2. Source Input Card (Both Voice & Text Supported!)
    private var sourceInputCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("2. كلامك المراد تحويله", systemImage: "waveform.path")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)

                Picker("طريقة الإدخال", selection: $vm.inputMode) {
                    ForEach(SourceInputMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.icon).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if vm.inputMode == .recordOrFile {
                    VStack(spacing: 12) {
                        Text("التسجيل بصوتك يحافظ على اللهجة الخليجية/العربية والانفعالات بنسبة مطابقة عالية جداً.")
                            .font(.caption)
                            .foregroundColor(CutieTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        // Live Mic Recorder
                        HStack(spacing: 14) {
                            Button {
                                if recorder.isRecording {
                                    if let url = recorder.stopRecording() {
                                        Task {
                                            await vm.setSourceAudio(url: url, label: "تسجيل مباشر", kind: "تسجيل مباشر")
                                        }
                                    }
                                } else {
                                    recorderError = nil
                                    Task {
                                        do {
                                            try await recorder.startRecording()
                                        } catch {
                                            recorderError = error.localizedDescription
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                        .font(.title2)
                                    Text(recorder.isRecording ? "إيقاف (\(Formatters.durationString(recorder.elapsedSeconds)))" : "تسجيل مباشر")
                                        .font(.subheadline.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(recorder.isRecording ? Color.red.opacity(0.85) : Color.pink.opacity(0.28))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            Button {
                                showSourceDocPicker = true
                            } label: {
                                VStack(spacing: 2) {
                                    Image(systemName: "folder.fill")
                                    Text("ملف")
                                        .font(.caption2.bold())
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.10))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            PhotosPicker(selection: $pickedSourceVideo, matching: .videos) {
                                VStack(spacing: 2) {
                                    Image(systemName: "film")
                                    Text("فيديو")
                                        .font(.caption2.bold())
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.10))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        if recorder.isRecording {
                            LiveWaveformMeter(power: recorder.normalizedPower, isActive: true)
                        }

                        if let err = recorderError {
                            Text(err).font(.caption).foregroundColor(.red)
                        }

                        if let srcURL = vm.sourceAudioURL {
                            HStack(spacing: 10) {
                                Button {
                                    player.togglePlay(url: srcURL)
                                } label: {
                                    let playing = player.currentlyPlayingURL == srcURL && player.isPlaying
                                    Image(systemName: playing ? "pause.fill" : "play.fill")
                                        .foregroundColor(.white)
                                        .padding(8)
                                        .background(Color.purple.opacity(0.4))
                                        .clipShape(Circle())
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(vm.sourceAudioLabel)
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text("المدة: \(Formatters.durationString(vm.sourceAudioDuration)) • جاهز للتحويل")
                                        .font(.caption2)
                                        .foregroundColor(.green)
                                }
                                Spacer()
                                Button {
                                    vm.clearSourceAudio()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(CutieTheme.secondaryText)
                                }
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                } else {
                    // Text-to-Speech Mode
                    VStack(alignment: .leading, spacing: 10) {
                        Text("اكتب الجملة وسيقوم التطبيق بتوليدها محلياً ثم تحويلها عبر Seed-VC لتطابق الصوت المرجعي.")
                            .font(.caption)
                            .foregroundColor(CutieTheme.secondaryText)

                        ZStack(alignment: .topLeading) {
                            if vm.inputText.isEmpty {
                                Text("اكتب كلامك هنا...")
                                    .foregroundColor(.white.opacity(0.35))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                            }
                            TextEditor(text: $vm.inputText)
                                .scrollContentBackground(.hidden)
                                .foregroundColor(.white)
                                .frame(minHeight: 96)
                                .padding(6)
                        }
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        // iOS Voice Picker for TTS
                        let voices = AudioProcessor.availableVoices()
                        if !voices.isEmpty {
                            HStack {
                                Text("قارئ النص:")
                                    .font(.caption)
                                    .foregroundColor(CutieTheme.secondaryText)
                                Spacer()
                                Picker("قارئ النص", selection: $vm.settings.ttsVoiceIdentifier) {
                                    Text("تلقائي (عربي)").tag("")
                                    ForEach(voices, id: \.identifier) { v in
                                        Text("\(v.name) (\(v.language))").tag(v.identifier)
                                    }
                                }
                                .tint(.pink)
                            }
                        }

                        HStack {
                            Text("سرعة القراءة")
                                .font(.caption)
                                .foregroundColor(CutieTheme.secondaryText)
                            Slider(value: $vm.settings.ttsSpeechRate, in: 0.35...0.60)
                                .tint(.purple)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. Quality Presets, Export Format & Advanced Seed-VC Tuning
    private var settingsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("3. الجودة وصيغة التصدير", systemImage: "slider.horizontal.3")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)

                // Quality Presets
                HStack(spacing: 8) {
                    ForEach(QualityPreset.allCases) { preset in
                        let selected = vm.settings.preset == preset
                        Button {
                            vm.applyPreset(preset)
                        } label: {
                            VStack(spacing: 3) {
                                Text(preset.title)
                                    .font(.caption.bold())
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .opacity(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(selected ? CutieTheme.accentGradient : LinearGradient(colors: [Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                // Export Format Selector (M4A vs WAV)
                VStack(alignment: .leading, spacing: 6) {
                    Text("صيغة الملف الناتج")
                        .font(.caption)
                        .foregroundColor(CutieTheme.secondaryText)

                    HStack(spacing: 8) {
                        ForEach(ExportFormat.allCases) { fmt in
                            let selected = vm.settings.exportFormat == fmt
                            Button {
                                vm.settings.exportFormat = fmt
                            } label: {
                                HStack {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    Text(fmt.displayTitle)
                                        .font(.caption.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(selected ? Color.purple.opacity(0.35) : Color.white.opacity(0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? Color.pink : Color.clear, lineWidth: 1)
                                )
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    Text(vm.settings.exportFormat.subtitle)
                        .font(.caption2)
                        .foregroundColor(CutieTheme.secondaryText)
                }

                // Collapsible Advanced Seed-VC Parameters
                DisclosureGroup(isExpanded: $showAdvancedOptions) {
                    VStack(spacing: 12) {
                        Divider().background(Color.white.opacity(0.1))

                        // Diffusion Steps
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("خطوات المعالجة (Diffusion Steps)")
                                Spacer()
                                Text("\(vm.settings.diffusionSteps)").bold().foregroundColor(.pink)
                            }
                            .font(.caption)
                            .foregroundColor(.white)
                            Slider(value: Binding(
                                get: { Double(vm.settings.diffusionSteps) },
                                set: { vm.settings.diffusionSteps = Int($0) }
                            ), in: 10...60, step: 1)
                            .tint(.pink)
                        }

                        // Inference CFG Rate
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("قوة مطابقة الصوت (CFG Rate)")
                                Spacer()
                                Text(String(format: "%.2f", vm.settings.inferenceCfgRate)).bold().foregroundColor(.purple)
                            }
                            .font(.caption)
                            .foregroundColor(.white)
                            Slider(value: $vm.settings.inferenceCfgRate, in: 0.0...1.0, step: 0.05)
                                .tint(.purple)
                        }

                        // Length Adjust
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("سرعة الكلام (Length Adjust)")
                                Spacer()
                                Text(String(format: "%.2fx", vm.settings.lengthAdjust)).bold().foregroundColor(.cyan)
                            }
                            .font(.caption)
                            .foregroundColor(.white)
                            Slider(value: $vm.settings.lengthAdjust, in: 0.7...1.3, step: 0.05)
                                .tint(.cyan)
                        }

                        // Pitch Shift
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("تعديل الطبقة (Pitch Shift)")
                                Spacer()
                                Text("\(vm.settings.pitchShift) semitones").bold().foregroundColor(.mint)
                            }
                            .font(.caption)
                            .foregroundColor(.white)
                            Slider(value: Binding(
                                get: { Double(vm.settings.pitchShift) },
                                set: { vm.settings.pitchShift = Int($0) }
                            ), in: -12...12, step: 1)
                            .tint(.mint)
                        }

                        Toggle("تفعيل تتبع النغمة (F0 Condition)", isOn: $vm.settings.f0Condition)
                            .font(.caption)
                            .foregroundColor(.white)
                            .tint(.pink)

                        Toggle("موازنة الطبقة تلقائياً (Auto F0 Adjust)", isOn: $vm.settings.autoF0Adjust)
                            .font(.caption)
                            .foregroundColor(.white)
                            .tint(.purple)

                        Toggle("توحيد مستوى الصوت قبل الرفع (Normalize)", isOn: $vm.settings.normalizeBeforeSend)
                            .font(.caption)
                            .foregroundColor(.white)
                            .tint(.cyan)
                    }
                    .padding(.top, 8)
                } label: {
                    Text("خيارات Seed-VC المتقدمة (Diffusion / Pitch / F0)")
                        .font(.caption.bold())
                        .foregroundColor(.purple)
                }
            }
        }
    }

    // MARK: - 4. Action Button & Progress Card
    private var actionAndProgressCard: some View {
        VStack(spacing: 12) {
            if vm.stage.isActive {
                GlassCard {
                    VStack(spacing: 12) {
                        HStack {
                            ProgressView().tint(.pink)
                            Text(vm.stage.statusText)
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(Int(vm.stage.progressValue * 100))%")
                                .font(.caption.monospacedDigit().bold())
                                .foregroundColor(.pink)
                        }

                        ProgressView(value: vm.stage.progressValue)
                            .tint(.pink)

                        Button(role: .destructive) {
                            vm.cancelConversion()
                        } label: {
                            Text("إلغاء العملية")
                                .font(.caption.bold())
                                .foregroundColor(.red)
                        }
                    }
                }
            } else {
                Button {
                    vm.startConversion()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.title3)
                        Text("ابدأ استنساخ وتحويل الصوت")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(CutieTheme.accentGradient)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: Color.pink.opacity(0.35), radius: 12, y: 5)
                }

                if case .failed(let message) = vm.stage {
                    GlassCard {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("تعذر إكمال التحويل")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.red)
                                Text(message)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.85))
                                Button("فتح السجل لمعرفة التفاصيل") {
                                    selectedTab = 3
                                }
                                .font(.caption.bold())
                                .foregroundColor(.pink)
                                .padding(.top, 2)
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 5. Latest Result + A/B Compare Card
    private func latestResultCard(_ output: GeneratedOutput) -> some View {
        let outURL = storage.url(for: output)
        let origURL = storage.originalSourceURL(for: output)
        let activeURL = (compareShowOriginal && origURL != nil) ? origURL! : outURL
        let isPlaying = player.currentlyPlayingURL == activeURL && player.isPlaying

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("النتيجة الجاهزة", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.bold())
                        .foregroundColor(.green)
                    Spacer()
                    BadgePill(text: output.format.rawValue, color: .pink)
                    BadgePill(text: output.formattedDuration, color: .purple)
                }

                Text(output.title)
                    .font(.headline)
                    .foregroundColor(.white)

                // A/B Compare Toggle
                if origURL != nil {
                    Picker("مقارنة", selection: $compareShowOriginal) {
                        Text("الصوت المستنسخ (بعد)").tag(false)
                        Text("صوتك الأصلي (قبل)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: compareShowOriginal) { _ in
                        player.stop()
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        player.togglePlay(url: activeURL)
                    } label: {
                        HStack {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            Text(isPlaying ? "إيقاف مؤقت" : "تشغيل")
                                .font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.purple.opacity(0.35))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        shareURL = outURL
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("حفظ / مشاركة")
                                .font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CutieTheme.accentGradient)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }
}
