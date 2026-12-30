import SwiftUI

struct OutputsLibraryView: View {
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var player = AudioPlayerManager.shared

    @State private var searchText = ""
    @State private var shareURL: URL?
    @State private var comparingOutput: GeneratedOutput?
    @State private var convertingId: UUID?

    private var filteredOutputs: [GeneratedOutput] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return storage.outputs
        }
        return storage.outputs.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            $0.voiceName.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        if filteredOutputs.isEmpty {
                            EmptyStateCard(
                                icon: "music.note.list",
                                title: "لا توجد مخرجات محفوظة بعد",
                                message: "كل صوت تقوم باستنساخه سيُحفظ هنا تلقائياً مع تاريخ الإنشاء والصيغة والمدة، ويمكنك تشغيله أو تحويل صيغته أو مشاركته في أي وقت."
                            )
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredOutputs) { output in
                                    outputCard(output)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("المخرجات المحفوظة")
            .searchable(text: $searchText, prompt: "ابحث في المخرجات...")
            .sheet(isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let url = shareURL {
                    ShareSheet(items: [url])
                }
            }
            .sheet(item: $comparingOutput) { output in
                ABCompareSheet(output: output)
            }
        }
    }

    private func outputCard(_ output: GeneratedOutput) -> some View {
        let outURL = storage.url(for: output)
        let isPlaying = player.currentlyPlayingURL == outURL && player.isPlaying
        let hasOriginal = storage.originalSourceURL(for: output) != nil

        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Button {
                        player.togglePlay(url: outURL)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isPlaying ? CutieTheme.accentGradient : LinearGradient(colors: [Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                                .frame(width: 46, height: 46)
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .foregroundColor(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(output.title)
                            .font(.headline)
                            .foregroundColor(.white)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            BadgePill(text: output.format.rawValue, color: .pink)
                            BadgePill(text: output.formattedDuration, color: .purple, icon: "clock")
                            BadgePill(text: output.formattedSize, color: .cyan)
                            BadgePill(text: output.inputKind, color: .mint)
                        }

                        Text("الصوت: \(output.voiceName) • \(output.formattedDate)")
                            .font(.caption2)
                            .foregroundColor(CutieTheme.secondaryText)
                    }
                    Spacer()
                }

                if isPlaying && player.duration > 0 {
                    ProgressView(value: player.currentTime, total: player.duration)
                        .tint(.pink)
                }

                Divider().background(Color.white.opacity(0.1))

                HStack(spacing: 8) {
                    Button {
                        shareURL = outURL
                    } label: {
                        Label("مشاركة / حفظ", systemImage: "square.and.arrow.up")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(CutieTheme.accentGradient)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if hasOriginal {
                        Button {
                            comparingOutput = output
                        } label: {
                            Label("مقارنة A/B", systemImage: "arrow.left.arrow.right")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.purple.opacity(0.28))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    // Convert to the other format on demand (M4A <-> WAV)
                    let altFormat: ExportFormat = output.format == .m4a ? .wav : .m4a
                    Button {
                        exportAlternateFormat(output: output, target: altFormat)
                    } label: {
                        if convertingId == output.id {
                            ProgressView().tint(.white).padding(.horizontal, 10)
                        } else {
                            Text(altFormat.rawValue)
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.10))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    Button(role: .destructive) {
                        if player.currentlyPlayingURL == outURL { player.stop() }
                        storage.deleteOutput(output)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .padding(8)
                            .background(Color.red.opacity(0.18))
                            .foregroundColor(.red)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private func exportAlternateFormat(output: GeneratedOutput, target: ExportFormat) {
        convertingId = output.id
        Task {
            do {
                let src = storage.url(for: output)
                let converted = try await AudioProcessor.exportAudio(inputURL: src, format: target)
                shareURL = converted
            } catch {
                LogManager.shared.log(.error, category: "Export", error.localizedDescription)
            }
            convertingId = nil
        }
    }
}

struct ABCompareSheet: View {
    let output: GeneratedOutput
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var player = AudioPlayerManager.shared
    @State private var listenToOriginal = false

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()
                VStack(spacing: 22) {
                    Text(output.title)
                        .font(.headline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)

                    Picker("اختر المقطع", selection: $listenToOriginal) {
                        Text("الصوت المستنسخ (النتيجة)").tag(false)
                        Text("الصوت الأصلي (قبل التحويل)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: listenToOriginal) { _ in
                        if player.isPlaying {
                            playActive()
                        }
                    }

                    let activeURL = currentURL()
                    let isPlaying = player.currentlyPlayingURL == activeURL && player.isPlaying

                    Button {
                        player.togglePlay(url: activeURL)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(CutieTheme.accentGradient)
                                .frame(width: 80, height: 80)
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.title)
                                .foregroundColor(.white)
                        }
                    }

                    if player.duration > 0 {
                        HStack {
                            Text(Formatters.durationString(player.currentTime))
                            Spacer()
                            Text(Formatters.durationString(player.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundColor(CutieTheme.secondaryText)
                        .padding(.horizontal)
                    }
                }
                .padding()
            }
            .navigationTitle("مقارنة قبل وبعد (A/B)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        player.stop()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func currentURL() -> URL {
        if listenToOriginal, let orig = storage.originalSourceURL(for: output) {
            return orig
        }
        return storage.url(for: output)
    }

    private func playActive() {
        player.play(url: currentURL())
    }
}
