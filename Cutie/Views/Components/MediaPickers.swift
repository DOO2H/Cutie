import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import UIKit

// MARK: - Video Transferable for PhotosPicker
struct VideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("CutieTemp", isDirectory: true)
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let dest = tempDir.appendingPathComponent("picked_video_\(UUID().uuidString.prefix(8)).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

// MARK: - Document Picker (Audio & Video Files)
struct MediaDocumentPicker: UIViewControllerRepresentable {
    let allowedTypes: [UTType]
    let onPicked: (URL) -> Void

    init(allowedTypes: [UTType] = [.audio, .mpeg4Movie, .quickTimeMovie, .movie], onPicked: @escaping (URL) -> Void) {
        self.allowedTypes = allowedTypes
        self.onPicked = onPicked
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPicked: (URL) -> Void
        init(onPicked: @escaping (URL) -> Void) { self.onPicked = onPicked }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("CutieTemp", isDirectory: true)
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let localCopy = tempDir.appendingPathComponent("doc_\(UUID().uuidString.prefix(8)).\(ext)")
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                if FileManager.default.fileExists(atPath: localCopy.path) {
                    try FileManager.default.removeItem(at: localCopy)
                }
                try FileManager.default.copyItem(at: url, to: localCopy)
                onPicked(localCopy)
            } catch {
                LogManager.record(.error, category: "Picker", "فشل نسخ الملف المختار: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - iOS Native Share Sheet
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
