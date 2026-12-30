import Testing
import Foundation
import SheafsKit
@testable import Sheafs

private final class BundleMarker {}

/// Sharing a book's file from the library menu: the copy handed to the share sheet is the stored
/// EPUB byte for byte (so its sync key is the same on the other device), under a name made from the
/// title and never the stored UUID, and no copies pile up in the temporary folder.
struct BookShareTests {
    nonisolated static let id = UUID()

    static func imported(into store: LibraryStore) async throws -> Book {
        try await store.importBook(from: try #require(Bundle(for: BundleMarker.self).url(forResource: "alice-epub3", withExtension: "epub")))
    }

    static var copies: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: BookShare.folder.path(percentEncoded: false))) ?? []
    }

    @Test(arguments: [
        ("Middlemarch", "Middlemarch.epub"),
        ("Dune: Part One", "Dune - Part One.epub"),
        ("10:04", "10-04.epub"),
        ("Either/Or", "Either-Or.epub"),
        ("Back\\slash", "Back-slash.epub"),
        // A slash with a combining mark on it is another Character, but still a slash on disk.
        ("Either/\u{301}Or", "Either-\u{301}Or.epub"),
        // Some OPFs wrap a long title over lines.
        ("  Through the\n   Looking-Glass ", "Through the Looking-Glass.epub"),
        // A leading dot would hide the file.
        ("...And Ladies of the Club", "And Ladies of the Club.epub"),
        ("“Où est-il ?” 書", "“Où est-il ?” 書.epub"),
    ])
    func fileIsNamedAfterTheTitle(title: String, name: String) {
        #expect(BookShare.fileName(title: title, id: Self.id) == name)
    }

    /// A book whose EPUB names no title is titled after its stored file: the UUID.
    @Test(arguments: ["", " \n ", "...", id.uuidString, "\(id.uuidString).incoming"])
    func untitledBookIsNotNamedAfterItsUUID(title: String) {
        #expect(BookShare.fileName(title: title, id: Self.id) == "Untitled.epub")
    }

    @Test func longTitleIsCutBetweenCharacters() {
        // One family emoji is 18 bytes of UTF-8: ten and ".epub" fit in 200, eleven don't.
        let family = "👩‍👩‍👧"
        #expect(BookShare.fileName(title: String(repeating: family, count: 60), id: Self.id)
                == String(repeating: family, count: 10) + ".epub")
        // No space left hanging where the cut falls (194 letters, a space, more).
        let letters = String(repeating: "a", count: 194)
        #expect(BookShare.fileName(title: letters + " tail", id: Self.id) == letters + ".epub")
    }

    @Test func sharedCopyIsTheStoredFileByteForByte() async throws {
        let store = LibraryStore(inMemory: true)
        let book = try await Self.imported(into: store)
        defer { store.delete(book); BookShare.clear() }
        book.title = "Alice: Her Adventures"
        let stored = try Data(contentsOf: store.fileURL(for: book))

        let shared = try BookShare.prepare(book, in: store)
        #expect(shared.lastPathComponent == "Alice - Her Adventures.epub")
        #expect(try Data(contentsOf: shared) == stored)
        #expect(try PartialMD5.digest(fileAt: shared) == book.partialMD5, "another device would sync under another key")
        #expect(try Data(contentsOf: store.fileURL(for: book)) == stored, "the library's own file is untouched")
    }

    @Test func copiesDoNotPileUp() async throws {
        let store = LibraryStore(inMemory: true)
        let book = try await Self.imported(into: store)
        defer { store.delete(book); BookShare.clear() }
        book.title = "First"
        _ = try BookShare.prepare(book, in: store)
        // Nothing clears the first copy when its sheet closes: the next share does.
        book.title = "Second"
        _ = try BookShare.prepare(book, in: store)
        #expect(Self.copies == ["Second.epub"])
        BookShare.clear()
        #expect(Self.copies.isEmpty)
    }

    @Test func missingFileSaysWhichBook() async throws {
        let store = LibraryStore(inMemory: true)
        let book = try await Self.imported(into: store)
        defer { store.delete(book); BookShare.clear() }
        try FileManager.default.removeItem(at: store.fileURL(for: book))
        let error = #expect(throws: BookShare.ShareError.self) { try BookShare.prepare(book, in: store) }
        let message = try #require(error?.localizedDescription)
        #expect(message.contains(book.title) && !message.contains(book.id.uuidString), "\(message)")
        #expect(Self.copies.isEmpty)
    }
}
