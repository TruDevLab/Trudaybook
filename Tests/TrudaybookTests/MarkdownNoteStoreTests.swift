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

    @Test func dailyAndFreeRootsForSearch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MarkdownNoteStore(root: directory)
        let nested = try store.directory("Работа")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let day = "2026-09-23"
        let week = store.fileKey(for: "2026-W39.md")
        let child = store.fileKey(for: "Работа/\(day).md")
        try store.write("# На сегодня", key: day)
        try store.write("# Встреча", key: child)
        try store.write("# Неделя", key: week)
        let shared = try store.tree(excluding: store.root)
        #expect(shared.notes.map(\.key).sorted() == [day, child, week].sorted())
        #expect(shared.notes.first { $0.key == day }?.text == "# На сегодня")
        let separate = try store.tree(excluding: nested)
        #expect(separate.notes.map(\.key).sorted() == [store.fileKey(for: day + ".md"), week].sorted())
        #expect(try MarkdownNoteStore(root: nested).entries(in: "").notes.first?.key == day)
    }

    @Test("Захват сохраняет тело без преобразования, имя безопасно, существующий файл остаётся на месте")
    func captureNote() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = "Проект"
        try FileManager.default.createDirectory(at: directory.appendingPathComponent(folder), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MarkdownNoteStore(root: directory)
        let day = "2026-09-23"
        let body = "    let x = 1\r\n\r\n# Идеи\n- [ ] Сверить смету завтра\nanna@example.com  "
        func create(in target: String = "Проект", title: String = "../Идеи", template: String = "") throws -> String {
            try store.createFreeNote(in: target, title: title, body: body, template: template, date: day, dailyRoot: store.root)
        }
        let original = try create()
        let duplicate = try create(template: "# {{title}}\n{{date}}")
        #expect(original == "file:Проект/Идеи.md")
        #expect(duplicate == "file:Проект/Идеи (2).md")
        let note = try #require(try store.read(original))
        #expect(note.text.utf8.elementsEqual(body.utf8))
        #expect(try store.read(duplicate)?.text == "# Идеи\n2026-09-23\n\n" + body)
        #expect(try create(in: "", title: day) == "file:2026-09-23 (2).md")
        #expect(try store.read(day) == nil)
        #expect(throws: CocoaError.self) { try create(in: "..") }
        #expect(throws: CocoaError.self) { try create(title: "./..") }
    }

    @Test func quickNoteKeepsInputAndDoesNotOverwrite() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MarkdownNoteStore(root: directory)
        let day = "2026-09-23"
        func create(_ text: String, template: String = "") throws -> String {
            try store.createFreeNote(in: "", from: text, template: template, date: day,
                                     fallbackTitle: "Новая заметка", dailyRoot: store.root)
        }
        let original = try create("Купить хлеб завтра")
        let duplicate = try create("Купить хлеб завтра\nБородинский", template: "# {{title}}\n\n{{date}}")
        #expect(original == "file:Купить хлеб завтра.md")
        #expect(duplicate == "file:Купить хлеб завтра (2).md")
        #expect(try store.read(original)?.text == "# Купить хлеб завтра\n")
        #expect(try store.read(duplicate)?.text == "# Купить хлеб завтра\n\n2026-09-23\n\nБородинский\n")
        let dateOnly = try create(day)
        #expect(dateOnly != store.fileKey(for: day + ".md"))
        #expect(try store.read(day) == nil)
        let long = "../Встреча в 12:00 / " + String(repeating: "слово ", count: 40) + "конец"
        let longKey = try create(long, template: "---\ntags: [проект]\n---")
        #expect(!longKey.contains("/"))
        #expect(try store.read(longKey)?.text == "---\ntags: [проект]\n---\n\n# " + long + "\n")
        let blank = try create("")
        #expect(try store.read(blank)?.text == "")
        let fromTemplate = try create("", template: "# {{title}}")
        #expect(try store.read(fromTemplate)?.text == "# Новая заметка\n")
    }
}
