import Foundation

/// Используем системный парсер CommonMark, включая таблицы и вложенные
/// списки. В HTML попадают только собственные элементы и экранированный текст.
public enum MarkdownNotes {
    public static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func content(_ text: String) -> (metadata: String, body: String) {
        let lines = text.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." }) else { return ("", text) }
        let metadata = lines[1..<end].joined(separator: "\n")
        guard metadata.range(of: #"(?m)^\s*[\p{L}\p{N}_-]+\s*:"#, options: .regularExpression) != nil else { return ("", text) }
        return (metadata, lines.dropFirst(end + 1).joined(separator: "\n"))
    }

    /// В списке заметок и в быстром поиске видны первые строки самой
    /// записи. Даже длинная служебная шапка не должна попасть в превью.
    public static func snippet(_ text: String) -> String {
        let body = text.drop(while: { $0.isWhitespace && !$0.isNewline }).hasPrefix("---") ? content(text).body : text
        let lines = String(body.prefix(600)).components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return lines.prefix(2).map {
            $0.replacingOccurrences(of: #"^#{1,6}\s+|^[-*+]\s+(\[[ xX]\]\s+)?"#, with: "", options: .regularExpression)
        }.joined(separator: " · ")
    }

    /// Теги в тексте и YAML, без заголовков, URL и блоков кода.
    public static func tags(in text: String) -> Set<String> {
        let parts = content(text)
        var result = Set<String>()
        func add(_ value: String) {
            let tag = value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "#'\"[]")))
            guard !tag.isEmpty, tag.range(of: #"^[\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*$"#, options: .regularExpression) != nil else { return }
            result.insert(tag.lowercased())
        }
        var tagList = false
        for line in parts.metadata.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("tags:") {
                tagList = true
                let value = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                for token in value.components(separatedBy: ",") { add(token) }
            } else if tagList, trimmed.hasPrefix("- ") {
                add(String(trimmed.dropFirst(2)))
            } else if !trimmed.isEmpty { tagList = false }
        }
        var fence: String?
        let pattern = #"(?<![\p{L}\p{N}_/#.\\])#([\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*)"#
        let regex = try! NSRegularExpression(pattern: pattern)
        for line in parts.body.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let active = fence, trimmed.hasPrefix(active) { fence = nil; continue }
            if fence == nil, trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { fence = String(trimmed.prefix(3)); continue }
            guard fence == nil else { continue }
            let plain = line.replacingOccurrences(of: #"`+[^`]*`+|\]\([^)]*\)|https?://\S+"#, with: "", options: .regularExpression)
            let ns = plain as NSString
            for match in regex.matches(in: plain, range: NSRange(location: 0, length: ns.length)) { add(ns.substring(with: match.range(at: 1))) }
        }
        return result
    }

    public static func title(in text: String) -> String? {
        let body = content(text).body
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let heading = lines.first { $0.range(of: #"^#{1,6}\s+\S"#, options: .regularExpression) != nil }
        guard let line = heading ?? lines.first(where: { !$0.isEmpty && !$0.hasPrefix("![") && !$0.hasPrefix("```") && !$0.hasPrefix("---") && !$0.hasPrefix("|") && $0.range(of: #"^#[\p{L}\p{N}_/-]+(?:\s+#[\p{L}\p{N}_/-]+)*$"#, options: .regularExpression) == nil }) else { return nil }
        let cleaned = line.replacingOccurrences(of: #"^#{1,6}\s+|^[-*+]\s+(\[[ xX]\]\s+)?|^\d+\.\s+"#, with: "", options: .regularExpression)
        let parsed = try? AttributedString(markdown: cleaned, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        return safeTitle(parsed.map { String($0.characters) } ?? cleaned)
    }

    public static func safeTitle(_ value: String) -> String? {
        let forbidden = CharacterSet(charactersIn: "/\\:\u{0}\n\r").union(.controlCharacters)
        let name = value.components(separatedBy: forbidden).joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .\"'`*#"))
        var limited = String(name.prefix(55))
        while limited.utf8.count > 180 { limited.removeLast() }
        return limited.isEmpty ? nil : limited
    }

    public static func template(_ text: String, date: String, title: String) -> String {
        text.replacingOccurrences(of: "{{date}}", with: date).replacingOccurrences(of: "{{title}}", with: title)
    }

    public static func html(_ text: String, editing: Bool = false, image: (URL) -> String? = { _ in nil }) -> String {
        let body = content(text).body
        // Obsidian хранит вложения и в виде ![[имя файла]].
        var fence: String?
        let markdown = body.components(separatedBy: "\n").map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let active = fence, trimmed.hasPrefix(active) { fence = nil; return line }
            if fence == nil, trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { fence = String(trimmed.prefix(3)); return line }
            guard fence == nil, !line.contains("`") else { return line }
            return line.replacingOccurrences(of: #"!\[\[([^|\]\n]+)(?:\|[^\]\n]+)?\]\]"#, with: "![$1](<$1>)", options: .regularExpression)
        }.joined(separator: "\n")
        guard let parsed = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full)) else { return "<pre>" + escape(body) + "</pre>" }
        var stack: [PresentationIntent.IntentType] = []
        var output = ""
        for run in parsed.runs {
            let path = Array((run.presentationIntent?.components ?? []).reversed())
            let shared = zip(stack, path).prefix(while: { $0.identity == $1.identity }).count
            for component in stack.dropFirst(shared).reversed() { output += closing(component, path: stack) }
            for component in path.dropFirst(shared) { output += opening(component, path: path) }
            stack = path
            var raw = String(parsed[run.range].characters)
            var value = escape(raw)
            let intent = run.inlinePresentationIntent ?? []
            if path.contains(where: { if case .listItem = $0.kind { return true }; return false }),
               shared < path.count, ["[ ]", "[x]", "[X]"].contains(where: { raw == $0 || raw.hasPrefix($0 + " ") }) {
                let checked = !raw.hasPrefix("[ ]")
                raw.removeFirst(raw.count == 3 ? 3 : 4)
                value = "<span class=\"check\">\(checked ? "☑" : "☐")</span> " + escape(raw)
            }
            if intent.contains(.inlineHTML), raw.lowercased().range(of: #"^<br\s*/?>$"#, options: .regularExpression) != nil { value = "<br>" }
            if intent.contains(.lineBreak) { value = "<br>" }
            if intent.contains(.code) { value = "<code>" + value + "</code>" }
            if intent.contains(.stronglyEmphasized) { value = "<strong>" + value + "</strong>" }
            if intent.contains(.emphasized) { value = "<em>" + value + "</em>" }
            if intent.contains(.strikethrough) { value = "<del>" + value + "</del>" }
            if let url = run.imageURL {
                let alt = raw.replacingOccurrences(of: "\u{fffc}", with: "")
                let reference = editing ? " data-image=\"\(escape(url.relativeString))\"" : ""
                if let source = image(url) { value = "<img src=\"\(escape(source))\" alt=\"\(escape(alt))\"\(reference)>" }
                else { value = "<span class=\"missing-image\"\(reference) data-alt=\"\(escape(alt))\" contenteditable=\"false\">▧ \(escape(alt.isEmpty ? url.relativeString : alt))</span>" }
            } else if let url = run.link {
                if editing { value = "<a data-link=\"\(escape(url.relativeString))\">\(value)</a>" }
                else if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { value = "<a href=\"\(escape(url.absoluteString))\">\(value)</a>" }
            }
            if path.contains(where: { if case .thematicBreak = $0.kind { return true }; return false }) { value = "" }
            output += value
        }
        for component in stack.reversed() { output += closing(component, path: stack) }
        return output
    }

    private static func opening(_ component: PresentationIntent.IntentType, path: [PresentationIntent.IntentType]) -> String {
        switch component.kind {
        case .paragraph: return "<p>"
        case .header(let level): return "<h\(level)>"
        case .orderedList: return "<ol>"
        case .unorderedList: return "<ul>"
        case .listItem(let ordinal): return "<li value=\"\(ordinal)\">"
        case .codeBlock(let language): return "<pre data-language=\"\(escape(language ?? ""))\"><code>"
        case .blockQuote: return "<blockquote>"
        case .thematicBreak: return "<hr>"
        case .table: return "<div class=\"table\"><table>"
        case .tableHeaderRow, .tableRow: return "<tr>"
        case .tableCell(let index):
            let tag = cellTag(path)
            let alignment = path.compactMap { part -> String? in
                guard case .table(let columns) = part.kind, columns.indices.contains(index) else { return nil }
                return columns[index].alignment == .center ? "center" : columns[index].alignment == .right ? "right" : "left"
            }.first ?? "left"
            return "<\(tag) style=\"text-align:\(alignment)\">"
        @unknown default: return "<div>"
        }
    }

    private static func closing(_ component: PresentationIntent.IntentType, path: [PresentationIntent.IntentType]) -> String {
        switch component.kind {
        case .paragraph: "</p>"
        case .header(let level): "</h\(level)>"
        case .orderedList: "</ol>"
        case .unorderedList: "</ul>"
        case .listItem: "</li>"
        case .codeBlock: "</code></pre>"
        case .blockQuote: "</blockquote>"
        case .thematicBreak: ""
        case .table: "</table></div>"
        case .tableHeaderRow, .tableRow: "</tr>"
        case .tableCell: "</\(cellTag(path))>"
        @unknown default: "</div>"
        }
    }

    private static func cellTag(_ path: [PresentationIntent.IntentType]) -> String {
        path.contains { if case .tableHeaderRow = $0.kind { return true }; return false } ? "th" : "td"
    }
}
