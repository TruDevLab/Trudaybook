import Foundation

/// Выход местной модели можно применить только к видимым текстовым полям.
public struct CaptureWriting: Equatable, Sendable {
    public let title: String
    public let body: String?

    public static func parse(_ response: String, kind: CaptureKind, source: String) -> Self? {
        guard response.utf8.count <= 64 * 1024 else { return nil }
        var json = ModelPrompts.withoutThinking(response)
        if json.hasPrefix("```"), json.hasSuffix("```"), let first = json.firstIndex(of: "\n") {
            json = String(json[first...].dropLast(3))
        }
        let fields: Set<String> = kind == .mail ? ["title", "body"] : ["title"]
        guard let values = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)),
              Set(values.keys) == fields,
              let title = values["title"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty, title.count <= 200,
              title.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { return nil }
        let body = values["body"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let body, body.isEmpty || body.count > MailModel.maxText { return nil }
        let output = title + "\n" + (body ?? "")
        guard !output.contains("<action"), !output.contains("\0"),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        func links(_ text: String) -> Set<String> {
            Set(detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { $0.url?.absoluteString })
        }
        guard links(output).isSubset(of: links(source)) else { return nil }
        if kind == .note {
            guard let name = MarkdownNotes.safeTitle(title) else { return nil }
            return Self(title: name, body: nil)
        }
        return Self(title: title, body: body)
    }
}
