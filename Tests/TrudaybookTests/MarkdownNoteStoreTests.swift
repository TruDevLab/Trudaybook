import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Заметки Markdown")
struct MarkdownNoteStoreTests {
    @Test func filesAndFolders() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MarkdownNoteStore(root: root)
        let folder = "Проект/2026"
        try FileManager.default.createDirectory(at: store.directory(folder), withIntermediateDirectories: true)
        let key = store.key(for: folder + "/План.MD")
        let markdown = "---\ntags: [проект]\n---\n\n# План\n\n- [x] Сделано\n\n```swift\nlet a = 1\n```\n"
        try store.write(markdown, key: key, createOnly: true)
        #expect(try store.read(key)?.text == markdown)
        #expect(throws: (any Error).self) { try store.write("другая заметка", key: key, createOnly: true) }
        #expect(try store.read(key)?.text == markdown)
        #expect(try store.entries(in: "").folders == ["Проект"])
        #expect(try store.entries(in: "Проект").folders == [folder])
        #expect(try store.entries(in: folder).notes.map(\.key) == [key])
        try store.write("", key: key)
        #expect(try store.read(key)?.text == "")
    }

    @Test func periodKeysAndPaths() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        let store = MarkdownNoteStore(root: root)
        let key = "2026-12-22"
        #expect(try store.read(key) == nil)
        try store.write("# Сегодня", key: key)
        #expect(try store.url(for: key).lastPathComponent == key + ".md")
        #expect(try store.entries(in: "").notes.first?.key == key)
        #expect(throws: (any Error).self) { try store.write("", key: "file:../outside.md") }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        #expect(throws: (any Error).self) { try store.write("", key: "file:link/outside.md") }
        #expect(try store.entries(in: "").folders.isEmpty)
    }
}
