import SwiftUI

struct TrimVoiceSheet: View {
    let voice: SavedVoice
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var player = AudioPlayerManager.shared

    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 15
    @State private var applyNormalize: Bool = true
    @State private var isProcessing = false
    @State private var errorMessage: String?

    private var totalDuration: Double { max(1.0, voice.duration) }

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label(voice.name, systemImage: "waveform")
                                        .font(.headline)
                                        .foregroundColor(.white)
                                    Spacer()
                                    BadgePill(text: voice.formattedDuration, color: .purple)
                                }

                                Text("لأفضل نتيجة في Seed-VC يُنصح بأن تكون مدة العينة المرجعية بين 10 إلى 30 ثانية بدون موسيقى أو ضوضاء.")
                                    .font(.caption)
                                    .foregroundColor(CutieTheme.secondaryText)
                            }
                        }

                        GlassCard {
                            VStack(spacing: 16) {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("البداية")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                        Text(Formatters.durationString(startSeconds))
                                            .font(.title3.monospacedDigit().bold())
                                            .foregroundColor(.white)
                                    }
                                    Spacer()
                                    VStack {
                                        Text("المدة المختارة")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                        Text(Formatters.durationString(max(0, endSeconds - startSeconds)))
                                            .font(.title3.monospacedDigit().bold())
                                            .foregroundColor(.pink)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing) {
                                        Text("النهاية")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                        Text(Formatters.durationString(endSeconds))
                                            .font(.title3.monospacedDigit().bold())
                                            .foregroundColor(.white)
                                    }
                                }

                                if totalDuration > 1.5 {
                                    let maxStart = max(0.2, totalDuration - 1.0)
                                    let minEnd = min(totalDuration - 0.1, startSeconds + 0.9)

                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("نقطة البداية")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                        Slider(value: $startSeconds, in: 0...maxStart)
                                            .tint(.purple)
                                            .onChange(of: startSeconds) { newStart in
                                                if endSeconds < newStart + 1.0 {
                                                    endSeconds = min(totalDuration, newStart + 1.0)
                                                }
                                            }
                                    }

                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("نقطة النهاية")
                                            .font(.caption)
                                            .foregroundColor(CutieTheme.secondaryText)
                                        Slider(value: $endSeconds, in: minEnd...totalDuration)
                                            .tint(.pink)
                                    }
                                } else {
                                    Text("مدة العينة قصيرة (\(Formatters.durationString(totalDuration)))، يمكنك حفظ تحسين وتوحيد مستوى الصوت مباشرة.")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                }

                                HStack(spacing: 10) {
                                    Button {
                                        startSeconds = 0
                                        endSeconds = min(totalDuration, 20.0)
                                    } label: {
                                        Text("أول 20 ثانية")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(Color.purple.opacity(0.25))
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }

                                    Button {
                                        let url = storage.url(for: voice)
                                        player.play(url: url, seekTo: startSeconds)
                                    } label: {
                                        Label("معاينة من البداية", systemImage: "play.fill")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(Color.white.opacity(0.12))
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }

                        GlassCard {
                            Toggle(isOn: $applyNormalize) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("توحيد وتنقية مستوى الصوت (Normalize)")
                                        .font(.subheadline.bold())
                                        .foregroundColor(.white)
                                    Text("يرفع الصوت الضعيف تلقائياً لمستوى متوازن ونظيف قبل الحفظ")
                                        .font(.caption)
                                        .foregroundColor(CutieTheme.secondaryText)
                                }
                            }
                            .tint(.pink)
                        }

                        if let err = errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red)
                                .padding(.horizontal)
                        }

                        Button {
                            applyTrimAndSave()
                        } label: {
                            HStack {
                                if isProcessing {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "scissors")
                                }
                                Text(isProcessing ? "جاري المعالجة..." : "حفظ القص والتحسين")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CutieTheme.accentGradient)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .disabled(isProcessing)
                    }
                    .padding()
                }
            }
            .navigationTitle("قص وتحسين العينة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") {
                        player.stop()
                        dismiss()
                    }
                }
            }
            .onAppear {
                startSeconds = 0
                endSeconds = min(totalDuration, max(1.0, min(25.0, totalDuration)))
            }
        }
    }

    private func applyTrimAndSave() {
        isProcessing = true
        errorMessage = nil
        player.stop()
        Task {
            do {
                let original = storage.url(for: voice)
                let trimmed = try await AudioProcessor.extractOrTrimToM4A(
                    inputURL: original,
                    startTime: startSeconds,
                    endTime: endSeconds
                )
                let finalURL: URL
                if applyNormalize {
                    let normWAV = try await AudioProcessor.convertToWAV(inputURL: trimmed, normalize: true)
                    finalURL = try await AudioProcessor.extractOrTrimToM4A(inputURL: normWAV)
                } else {
                    finalURL = trimmed
                }
                try await storage.replaceVoiceFile(voiceId: voice.id, with: finalURL, isNormalized: applyNormalize)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isProcessing = false
        }
    }
}
