import Foundation

/// Каждый неизменённый блок остаётся исходным Markdown: в том числе
/// расширения других редакторов, пробелы, определения ссылок и комментарии.
public enum VisualMarkdown {
    public struct Block: Codable, Equatable {
        public let source: String
        public let html: String
    }

    public struct Document: Codable, Equatable {
        public let prefix: String
        public let blocks: [Block]
    }

    public static func document(_ text: String, image: (URL) -> String? = { _ in nil }) -> Document {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let content = MarkdownNotes.content(normalized)
        var prefix = String(normalized.dropLast(content.body.count))
        let lines = content.body.components(separatedBy: "\n")
        var blocks: [Block] = []
        var chunk = ""
        var fence: String?
        func flush() {
            guard !chunk.isEmpty else { return }
            let raw = chunk
            chunk = ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                if let last = blocks.popLast() { blocks.append(Block(source: last.source + raw, html: last.html)) }
                else { prefix += raw }
                return
            }
            let rendered = table(raw, image: image) ?? MarkdownNotes.html(raw, editing: true, image: image)
            blocks.append(Block(source: raw, html: rendered.isEmpty ? "<pre>" + MarkdownNotes.escape(raw) + "</pre>" : rendered))
        }
        let listPattern = #"^\s*(?:[-+*]|\d+[.)])\s+"#
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let fullLine = line + (index < lines.count - 1 ? "\n" : "")
            if let active = fence {
                chunk += fullLine
                if trimmed.hasPrefix(active) { fence = nil }
                continue
            }
            // Таблица вплотную после другого блока тоже имеет собственную разметку.
            if index + 1 < lines.count, isTableHeader(line, lines[index + 1]), !chunk.isEmpty { flush() }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                if !chunk.isEmpty { flush() }
                fence = String(trimmed.prefix(3))
            }
            chunk += fullLine
            if fence == nil, trimmed.isEmpty {
                let next = lines.dropFirst(index + 1).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let list = chunk.range(of: listPattern, options: .regularExpression) != nil
                let continuing = list && (next.map { $0.hasPrefix("  ") || $0.hasPrefix("\t") || $0.range(of: listPattern, options: .regularExpression) != nil } ?? false)
                if !continuing { flush() }
            }
        }
        flush()
        return Document(prefix: prefix, blocks: blocks)
    }

    private static func cells(_ line: String) -> [String] {
        // Вертикальная черта с обратной косой чертой — часть ячейки.
        var result: [String] = [], cell = ""
        var escaped = false
        for character in line.trimmingCharacters(in: .whitespaces) {
            if character == "|", !escaped { result.append(cell); cell = "" }
            else { cell.append(character) }
            escaped = character == "\\" && !escaped
        }
        result.append(cell)
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("|") { result.removeFirst() }
        if line.trimmingCharacters(in: .whitespaces).hasSuffix("|"), result.count > 1 { result.removeLast() }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableHeader(_ line: String, _ separator: String) -> Bool {
        let columns = cells(separator)
        return line.contains("|") && cells(line).count == columns.count && !columns.isEmpty && columns.allSatisfy {
            $0.range(of: #"^:?-{1,}:?$"#, options: .regularExpression) != nil
        }
    }

    /// Foundation пропускает пустые ячейки и целые пустые строки. Для
    /// редактирования восстанавливаем каждую ячейку, включая пустую шапку.
    private static func table(_ raw: String, image: (URL) -> String?) -> String? {
        let lines = raw.components(separatedBy: "\n")
        guard lines.count >= 2, isTableHeader(lines[0], lines[1]) else { return nil }
        let alignment = cells(lines[1]).map { $0.hasSuffix(":") ? ($0.hasPrefix(":") ? "center" : "right") : "left" }
        func row(_ line: String, tag: String) -> String {
            let values = cells(line)
            return "<tr>" + alignment.enumerated().map { index, align in
                let value = values.indices.contains(index) ? values[index] : ""
                var html = MarkdownNotes.html(value, editing: true, image: image)
                if html.hasPrefix("<p>"), html.hasSuffix("</p>") { html = String(html.dropFirst(3).dropLast(4)) }
                return "<\(tag) style=\"text-align:\(align)\">\(html.isEmpty ? "<br>" : html)</\(tag)>"
            }.joined() + "</tr>"
        }
        let rows = lines.dropFirst(2).prefix { $0.contains("|") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let rest = lines.dropFirst(2 + rows.count).joined(separator: "\n")
        return "<div class=\"table\"><table><thead>" + row(lines[0], tag: "th") + "</thead><tbody>" + rows.map { row($0, tag: "td") }.joined() + "</tbody></table></div>" + MarkdownNotes.html(rest, editing: true, image: image)
    }
}
