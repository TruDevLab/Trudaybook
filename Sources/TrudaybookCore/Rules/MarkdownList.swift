import Foundation

/// Позиции из NSTextView измеряются в UTF-16, в том числе после эмодзи.
public enum MarkdownList {
    private static let marker = try! NSRegularExpression(
        pattern: #"^([ \t\u00A0]*)([-+*]|[0-9]{1,9}[.)])[ \t\u00A0]+(?:\[([ xX])\](?:[ \t\u00A0]+|$))?"#
    )

    public static func newline(in text: NSString, selection: NSRange) -> (range: NSRange, replacement: String)? {
        guard selection.length == 0, (0...text.length).contains(selection.location) else { return nil }
        var start = 0, end = 0
        text.getLineStart(&start, end: nil, contentsEnd: &end, for: selection)
        let line = text.substring(with: NSRange(location: start, length: end - start)) as NSString
        guard let match = marker.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length)),
              selection.location >= start + match.range.length, selection.location <= end else { return nil }
        let indent = line.substring(with: match.range(at: 1))
        guard !insideCode(text, before: start, indent: indent) else { return nil }
        if match.range.length == line.length {
            return (NSRange(location: start, length: line.length), "")
        }
        var next = line.substring(with: match.range(at: 2))
        if let n = Int(next.dropLast()), let separator = next.last {
            guard n < 999_999_999 else { return nil }
            next = String(n + 1) + String(separator)
        }
        let task = match.range(at: 3).location != NSNotFound
        return (selection, "\n" + indent + next + (task ? " [ ] " : " "))
    }

    /// Четыре пробела могут означать как подпункт, так и отступ блока кода.
    /// Проверяем окружение только для строк, уже похожих на пункт.
    private static func insideCode(_ text: NSString, before start: Int, indent: String) -> Bool {
        let deep = indent.contains("\t") || indent.count >= 4
        let prefix = NSRange(location: 0, length: start)
        if !deep, text.range(of: "```", options: .literal, range: prefix).location == NSNotFound,
           text.range(of: "~~~", options: .literal, range: prefix).location == NSNotFound { return false }
        var parent = false
        var fence: Substring?
        text.enumerateSubstrings(in: prefix, options: .byLines) { value, _, _, _ in
            guard let value else { return }
            let line = value.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if line.hasPrefix(active), line.allSatisfy({ $0 == active.first }) { fence = nil }
                return
            }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                fence = line.prefix { $0 == line.first }
            }
            if deep, !line.isEmpty, !value.hasPrefix("    "), !value.hasPrefix("\t") {
                parent = marker.firstMatch(in: value, range: NSRange(location: 0, length: value.utf16.count)) != nil
            }
        }
        return fence != nil || (deep && !parent)
    }
}
