import SwiftUI

struct LogsAndSettingsView: View {
    @ObservedObject var studioVM: StudioViewModel
    @ObservedObject private var logger = LogManager.shared
    @ObservedObject private var storage = StorageManager.shared

    @State private var selectedFilter: LogLevel? = nil

    private var filteredEntries: [LogEntry] {
        guard let filter = selectedFilter else { return logger.entries.reversed() }
        return logger.entries.reversed().filter { $0.level == filter }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CutieTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        // 1. Hugging Face Space Configuration
                        GlassCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("إعدادات خادم Seed-VC (Hugging Face)", systemImage: "server.rack")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.white)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("رابط المساحة (Space URL)")
                                        .font(.caption)
                                        .foregroundColor(CutieTheme.secondaryText)
                                    TextField("https://plachta-seed-vc.hf.space", text: $studioVM.spaceURL)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .keyboardType(.URL)
                                        .padding(10)
                                        .background(Color.white.opacity(0.08))
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("نقطة الاتصال API (اتركها فارغة للاكتشاف التلقائي)")
                                        .font(.caption)
                                        .foregroundColor(CutieTheme.secondaryText)
                                    TextField("تلقائي (مثال: /predict)", text: $studioVM.apiEndpoint)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(10)
                                        .background(Color.white.opacity(0.08))
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("مفتاح Hugging Face Token (اختياري لزيادة الحصة المجانية)")
                                        .font(.caption)
                                        .foregroundColor(CutieTheme.secondaryText)
                                    SecureField("hf_xxxxxxxxxxxxxxxxx", text: $studioVM.hfToken)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(10)
                                        .background(Color.white.opacity(0.08))
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }

                                HStack(spacing: 10) {
                                    Button {
                                        studioVM.testSpaceConnection()
                                    } label: {
                                        HStack {
                                            if studioVM.isTestingConnection {
                                                ProgressView().tint(.white)
                                            } else {
                                                Image(systemName: "antenna.radiowaves.left.and.right")
                                            }
                                            Text("فحص الاتصال")
                                                .font(.caption.bold())
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(CutieTheme.accentGradient)
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .disabled(studioVM.isTestingConnection)

                                    Button {
                                        studioVM.spaceURL = SeedVCClient.defaultSpaceURL
                                        studioVM.apiEndpoint = ""
                                    } label: {
                                        Text("الافتراضي")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(Color.white.opacity(0.10))
                                            .foregroundColor(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                }

                                if let msg = studioVM.connectionStatusMessage {
                                    Text(msg)
                                        .font(.caption)
                                        .foregroundColor(msg.contains("نجاح") ? .green : .orange)
                                }
                            }
                        }

                        // 2. Storage Management Card
                        GlassCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("مساحة التخزين المستخدمة")
                                        .font(.subheadline.bold())
                                        .foregroundColor(.white)
                                    Text("\(storage.voices.count) أصوات • \(storage.outputs.count) مخرجات • \(storage.totalStorageSizeText)")
                                        .font(.caption)
                                        .foregroundColor(CutieTheme.secondaryText)
                                }
                                Spacer()
                                Button("تنظيف المؤقت") {
                                    storage.clearTempFiles()
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.10))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                            }
                        }

                        // 3. Live Diagnostics & Log Console
                        GlassCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Label("سجل الأحداث واكتشاف الأخطاء (Live Log)", systemImage: "terminal.fill")
                                        .font(.subheadline.bold())
                                        .foregroundColor(.white)
                                    Spacer()
                                    Button {
                                        logger.copyToClipboard()
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .foregroundColor(.pink)
                                    }
                                    Button {
                                        logger.clear()
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundColor(.red)
                                    }
                                }

                                // Filter Chips
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        filterChip(title: "الكل (\(logger.entries.count))", level: nil)
                                        ForEach(LogLevel.allCases, id: \.self) { lvl in
                                            filterChip(title: lvl.rawValue, level: lvl)
                                        }
                                    }
                                }

                                // Console Entries
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(filteredEntries) { entry in
                                        HStack(alignment: .top, spacing: 6) {
                                            Text(entry.formattedTime)
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.45))

                                            Text(entry.level.rawValue)
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundColor(colorForLevel(entry.level))
                                                .frame(width: 34, alignment: .leading)

                                            Text("[\(entry.category)] \(entry.message)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.9))
                                                .textSelection(.enabled)
                                        }
                                        .padding(.vertical, 3)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.black.opacity(0.45))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        // App Info Footer
                        Text("Cutie Studio v1.0.0 — مصمم لـ iPhone 13 Pro Max (iOS 16.6 • Dopamine Rootless / Roothide)")
                            .font(.caption2)
                            .foregroundColor(CutieTheme.secondaryText)
                            .padding(.bottom, 16)
                    }
                    .padding()
                }
            }
            .navigationTitle("السجل والإعدادات")
        }
    }

    private func filterChip(title: String, level: LogLevel?) -> some View {
        let isSelected = selectedFilter == level
        return Button {
            selectedFilter = level
        } label: {
            Text(title)
                .font(.caption2.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.pink.opacity(0.35) : Color.white.opacity(0.08))
                .foregroundColor(.white)
                .clipShape(Capsule())
        }
    }

    private func colorForLevel(_ level: LogLevel) -> Color {
        switch level {
        case .info: return .cyan
        case .network: return .purple
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}
