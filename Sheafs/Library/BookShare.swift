import SwiftUI

/// Sharing a book's EPUB from its library menu: a copy of the stored file, byte for byte (so its
/// sync key is the same wherever it goes), under a name made from the title.
enum BookShare {
    /// Holds the last copy shared: emptied before the next share and at launch, NOT when the share
    /// sheet closes. The sheet can be gone before the file is read (Messages opens after it, an
    /// AirDrop may still wait to be accepted).
    static let folder = FileManager.default.temporaryDirectory.appending(path: "SharedBooks", directoryHint: .isDirectory)

    nonisolated enum ShareError: LocalizedError {
        case missingFile(title: String)

        var errorDescription: String? {
            switch self {
            case .missingFile(let title): "The file for “\(title)” is no longer on this device."
            }
        }
    }

    /// Copies `book`'s file for the share sheet (a clone on APFS: instant, whatever the size).
    static func prepare(_ book: Book, in library: LibraryStore) throws -> URL {
        clear()
        let stored = library.fileURL(for: book)
        guard FileManager.default.fileExists(atPath: stored.path(percentEncoded: false)) else {
            throw ShareError.missingFile(title: book.title)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: fileName(title: book.title, id: book.id), directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: stored, to: copy)
        return copy
    }

    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// `Title.epub`, with no slashes or colons, no leading dot (a hidden file) and at most 200 bytes
    /// of UTF-8 (file systems stop at 255, and a receiver may add " 2").
    nonisolated static func fileName(title: String, id: UUID) -> String {
        // A book whose EPUB names no title is titled after its stored file (`LibraryStore.stage`).
        let title = title.hasPrefix(id.uuidString) ? "" : title
        var name = (AnnotationExport.Credit.clean(title) ?? "").replacing(": ", with: " - ")
        // By scalar: "/" with a combining mark on it is not the Character "/".
        name = String(String.UnicodeScalarView(name.unicodeScalars.map { "/\\:".unicodeScalars.contains($0) ? "-" : $0 }))
        name = String(name.drop { $0 == "." || $0 == " " })
        while name.utf8.count > 200 - ".epub".utf8.count { name.removeLast() }
        return (AnnotationExport.Credit.clean(name) ?? "Untitled") + ".epub"
    }
}

/// The system share sheet for the copy `BookShare` made.
struct BookShareSheet: UIViewControllerRepresentable, Identifiable {
    let file: URL
    var id: URL { file }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}
