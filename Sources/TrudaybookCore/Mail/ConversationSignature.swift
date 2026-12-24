import Foundation

/// Положение и размер картинки ненадёжны: даже последней в письме
/// может идти важная схема. Ищем явные признаки начала подписи.
enum ConversationSignature {
    // У пересланных через Exchange писем к именам часто добавляется x_.
    // Маркер ставим внутри элемента, чтобы он сохранился после снятия тегов,
    // даже если вся подпись состоит из одной картинки.
    private static let container = try! NSRegularExpression(pattern: #"""
        <(?:div|span|p|table|tbody|tr|td|a|section|footer|address)\b
        (?:"[^"]*"|'[^']*'|[^"'<>\s]++|\s)*?
        \s(?:id|name|class|data-smartmail)\s*=\s*["']?(?:[\w-]+\s+)*
        (?:x_)*(?:gmail_signature(?:_prefix)?|moz-signature|apple-?mail-?signature|
            ms-outlook-mobile-signature|_MailAutoSig|(?:mso|owa|div|mail[-_]?|yahoo[-_])?signature(?:\d+|[-_][\w-]+)?)
        (?=["'\s/>])[^<>]*>
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

    static func markHTML(_ html: String, marker: String) -> String {
        container.stringByReplacingMatches(in: html, range: NSRange(html.startIndex..., in: html),
            withTemplate: "$0" + NSRegularExpression.escapedTemplate(for: marker))
    }

    // После нормализации текста у стандартного разделителя подписи «-- »
    // уже нет пробела. Прощание должно занимать отдельную строку, иногда с именем.
    private static let closing = try! NSRegularExpression(pattern: #"""
        ^\h*(?:--|(?:с\h+уважением|с\h+наилучшими\h+пожеланиями|
            (?:(?:best|kind|warm)\h+)?regards|best\h+wishes|(?:yours\h+)?sincerely|
            yours\h+(?:truly|faithfully)|此致|敬礼)\h*(?:[,，][^\r\n]{0,100}|[.!！])?)\h*$
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive, .anchorsMatchLines])

    static func closingStart(in text: String) -> String.Index? {
        guard let match = closing.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Range(match.range, in: text)?.lowerBound
    }

    // В корпоративной подписи часто нет ни разделителя, ни «С уважением».
    // Телефон сам по себе ничего не доказывает: это может быть список контактов.
    static func contactStart(in text: String, sender: String?, before end: String.Index? = nil) -> String.Index? {
        let rows = text[..<(end ?? text.endIndex)].suffix(4096).split(whereSeparator: \.isNewline).suffix(18)
            .filter { $0.contains(where: { !$0.isWhitespace }) }
        guard rows.count >= 3 else { return nil }
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }
        let display = (sender ?? "").prefix { $0 != "<" }
        let author = Set(MailSearchQuery.fold(String(display)).split(whereSeparator: \.isWhitespace)
            .filter { $0.count > 1 && !$0.contains("@") })

        for i in 1..<(lines.count - 1) {
            let name = lines[i].split(whereSeparator: \.isWhitespace)
            guard (2...3).contains(name.count), name.allSatisfy({ word in
                word.count > 1 && word.first?.isUppercase == true && word.allSatisfy { $0.isLetter || $0 == "-" || $0 == "'" }
            }) else { continue }
            // Имя с фамилией в подписи и полное ФИО в заголовке могут идти в разном порядке.
            let matches = author.intersection(MailSearchQuery.fold(lines[i]).split(whereSeparator: \.isWhitespace)).count >= 2
            let thanks = lines[i - 1].range(of: #"""
                (?i)^(?:спасибо|благодарю|thanks|thank\h+you|谢谢)[.!,！。]?$
                """#, options: .regularExpression) != nil
            guard matches || (author.count < 2 && thanks), !lines[i - 1].hasSuffix(":") else { continue }

            var hasContact = false
            var work = false
            // Содержательный текст после телефона не должен пропасть вместе с контактами.
            let onlyDetails = lines[(i + 1)...].allSatisfy { line in
                let range = NSRange(line.startIndex..., in: line)
                if contact.firstMatch(in: line, range: range) != nil {
                    hasContact = true
                } else if workplace.firstMatch(in: line, range: range) != nil {
                    work = true
                } else {
                    return decoration.firstMatch(in: line, range: range) != nil
                }
                return true
            }
            if onlyDetails && hasContact && (work || (matches && thanks)) { return rows[i].startIndex }
        }
        return nil
    }

    private static let contact = try! NSRegularExpression(pattern: #"""
        ^(?:(?:(?:тел(?:ефон)?|моб(?:ильный)?|раб|т|факс|phone|mobile|tel|fax)\.?\h*:?\h*\+?|\+)
            (?:[\h().–-]*\d){7}
          |(?:(?:e-?mail|почта)\h*:?\h*)?<?[\w.%+-]+@[\w.-]+\.[\p{L}]{2,}\b)
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

    private static let workplace = try! NSRegularExpression(pattern: #"""
        ^(?:(?:генеральный|главный|ведущий|старший|младший|коммерческий|senior|chief)\h+)?
        (?:ооо|оао|пао|ао|зао|ип|компания|отдел|департамент|директор|заместитель|помощник|ассистент|
           начальник|руководитель|менеджер|специалист|секретарь|инженер|бухгалтер|юрист|консультант|аналитик|
           director|assistant|manager|engineer|specialist|accountant|ceo|cto|llc)\b
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

    private static let decoration = try! NSRegularExpression(
        pattern: #"(?i)^(?:(?:\x{fffc}(?:\d+\x{fffc})?|\[cid:[^\]]+\]|[<\[]?https?://\S++|www\.\S++)\h*)+$"#)
}
