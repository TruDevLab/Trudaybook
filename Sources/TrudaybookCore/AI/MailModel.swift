import Foundation

/// Что отдаётся местной модели (Ollama на этом Mac): письма для пересказа
/// и меток, прошлая переписка для шаблона ответа, текст письма без вёрстки.
///
/// Промты и разбор ответов — `ModelPrompts`, связь с Ollama — `Ollama`.
public enum MailModel {
    /// Подпись отделяется от тела так же, как при вставке в редактор.
    /// Если её изменили вручную, граница уже ненадёжна — нужно выделение.
    public static func writingRange(in text: String, signature: String?) -> NSRange? {
        var length = text.utf16.count
        if let signature, !signature.isEmpty {
            let suffix = "\n\n" + signature
            guard text.utf16.suffix(suffix.utf16.count).elementsEqual(suffix.utf16) else { return nil }
            length -= suffix.utf16.count
        }
        let body = (text as NSString).substring(to: length)
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return NSRange(location: 0, length: length)
    }

    /// Сколько текста письма отдавать модели. Больше — дольше и хуже:
    /// местная модель на длинном тексте теряет начало.
    public static let maxText = 12_000
    /// Шаблон должен уместиться в одном окне с историей переписки.
    public static let maxReplyText = 5_000
    /// Однозначные ключи проще сопоставить с метками. Между короткими
    /// пачками модель успевает обслужить интерактивный запрос.
    public static let batchSize = 8
    /// Сколько писем прошлой переписки отдавать модели и сколько знаков в них.
    public static let maxHistoryLetters = 4
    public static let maxHistoryText = 3_600
    /// Пунктов «главного» в повестке — не больше: список на десять пунктов
    /// уже не главное.
    public static let maxFocus = 5

    public struct Letter: Equatable, Sendable {
        public var key: String
        public var subject: String
        public var from: String
        public var snippet: String
        public var bulk: Bool

        public init(key: String, subject: String, from: String, snippet: String, bulk: Bool) {
            self.key = key
            self.subject = subject
            self.from = from
            self.snippet = snippet
            self.bulk = bulk
        }
    }

    /// Письмо из прошлой переписки — для шаблона ответа.
    public struct HistoryLetter: Equatable, Sendable {
        public var from: String
        public var date: Date
        public var text: String
        /// Письмо написал сам человек.
        public var mine: Bool

        public init(from: String, date: Date, text: String, mine: Bool) {
            self.from = from
            self.date = date
            self.text = text
            self.mine = mine
        }
    }

    /// Письма для просьбы о метках. Ярлык — «m1», «m2»…: номер письма
    /// у нас длинный и с адресом ящика, модели его знать незачем.
    public static func letters(_ items: [TimelineItem]) -> (letters: [Letter], ids: [String: String]) {
        var ids: [String: String] = [:]
        let letters = items.compactMap { item -> Letter? in
            guard let mail = item.mail else { return nil }
            let key = "m\(ids.count + 1)"
            ids[key] = item.id
            let from = [mail.from.name, mail.from.address.map { "<\($0)>" }].compactMap { $0 }.joined(separator: " ")
            return Letter(key: key, subject: String(item.title.prefix(200)), from: String(from.prefix(200)),
                          snippet: String(mail.snippet.prefix(300)), bulk: mail.isBulk || mail.isAutomatic)
        }
        return (letters, ids)
    }

    // MARK: - Текст письма

    /// В длинном письме вопрос и срок часто стоят после отчёта. Берём начало
    /// и конец, а в середине сохраняем строки с просьбами в исходном порядке.
    /// На месте пропусков нужна явная граница, иначе склеятся разные факты.
    public static func excerpt(_ text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard let cut = text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex), cut < text.endIndex
        else { return text }
        let gap = "\n[…]\n"
        guard limit >= 32 else { return String(text.prefix(limit)) }
        let head = text.prefix(limit / 2)
        let tail = text.suffix(limit / 4)
        var result = ""
        var room = limit - head.count - tail.count - gap.count
        let middle = text[head.endIndex..<tail.startIndex]
        for line in middle.split(whereSeparator: \.isNewline) {
            guard room > gap.count + 24 else { break }
            guard let match = signal.firstMatch(in: String(line), range: NSRange(location: 0, length: line.utf16.count)),
                  let range = Range(match.range, in: line) else { continue }
            let size = min(room - gap.count, 400)
            let start = line.count <= size ? line.startIndex : line[..<range.lowerBound].suffix(size / 2).startIndex
            let piece = line[start...].prefix(size)
            result += gap + piece
            room -= gap.count + piece.count
        }
        if result.isEmpty {
            return String(text.prefix(limit - tail.count - gap.count)) + gap + tail
        }
        return String(head) + result + gap + tail
    }

    private static let signal = try! NSRegularExpression(pattern: #"""
        [?？] | \b(?:срок|до|прошу|пожалуйста|пришли(?:те)?|подтверди(?:те)?|согласуйте|ответьте|
                      please|deadline|due|by|confirm)\b | 截止 | 请 | \b\d{1,2}:\d{2}\b
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

    /// Текст письма для модели: из простого текста, а нет его — из HTML.
    ///
    /// Без стилей, скриптов и тегов; ссылки и картинки выпадают, абзацы
    /// остаются. Модели нужен смысл, а не вёрстка, и каждая лишняя тысяча
    /// знаков — секунды ожидания.
    public static func plainText(_ body: MailBody) -> String {
        if let text = body.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return collapse(text)
        }
        return collapse(stripHTML(body.html ?? ""))
    }

    public static func stripHTML(_ html: String) -> String {
        var text = html
        for block in ["style", "script", "head", "title"] {
            text = text.replacingOccurrences(of: "<\(block)[^>]*>[\\s\\S]*?</\(block)>", with: " ",
                                             options: [.regularExpression, .caseInsensitive])
        }
        text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<(br|/p|/div|/li|/tr|/h[1-6]|/blockquote)[^>]*>", with: "\n",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // HTML-письма часто передают эмодзи и другие символы числовыми ссылками.
        // Сначала разбираем числа, чтобы &amp;#64; осталось видимой строкой &#64;.
        text = decodeNumericEntities(text)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
                        "&#39;": "'", "&apos;": "'", "&laquo;": "«", "&raquo;": "»", "&mdash;": "—",
                        "&ndash;": "–", "&hellip;": "…"]
        for (entity, value) in entities {
            text = text.replacingOccurrences(of: entity, with: value, options: .caseInsensitive)
        }
        return text
    }

    private static let numericEntity = try! NSRegularExpression(pattern: #"&#(?:([0-9]{1,10})|[xX]([0-9a-fA-F]{1,8}));"#)

    private static func decodeNumericEntities(_ source: String) -> String {
        guard source.contains("&#") else { return source }
        let value = NSMutableString(string: source)
        for match in numericEntity.matches(in: source, range: NSRange(source.startIndex..., in: source)).reversed() {
            let decimal = match.range(at: 1)
            let numberRange = decimal.location == NSNotFound ? match.range(at: 2) : decimal
            let number = value.substring(with: numberRange)
            guard let code = UInt32(number, radix: decimal.location == NSNotFound ? 16 : 10),
                  let scalar = Unicode.Scalar(code), code != 0 else { continue }
            value.replaceCharacters(in: match.range, with: String(scalar))
        }
        return value as String
    }

    /// Пробелы — в один, пустые строки — не больше одной подряд.
    static func collapse(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        var result: [String] = []
        for line in lines where !(line.isEmpty && (result.last?.isEmpty ?? true)) {
            result.append(line)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
