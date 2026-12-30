import SwiftUI
import PhotosUI

struct VoicesLibraryView: View {
    @ObservedObject var studioVM: StudioViewModel
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var player = AudioPlayerManager.shared
    @StateObject private var recorder = AudioRecorderManager()
    @Binding var selectedTab: Int

    @State private var searchText = ""
    @State private var showDocPicker = false
    @State private var pickedVideoItem: PhotosPickerItem?
    @State private var showAddVoiceNameAlert = false
    @State private var pendingVoiceURL: URL?
    @State private var pendingSourceKind = "ملف صوتي"
    @State private var newVoiceName = ""
    @State private var isImporting = false
    @State private var importError: String?
    @State private var voiceToTrim: SavedVoice?
    @State private var voiceToRename: SavedVoice?
    @State private var renameText = ""
    @State private var showMicRecorderSheet = false

    private var filteredVoices: [SavedVoice] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return storage.voices
        }
        return storage.voices.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // Top Stats Summary Banner
                        HStack(spacing: 12) {
                            statBox(title: "الأصوات المحفوظة", value: "\(storage.voices.count)", icon: "waveform.circle.fill", color: .purple)
                            statBox(title: "الحجم الإجمالي", value: Formatters.fileSizeString(storage.voices.reduce(0) { $0 + $1.fileSizeBytes }), icon: "internaldrive.fill", color: .pink)
                        }

                        // Quick Import Actions Row
                        GlassCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("إضافة صوت مرجعي جديد للاستنساخ")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white)

                                HStack(spacing: 10) {
                                    PhotosPicker(selection: $pickedVideoItem, matching: .videos) {
                                        importActionButton(icon: "film.fill", title: "من فيديو", color: .pink)
                                    }

                                    Button {
                                        showDocPicker = true
                                    } label: {
                                        importActionButton(icon: "folder.fill", title: "ملف صوتي", color: .purple)
                                    }

                                    Button {
                                        showMicRecorderSheet = true
                                    } label: {
                                        importActionButton(icon: "mic.fill", title: "تسجيل عينة", color: .cyan)
                                    }
                                }

                                if isImporting {
                                    HStack(spacing: 8) {
                                        ProgressView().tint(.pink)
                                        Text("جاري استخراج وتجهيز الصوت...")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                    }
                                }

                                if let err = importError {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }
                            }
                        }

                        // Voices List
                        if filteredVoices.isEmpty {
                            EmptyStateCard(
                                icon: "waveform.badge.plus",
                                title: "لا توجد أصوات محفوظة بعد",
                                message: "ارفع فيديو من الألبوم أو ملف صوتي أو سجّل عينة مدتها 10–30 ثانية لتظهر هنا بجميع تفاصيلها وتستخدمها في الاستوديو فوراً."
                            )
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredVoices) { voice in
                                    voiceCard(voice)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("مكتبة الأصوات")
            .searchable(text: $searchText, prompt: "ابحث عن صوت محفوظ...")
            .sheet(isPresented: $showDocPicker) {
                MediaDocumentPicker { url in
                    handleImportedMedia(url: url, sourceKind: isVideoFile(url) ? "فيديو" : "ملف صوتي")
                }
            }
            .sheet(item: $voiceToTrim) { voice in
                TrimVoiceSheet(voice: voice)
            }
            .sheet(isPresented: $showMicRecorderSheet) {
                recordReferenceSheet
            }
            .onChange(of: pickedVideoItem) { newItem in
                guard let newItem else { return }
                isImporting = true
                importError = nil
                Task {
                    do {
                        if let video = try await newItem.loadTransferable(type: VideoTransferable.self) {
                            handleImportedMedia(url: video.url, sourceKind: "فيديو")
                        } else {
                            isImporting = false
                        }
                    } catch {
                        importError = "تعذر قراءة الفيديو: \(error.localizedDescription)"
                        isImporting = false
                    }
                    pickedVideoItem = nil
                }
            }
            .alert("تسمية الصوت الجديد", isPresented: $showAddVoiceNameAlert) {
                TextField("مثال: صوت الراوي الخليجي", text: $newVoiceName)
                Button("حفظ في المكتبة") {
                    finalizeSavePendingVoice()
                }
                Button("إلغاء", role: .cancel) {
                    pendingVoiceURL = nil
                }
            } message: {
                Text("أدخل اسماً واضحاً لسهولة اختياره لاحقاً في الاستوديو.")
            }
            .alert("إعادة تسمية الصوت", isPresented: Binding(
                get: { voiceToRename != nil },
                set: { if !$0 { voiceToRename = nil } }
            )) {
                TextField("الاسم الجديد", text: $renameText)
                Button("حفظ") {
                    if let v = voiceToRename {
                        storage.renameVoice(v, newName: renameText)
                    }
                    voiceToRename = nil
                }
                Button("إلغاء", role: .cancel) { voiceToRename = nil }
            }
        }
    }

    // MARK: - Voice Card UI
    private func voiceCard(_ voice: SavedVoice) -> some View {
        let isSelected = studioVM.selectedVoice?.id == voice.id
        let fileURL = storage.url(for: voice)
        let isThisPlaying = player.currentlyPlayingURL == fileURL && player.isPlaying

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    // Play / Pause Button
                    Button {
                        player.togglePlay(url: fileURL)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isThisPlaying ? CutieTheme.accentGradient : LinearGradient(colors: [Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                                .frame(width: 48, height: 48)
                            Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundColor(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(voice.name)
                                .font(.headline)
                                .foregroundColor(.white)
                                .lineLimit(1)

                            if isSelected {
                                BadgePill(text: "نشط", color: .green, icon: "checkmark.circle.fill")
                            }
                            Spacer()
                        }

                        // Rich Metadata Badges
                        HStack(spacing: 6) {
                            BadgePill(text: voice.formattedDuration, color: .purple, icon: "clock")
                            BadgePill(text: voice.format, color: .pink)
                            BadgePill(text: voice.formattedSize, color: .cyan)
                            if voice.isNormalized {
                                BadgePill(text: "منقى", color: .mint, icon: "sparkles")
                            }
                        }

                        HStack(spacing: 6) {
                            Label(voice.sourceKind, systemImage: voice.sourceKind == "فيديو" ? "film" : "waveform")
                            Text("•")
                            Text(voice.formattedDate)
                        }
                        .font(.caption2)
                        .foregroundColor(CutieTheme.secondaryText)
                    }
                }

                Divider().background(Color.white.opacity(0.1))

                // Action Bar
                HStack(spacing: 10) {
                    Button {
                        studioVM.selectedVoiceId = voice.id
                        selectedTab = 0
                    } label: {
                        Label(isSelected ? "محدد في الاستوديو" : "استخدام في الاستوديو", systemImage: "wand.and.stars")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(isSelected ? Color.green.opacity(0.25) : Color.purple.opacity(0.30))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Button {
                        voiceToTrim = voice
                    } label: {
                        Label("قص وتحسين", systemImage: "scissors")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.10))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Menu {
                        Button {
                            renameText = voice.name
                            voiceToRename = voice
                        } label: {
                            Label("إعادة تسمية", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            if player.currentlyPlayingURL == fileURL { player.stop() }
                            storage.deleteVoice(voice)
                        } label: {
                            Label("حذف الصوت", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle.fill")
                            .font(.title3)
                            .foregroundColor(CutieTheme.secondaryText)
                            .padding(4)
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(isSelected ? Color.pink.opacity(0.75) : Color.clear, lineWidth: 1.5)
        )
    }

    // MARK: - Helpers
    private func statBox(title: String, value: String, icon: String, color: Color) -> some View {
        GlassCard {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundColor(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(value)
                        .font(.headline.bold())
                        .foregroundColor(.white)
                    Text(title)
                        .font(.caption2)
                        .foregroundColor(CutieTheme.secondaryText)
                }
                Spacer()
            }
        }
    }

    private func importActionButton(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
            Text(title)
                .font(.caption.bold())
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.15))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var recordReferenceSheet: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()
                VStack(spacing: 24) {
                    Text("سجّل عينة صوتية نقية (10–30 ثانية)")
                        .font(.headline)
                        .foregroundColor(.white)

                    Text(Formatters.durationString(recorder.elapsedSeconds))
                        .font(.system(size: 46, weight: .bold, design: .monospaced))
                        .foregroundStyle(CutieTheme.accentGradient)

                    LiveWaveformMeter(power: recorder.normalizedPower, isActive: recorder.isRecording)

                    Button {
                        if recorder.isRecording {
                            if let url = recorder.stopRecording() {
                                pendingVoiceURL = url
                                pendingSourceKind = "تسجيل مباشر"
                                newVoiceName = "تسجيل \(storage.voices.count + 1)"
                                showMicRecorderSheet = false
                                showAddVoiceNameAlert = true
                            }
                        } else {
                            Task {
                                do {
                                    try await recorder.startRecording()
                                } catch {
                                    importError = error.localizedDescription
                                }
                            }
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(recorder.isRecording ? Color.red : Color.pink)
                                .frame(width: 82, height: 82)
                            Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                                .font(.title)
                                .foregroundColor(.white)
                        }
                    }

                    Text(recorder.isRecording ? "اضغط لإيقاف التسجيل وحفظ العينة" : "اضغط لبدء التسجيل")
                        .font(.caption)
                        .foregroundColor(CutieTheme.secondaryText)
                }
                .padding()
            }
            .navigationTitle("تسجيل عينة مرجعية")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") {
                        _ = recorder.stopRecording()
                        showMicRecorderSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func isVideoFile(_ url: URL) -> Bool {
        ["mp4", "mov", "m4v", "mkv"].contains(url.pathExtension.lowercased())
    }

    private func handleImportedMedia(url: URL, sourceKind: String) {
        isImporting = true
        importError = nil
        Task {
            do {
                let audioURL: URL
                if isVideoFile(url) || sourceKind == "فيديو" {
                    audioURL = try await AudioProcessor.extractOrTrimToM4A(inputURL: url)
                } else {
                    audioURL = url
                }
                pendingVoiceURL = audioURL
                pendingSourceKind = sourceKind
                newVoiceName = url.deletingPathExtension().lastPathComponent
                if newVoiceName.hasPrefix("picked_video_") || newVoiceName.hasPrefix("doc_") {
                    newVoiceName = "صوت \(storage.voices.count + 1)"
                }
                isImporting = false
                showAddVoiceNameAlert = true
            } catch {
                importError = error.localizedDescription
                isImporting = false
            }
        }
    }

    private func finalizeSavePendingVoice() {
        guard let url = pendingVoiceURL else { return }
        Task {
            do {
                let saved = try await storage.addVoice(
                    from: url,
                    name: newVoiceName,
                    sourceKind: pendingSourceKind
                )
                studioVM.selectedVoiceId = saved.id
            } catch {
                importError = error.localizedDescription
            }
            pendingVoiceURL = nil
        }
    }
}
