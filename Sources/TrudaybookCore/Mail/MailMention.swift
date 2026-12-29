import Foundation

/// Обращение по имени, логину или адресу среди видимого текста письма.
public enum MailMention {
    private static let addressLink = try! NSRegularExpression(
        pattern: #"(?is)<a\b[^>]*?\shref\s*=\s*(["'])(mailto:[^"']+)\1[^>]*>(.*?)</a\s*>"#)

    public static func matches(_ body: MailBody, addresses: Set<String>, names: [String]) -> Bool {
        guard body.text?.contains("@") == true || body.html?.contains("@") == true || body.html?.contains("&#") == true else {
            return false
        }
        let aliases = Set(addresses.flatMap { address in
            [address, String(address.prefix(while: { $0 != "@" }))]
        } + names).filter { $0.count > 1 }
        let alternatives = aliases.compactMap { alias -> String? in
            let words = alias.split(whereSeparator: \.isWhitespace)
            guard !words.isEmpty else { return nil }
            return words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\h+"#)
        }.joined(separator: "|")
        guard !alternatives.isEmpty else { return false }
        // Адрес в подписи и @-часть URL не являются обращением.
        let pattern = #"(?<![\p{L}\p{M}\p{N}_.%+/@=:\-])@\h*(?:"# + alternatives
            + #")(?![\p{L}\p{M}\p{N}_@]|[.+%\-][\p{L}\p{M}\p{N}_])"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return false }
        func containsMention(_ source: String) -> Bool {
            guard source.contains("@") else { return false }
            let latest = MailReview.latestMessage(source)
            return expression.firstMatch(in: latest, range: NSRange(latest.startIndex..., in: latest)) != nil
        }
        if let text = body.text, containsMention(text) { return true }
        // Outlook может убрать @ из текстовой части, оставив его в HTML.
        guard let html = body.html else { return false }
        let current = html.replacingOccurrences(
            of: #"(?is)<blockquote\b[^>]*>.*?</blockquote\s*>"#, with: "\n", options: .regularExpression)
        return containsMention(visibleText(identifyingLinkedMentions(in: current, addresses: addresses)))
    }

    private static func visibleText(_ html: String) -> String {
        MailModel.stripHTML(html).replacingOccurrences(
            of: #"&#(?:0*64|[xX]0*40);"#, with: "@", options: .regularExpression)
    }

    /// В Outlook при сокращении @имени адрес пользователя остаётся в ссылке.
    private static func identifyingLinkedMentions(in html: String, addresses: Set<String>) -> String {
        let source = html as NSString
        let result = NSMutableString(string: html)
        for match in addressLink.matches(in: html, range: NSRange(location: 0, length: source.length)).reversed() {
            let label = visibleText(source.substring(with: match.range(at: 3))).trimmingCharacters(in: .whitespacesAndNewlines)
            guard label.hasPrefix("@"), let url = URL(string: source.substring(with: match.range(at: 2))),
                  let target = MailtoLink.parse(url)?.to.compactMap(\.normalizedAddress).first(where: addresses.contains)
            else { continue }
            result.replaceCharacters(in: match.range, with: " @\(target) ")
        }
        return result as String
    }
}
