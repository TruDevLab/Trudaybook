import Foundation

public enum ChatSignatureMode: String, CaseIterable, Sendable {
    case hidden, text, full
}

/// Данные реплики. Разметка предназначена для просмотра без сетевых
/// загрузок. Адрес внешней картинки остаётся данными до разрешения.
public struct ConversationMessage: Sendable {
    public struct Formatting: Equatable, Sendable {
        public let html: String
        /// Текст до цитаты, если её нужно отсечь в HTML.
        public let currentText: String?
        /// Текст перед подписью для тех же настроек, что у обычной реплики.
        public let beforeSignature: String?
    }

    public enum Part: Equatable, Sendable {
        case text(String)
        case picture(Picture)

        var image: Picture? {
            if case .picture(let picture) = self { return picture }
            return nil
        }

        public var isRemotePicture: Bool {
            if case .remote = image?.source { return true }
            return false
        }
    }

    public struct Picture: Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            case embedded(Data)
            case remote(URL)
            case unavailable
        }

        public let source: Source
        public let alt: String
        public let width: Int?
        public internal(set) var isSignature = false
    }

    public let parts: [Part]
    public let collapsed: [Part]?
    public let formatting: Formatting?
    private let withoutSignature: [Part]?
    public var hasSignature: Bool { withoutSignature != nil || formatting?.beforeSignature != nil }

    public init(_ letter: MailBody, sender: String? = nil) {
        var parser = Parser(letter: letter)
        let layout = parser.parse()
        let boundary = layout.footerStart(sender: sender)
        let body = boundary.map { layout.parts(until: $0) }
        // Если всё письмо — одна визитка или баннер, оставляем его
        // доступным. У общей подписи может не быть текста перед ней.
        let visible = body?.isEmpty == false ? body : nil
        let formatting = parser.formatting(sender: sender)
        self.init(parts: layout.parts(signature: visible == nil ? nil : boundary), withoutSignature: visible, formatting: formatting)
    }

    private init(parts: [Part], withoutSignature: [Part]? = nil, formatting: Formatting? = nil) {
        self.parts = parts
        self.withoutSignature = withoutSignature
        self.formatting = formatting
        collapsed = Self.shortVersion(of: parts)
    }

    public var hasEmbeddedPictures: Bool {
        parts.contains { if case .embedded = $0.image?.source { return true }; return false }
    }

    /// Исключаем логотипы до подсчёта видимых картинок и до создания
    /// представлений, чтобы скрытая подпись не вызывала сетевой запрос.
    public func display(signatures mode: ChatSignatureMode) -> Self {
        guard let withoutSignature else { return self }
        switch mode {
        case .hidden: return Self(parts: withoutSignature)
        case .text: return Self(parts: parts.filter { $0.image?.isSignature != true })
        case .full: return self
        }
    }

    // Не обрезаем разметку и адреса посередине и не открываем сразу
    // десятки изображений рекламной рассылки.
    private static func shortVersion(of parts: [Part]) -> [Part]? {
        var result: [Part] = []
        var remaining = 650
        var pictures = 0
        for part in parts {
            switch part {
            case .text(let text):
                if text.count > remaining {
                    result.append(.text(String(text.prefix(remaining)) + "…"))
                    return result
                }
                remaining -= text.count
            case .picture:
                if pictures == 4 { return result }
                pictures += 1
            }
            result.append(part)
        }
        return nil
    }
}

private extension ConversationMessage {
    /// В текстовой и HTML-копии картинки занимают по одной позиции.
    /// Так можно отделить подпись, начавшуюся в середине текстового блока,
    /// и сохранить все иллюстрации перед ней.
    struct Layout {
        static let signature = "\u{e000}"
        static let image = "\u{fffc}"
        var text = ""
        var pictures: [Picture] = []
        var removedQuote = false

        var words: String {
            words(until: text.endIndex)
        }

        func words(until end: String.Index) -> String {
            text[..<end].replacingOccurrences(of: Self.image, with: "")
                .replacingOccurrences(of: Self.signature, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func footerStart(sender: String?) -> String.Index? {
            let marked = text.range(of: Self.signature)?.lowerBound
            let closing = ConversationSignature.closingStart(in: text)
            let banner = advertisementStart()
            // Сначала отделяем рекламу. Иначе её призыв к покупке выглядит
            // как продолжение письма после контактных данных.
            let contact = ConversationSignature.contactStart(in: text, sender: sender, before: banner)
            return [marked, closing, contact, banner].compactMap { $0 }.min()
        }

        // Расписание или схема тоже могут прийти картинкой. Прячем только
        // последний баннер с коротким рекламным призывом и подтверждением
        // в адресе. Обычная ссылка с меткой рассылки сама по себе не реклама.
        private static let purchase = try! NSRegularExpression(pattern: #"""
            ^(?:закажите|заказывайте|заказать|купите|покупайте|купить|промокод|скидка|
               shop\h+now|buy\h+now|order\h+now|立即购买)\b
            """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

        private func advertisementStart() -> String.Index? {
            guard let last = pictures.last, let marker = text.range(of: Self.image, options: .backwards) else { return nil }
            let caption = text[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard caption.utf8.count <= 8192,
                  Self.purchase.firstMatch(in: caption, range: NSRange(caption.startIndex..., in: caption)) != nil else { return nil }
            // Длинный адрес может быть разбит сервером на несколько строк.
            // Отдельный абзац с продолжением письма скрывать нельзя.
            let lines = caption.split(whereSeparator: \.isNewline)
            guard lines.dropFirst().allSatisfy({ !$0.contains(where: \.isWhitespace) }) else { return nil }
            if lines.joined().range(of: #"(?i)[?&]utm_(source|campaign|medium)="#, options: .regularExpression) != nil {
                return marker.lowerBound
            }
            if case .remote(let url) = last.source,
               url.path.range(of: #"(?i)/(?:banners?|ads?|promo)(?:[./_-]|$)"#, options: .regularExpression) != nil {
                return marker.lowerBound
            }
            return nil
        }

        func parts(until end: String.Index? = nil, signature: String.Index? = nil) -> [Part] {
            var parts: [Part] = []
            var images = pictures.makeIterator()
            let visible = text[..<(end ?? text.endIndex)]
            var start = visible.startIndex
            func appendText(to end: String.Index) {
                var chunk = visible[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                if chunk.contains(Self.signature) {
                    chunk = MailModel.collapse(chunk.replacingOccurrences(of: Self.signature, with: ""))
                }
                if !chunk.isEmpty { parts.append(.text(chunk)) }
            }
            for index in visible.indices where visible[index] == "\u{fffc}" {
                appendText(to: index)
                if var image = images.next() {
                    image.isSignature = signature.map { index >= $0 } ?? false
                    parts.append(.picture(image))
                }
                start = visible.index(after: index)
            }
            appendText(to: visible.endIndex)
            return parts
        }
    }

    struct Parser {
        let letter: MailBody
        private var richLayout: Layout?
        private var budget = 10 * 1024 * 1024
        private static let imageTag = try! NSRegularExpression(pattern: #"(?i)<img\b(?:"[^"]*"|'[^']*'|[^"'<>\x00]++)*>"#)
        private static let attribute = try! NSRegularExpression(pattern: #"\s+([^\s=/>]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#)
        private static let placeholder = try! NSRegularExpression(pattern: #"(?i)\[(cid:[^\]\r\n]+|https?://[^\]\s]+)\]"#)
        private static let marker = try! NSRegularExpression(pattern: "\u{fffc}([0-9]+)\u{fffc}")
        private static let richTags = try! NSRegularExpression(
            pattern: #"(?i)<(?:table|[ou]l|h[1-6]|pre|blockquote|a|strong|em|[bius]|font)\b|\sstyle\s*="#)

        init(letter: MailBody) { self.letter = letter }

        mutating func parse() -> Layout {
            guard let html = letter.html, !html.isEmpty else { return parsePlain(plainText()) }
            var rich = parseHTML(html)
            richLayout = rich
            let marked = rich.text.contains(Layout.signature)
            if !marked, rich.pictures.isEmpty { return parsePlain(plainText()) }
            guard let text = letter.text, !text.isEmpty else { return rich }
            // У явной разметки подписи есть точная граница. В текстовой
            // копии Outlook она исчезает, даже если совпали все картинки.
            let onlyImages = rich.words.isEmpty
            guard onlyImages || (!marked && text.contains("[")) else { return rich }
            var plain = parsePlain(plainText())
            if !plain.words.isEmpty, plain.pictures.count == rich.pictures.count {
                plain.pictures = rich.pictures
                return plain
            }
            if onlyImages { rich.text += "\n" + plain.words }
            return rich
        }

        func formatting(sender: String?) -> Formatting? {
            guard let html = letter.html, html.utf8.count <= 12 * 1024 * 1024,
                  let layout = richLayout, !layout.words.isEmpty,
                  Self.richTags.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) != nil else { return nil }
            let before = layout.footerStart(sender: sender).map { layout.words(until: $0) }
            let marked = ConversationSignature.markHTML(Self.clean(html), marker: "<span data-trudaybook-footer></span>")
            return Formatting(html: marked, currentText: layout.removedQuote ? layout.words : nil,
                              beforeSignature: before?.isEmpty == false ? before : nil)
        }

        private func plainText() -> String {
            var body = letter
            body.text = letter.text?.replacingOccurrences(of: "\r\n", with: "\n")
            return ReplyHistory.stripQuoted(MailModel.plainText(body))
        }

        mutating func parseHTML(_ html: String) -> Layout {
            // Вставляем номера до удаления тегов. Если картинка была в
            // комментарии или цитате, её номер исчезнет вместе с ними.
            let source = Self.clean(html) as NSString
            var tags: [NSRange] = []
            var position = 0
            var marked = ""
            Self.imageTag.enumerateMatches(in: source as String, range: NSRange(location: 0, length: source.length)) { match, _, _ in
                guard let range = match?.range else { return }
                marked += source.substring(with: NSRange(location: position, length: range.location - position))
                if tags.count < 128 {
                    marked += "\u{fffc}\(tags.count)\u{fffc}"
                    tags.append(range)
                }
                position = NSMaxRange(range)
            }
            marked += source.substring(from: position)
            marked = ConversationSignature.markHTML(marked, marker: Layout.signature)
            let whole = MailModel.plainText(MailBody(html: marked))
            let text = ReplyHistory.stripQuoted(whole)
            var layout = split(text, matching: Self.marker, html: true) { index in
                guard let number = Int(index), tags.indices.contains(number) else { return nil }
                let tag = source.substring(with: tags[number]) as NSString
                var values: [String: String] = [:]
                for match in Self.attribute.matches(in: tag as String, range: NSRange(location: 0, length: tag.length)) {
                    let key = tag.substring(with: match.range(at: 1)).lowercased()
                    guard ["src", "alt", "width", "height"].contains(key), values[key] == nil,
                          let range = (2...4).map({ match.range(at: $0) }).first(where: { $0.location != NSNotFound }) else { continue }
                    values[key] = tag.substring(with: range)
                }
                guard let src = values["src"], !src.isEmpty else { return nil }
                let width = values["width"].flatMap(Int.init)
                let height = values["height"].flatMap(Int.init)
                if (width ?? 2) <= 1 || (height ?? 2) <= 1 { return nil }
                return (src.replacingOccurrences(of: "&amp;", with: "&", options: .caseInsensitive),
                        String((values["alt"] ?? "").prefix(160)), width)
            }
            layout.removedQuote = text != whole
            return layout
        }

        private static func clean(_ text: String) -> String {
            text.replacingOccurrences(of: Layout.image, with: "")
                .replacingOccurrences(of: Layout.signature, with: "")
        }

        mutating func parsePlain(_ text: String) -> Layout {
            // Outlook оставляет адрес картинки в квадратных скобках.
            // Ссылка на страницу или обычный URL в тексте остаются текстом.
            split(Self.clean(text), matching: Self.placeholder, html: false) { value in
                if value.lowercased().hasPrefix("cid:") { return (value, "", nil) }
                guard let url = URL(string: value),
                      ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "tiff"].contains(url.pathExtension.lowercased())
                else { return nil }
                return (value, "", nil)
            }
        }

        mutating func split(_ text: String, matching regex: NSRegularExpression, html: Bool,
                            attributes: (String) -> (String, String, Int?)?) -> Layout {
            let string = text as NSString
            var layout = Layout()
            var position = 0
            for match in regex.matches(in: text, range: NSRange(location: 0, length: string.length)) {
                let values = attributes(string.substring(with: match.range(at: 1)))
                if values == nil && !html { continue }
                layout.text += string.substring(with: NSRange(location: position, length: match.range.location - position))
                position = NSMaxRange(match.range)
                if let (url, alt, width) = values, layout.pictures.count < 24 {
                    layout.text += "\n" + Layout.image + "\n"
                    layout.pictures.append(Picture(source: resolve(url), alt: alt, width: width))
                }
            }
            layout.text += string.substring(from: position)
            return layout
        }

        mutating func resolve(_ raw: String) -> Picture.Source {
            let src = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = src.prefix(5).lowercased()
            let data: Data?
            if prefix.hasPrefix("cid:") {
                let id = String(src.dropFirst(4))
                let key = (id.removingPercentEncoding ?? id).trimmingCharacters(in: CharacterSet(charactersIn: "<> ")).lowercased()
                data = letter.inlinePictures[key] ?? letter.attachments.first {
                    $0.contentID?.lowercased() == key && InlineImage.extensions[$0.mimeType.lowercased()] != nil
                }?.data
            } else if prefix == "data:", src.utf8.count <= budget * 2 {
                data = InlineImage.attachment(fromDataURI: src, number: 1)?.data
            } else {
                let address = src.hasPrefix("//") ? "https:" + src : src
                guard address.utf8.count <= 8192, let url = URL(string: address),
                      url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
                      url.user == nil, url.password == nil else { return .unavailable }
                return .remote(url)
            }
            guard let data, !data.isEmpty, data.count <= budget else { return .unavailable }
            budget -= data.count
            return .embedded(data)
        }
    }
}
