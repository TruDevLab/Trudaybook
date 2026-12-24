import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Документы Markdown")
struct MarkdownNotesTests {
    @Test func rendersTablesAndNestedLists() {
        let input = """
        # Заголовок **жирный**

        | Столбец | Второй |
        | :--- | ---: |
        | **Данные** | a<br>b |

        - [x] Готово
          - Вложенный пункт

        > Цитата

        ```swift
        let a = 1 < 2
        ```
        """
        let html = MarkdownNotes.html(input)
        #expect(html.contains("<h1>Заголовок <strong>жирный</strong></h1>"))
        #expect(html.contains("<th style=\"text-align:right\">Второй</th>"))
        #expect(html.contains("<td style=\"text-align:left\"><strong>Данные</strong></td>"))
        #expect(html.contains("a<br>b"))
        #expect(html.contains("☑</span> Готово"))
        #expect(html.contains("<ul>"))
        #expect(html.contains("<blockquote>"))
        #expect(html.contains("let a = 1 &lt; 2"))
        #expect(!MarkdownNotes.html("<script>alert(1)</script>").contains("<script>"))
    }

    @Test func tagsAndTitles() {
        let input = """
        ---
        tags: [work, 'Проект/А']
        ---
        # Тема **письма**
        #Важное #work #计划
        https://example.com/#fragment `#code`
        ```
        #hidden
        ```
        """
        #expect(MarkdownNotes.tags(in: input) == ["work", "проект/а", "важное", "计划"])
        #expect(MarkdownNotes.title(in: input) == "Тема письма")
        #expect(MarkdownNotes.safeTitle("../X : Y") == "X Y")
        #expect(MarkdownNotes.template("# {{title}} · {{date}}", date: "2026-12-22", title: "План") == "# План · 2026-12-22")
    }

    @Test func snippetSkipsLongMetadata() {
        let header = "---\ndescription: " + String(repeating: "a", count: 700) + "\n---\n"
        #expect(MarkdownNotes.snippet(header + "# План\n\n- [ ] Согласовать сроки\n#тег") == "План · Согласовать сроки")
    }

    @Test func imageResolutionAndUniqueNames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MarkdownNoteStore(root: root)
        try FileManager.default.createDirectory(at: store.directory("Work/Sub"), withIntermediateDirectories: true)
        let old = store.fileKey(for: "Work/Sub/New.md")
        let occupied = store.fileKey(for: "Work/Sub/Plan.md")
        try store.write("my text", key: old, createOnly: true)
        try store.write("other text", key: occupied, createOnly: true)
        let renamed = try store.rename(old, to: "Plan")
        #expect(try store.read(renamed)?.text == "my text")
        #expect(try store.read(occupied)?.text == "other text")
        #expect(try store.read(old) == nil)
        #expect(try store.url(for: renamed).lastPathComponent == "Plan (2).md")
        let path = try store.saveImage(Data([1, 2, 3]), noteKey: renamed)
        let image = try #require(store.imageURL(URL(string: path)!, noteKey: renamed))
        #expect(try Data(contentsOf: image) == Data([1, 2, 3]))
        #expect(store.imageURL(URL(string: "../../../outside.png")!, noteKey: renamed) == nil)
        #expect(store.imageURL(URL(string: "https://example.com/image.png")!, noteKey: renamed) == nil)
        #expect(try store.tree().folders.sorted() == ["Work", "Work/Sub"])
        #expect(try store.tree().notes.count == 2)
        let html = MarkdownNotes.html("![Photo](\(path))") { _ in "data:image/png;base64,abc" }
        #expect(html.contains("<img src=\"data:image/png;base64,abc\" alt=\"Photo\">"))
    }
}

@Suite("Визуальное редактирование Markdown")
struct VisualMarkdownTests {
    @Test func preservesSourceAndEmptyTableCells() throws {
        let source = "---\ntags: [work]\n---\n\n# Заголовок\n\n\n| | B |\n| :---: | ---: |\n| | |\n| **A** | x<br>y |\n\n- [x] Сделано\n  - Пункт\n\n![](.attachments/image.png)\n\n```swift\nlet a = 1\n\nlet b = 2\n```\n"
        let document = VisualMarkdown.document(source) { _ in "data:image/png;base64,abc" }
        #expect(document.prefix + document.blocks.map(\.source).joined() == source)
        let table = try #require(document.blocks.first { $0.html.contains("<table>") })
        #expect(table.html.contains("<th style=\"text-align:center\"><br></th>"))
        #expect(table.html.contains("<td style=\"text-align:right\"><br></td>"))
        #expect(table.html.contains("<strong>A</strong>"))
        #expect(table.html.contains("x<br>y"))
        let html = document.blocks.map(\.html).joined()
        #expect(html.contains("data-image=\".attachments/image.png\""))
        #expect(html.contains("alt=\"\""))
        #expect(html.contains("data-language=\"swift\""))
        #expect(html.contains("☑</span> Сделано"))
        #expect(!html.contains("<script>"))
    }
}
