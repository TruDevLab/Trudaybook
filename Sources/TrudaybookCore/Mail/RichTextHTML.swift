import AppKit

/// Оформленный текст из редактора ответа → простой чистый HTML для письма.
///
/// Не `NSAttributedString.data(documentType: .html)`: тот выдаёт документ
/// со стилями по классам (`p.p1 {…}`), которые почтовые программы режут,
/// и письмо приходит без оформления. Здесь — только `<b>`, `<i>`, `<u>`,
/// `<a>`, списки, абзацы, таблицы, цвет, шрифт и размер строчными стилями
/// (`style="color:…"`): это понимают все, включая Outlook и Gmail.
public enum RichTextHTML {
    /// Метка пункта маркированного списка в редакторе.
    public static let bullet = "• "
    /// Размер обычного текста редактора: его в письмо не пишем — у получателя
    /// текст будет его обычного размера.
    public static let bodySize: CGFloat = 13

    /// Шрифты на выбор — те, что есть почти у всех получателей (Windows,
    /// macOS, телефоны). Значение — запасные шрифты для CSS: если нужного
    /// нет, почтовая программа возьмёт похожий.
    public static let fontStacks: [(family: String, css: String)] = [
        ("Arial", "Arial, Helvetica, sans-serif"),
        ("Helvetica", "Helvetica, Arial, sans-serif"),
        ("Verdana", "Verdana, Geneva, sans-serif"),
        ("Tahoma", "Tahoma, Verdana, sans-serif"),
        ("Trebuchet MS", "'Trebuchet MS', Arial, sans-serif"),
        ("Georgia", "Georgia, 'Times New Roman', serif"),
        ("Times New Roman", "'Times New Roman', Times, serif"),
        ("Courier New", "'Courier New', Courier, monospace"),
    ]

    public static func html(from text: NSAttributedString) -> String {
        render(text).html
    }

    /// HTML и картинки из текста (подпись с логотипом): картинка — `<img
    /// src="cid:…">` того же размера, что в редакторе, её содержимое — в `images`.
    public static func render(_ text: NSAttributedString, signature: String? = nil) -> (html: String, images: [MailBody.Attachment]) {
        var images: [MailBody.Attachment] = []
        let string = text.string as NSString
        var blocks: [String] = []
        var list: (tag: String, items: [String])?

        func flushList() {
            guard let current = list else { return }
            blocks.append("<\(current.tag)>" + current.items.joined() + "</\(current.tag)>")
            list = nil
        }

        var lines: [NSRange] = []
        var start = 0
        for index in 0..<string.length where string.character(at: index) == 0x0A {
            lines.append(NSRange(location: start, length: index - start))
            start = index + 1
        }
        lines.append(NSRange(location: start, length: string.length - start))
        // Пустые строки в конце — не абзацы, а следы нажатия Return.
        while let last = lines.last, last.length == 0, lines.count > 1 { lines.removeLast() }

        // Таблица: ячейки — абзацы с `NSTextTableBlock` одной `NSTextTable`.
        var table: (object: NSTextTable, cells: [[Int: String]])?
        func flushTable() {
            guard let current = table else { return }
            let columns = current.object.numberOfColumns
            let rows = current.cells.map { row in
                "<tr>" + (0..<columns).map { column in
                    "<td style=\"border:1px solid #BBBBBB;padding:4px 8px;vertical-align:top\">\(row[column] ?? "")</td>"
                }.joined() + "</tr>"
            }
            blocks.append("<table style=\"border-collapse:collapse;margin:6px 0\">" + rows.joined() + "</table>")
            table = nil
        }

        // Логотип может быть единственным содержимым подписи. Отмечаем
        // её границу, только если подпись в конце по-прежнему на месте.
        var signatureStart: Int?
        if let signature, signature.contains("\u{fffc}"), string.hasSuffix("\n\n" + signature) {
            signatureStart = string.length - signature.utf16.count
        }
        for line in lines {
            if line.location == signatureStart {
                flushList()
                flushTable()
                blocks.append(#"<div class="signature">"#)
            }
            let content = string.substring(with: line)
            let style = line.location < text.length
                ? text.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle
                : nil
            if let block = style?.textBlocks.first as? NSTextTableBlock {
                flushList()
                if table?.object !== block.table { flushTable(); table = (block.table, []) }
                while table!.cells.count <= block.startingRow { table!.cells.append([:]) }
                let plain = inline(text, in: line, images: &images)
                let paragraph = paragraphAttributes(style)
                let inner = paragraph.isEmpty ? plain : "<div\(paragraph)>\(plain)</div>"
                let previous = table!.cells[block.startingRow][block.startingColumn]
                table!.cells[block.startingRow][block.startingColumn] = previous.map { $0 + "<br>" + inner } ?? inner
                continue
            }
            flushTable()
            var tag: String?
            var markerLength = 0
            if content.hasPrefix(bullet) {
                tag = "ul"
                markerLength = (bullet as NSString).length
            } else if let match = content.range(of: #"^\d+\.\s"#, options: .regularExpression) {
                tag = "ol"
                markerLength = (String(content[match]) as NSString).length
            }
            let inner = inline(text, in: NSRange(location: line.location + markerLength, length: line.length - markerLength), images: &images)

            let paragraph = paragraphAttributes(style)
            if let tag {
                if list?.tag != tag { flushList() }
                if list == nil { list = (tag, []) }
                list?.items.append("<li\(paragraph)>\(inner)</li>")
            } else {
                flushList()
                blocks.append("<div\(paragraph)>\(inner.isEmpty ? "<br>" : inner)</div>")
            }
        }
        flushList()
        flushTable()
        if signatureStart != nil { blocks.append("</div>") }
        return (blocks.joined(), images)
    }

    /// Почтовые клиенты принимают строчные стили абзаца. Обычный текст
    /// оставляем без лишних свойств, чтобы он использовал свои настройки.
    private static func paragraphAttributes(_ style: NSParagraphStyle?) -> String {
        guard let style else { return "" }
        var css: [String] = []
        switch style.alignment {
        case .center: css.append("text-align:center")
        case .right: css.append("text-align:right")
        case .justified: css.append("text-align:justify")
        default: break
        }
        let indent = style.headIndent
        if indent.isFinite, indent > 0 { css.append("margin-left:\(Int(min(indent, 1000).rounded()))px") }
        let first = style.firstLineHeadIndent - indent
        if first.isFinite, abs(first) >= 1 {
            css.append("text-indent:\(Int(min(max(first, -1000), 1000).rounded()))px")
        }
        if style.lineHeightMultiple.isFinite, style.lineHeightMultiple > 1 {
            css.append("line-height:\(min(style.lineHeightMultiple, 10))")
        }
        return css.isEmpty ? "" : " style=\"\(css.joined(separator: ";"))\""
    }

    /// Кусок строки с начертаниями и ссылками.
    static func inline(_ text: NSAttributedString, in range: NSRange, images: inout [MailBody.Attachment]) -> String {
        guard range.length > 0 else { return "" }
        var out = ""
        text.enumerateAttributes(in: range) { attributes, runRange, _ in
            if let attachment = attributes[.attachment] as? NSTextAttachment {
                if let image = inlineImage(attachment, number: images.count + 1) {
                    images.append(image.part)
                    out += image.tag
                }
                return
            }
            var piece = escape((text.string as NSString).substring(with: runRange))
            let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
            let underlined = (attributes[.underlineStyle] as? Int ?? 0) != 0

            // Ссылка и так подчёркнута — второе подчёркивание ей ни к чему.
            if underlined, link == nil { piece = "<u>\(piece)</u>" }
            if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { piece = "<s>\(piece)</s>" }
            if traits.contains(.italic) { piece = "<i>\(piece)</i>" }
            if traits.contains(.bold) { piece = "<b>\(piece)</b>" }
            if let link { piece = "<a href=\"\(escape(link))\">\(piece)</a>" }
            // Цвет и выделение — строчным стилем. Системный цвет текста
            // (он меняется с темой) — не цвет, а «обычный».
            var css: [String] = []
            if let color = attributes[.foregroundColor] as? NSColor, link == nil, let hex = hex(color) {
                css.append("color:\(hex)")
            }
            if let color = attributes[.backgroundColor] as? NSColor, let hex = hex(color) {
                css.append("background-color:\(hex)")
            }
            if let font = attributes[.font] as? NSFont {
                if let family = fontFamily(font) { css.append("font-family:\(family)") }
                if abs(font.pointSize - bodySize) > 0.5 { css.append("font-size:\(Int(font.pointSize.rounded()))px") }
            }
            if !css.isEmpty { piece = "<span style=\"\(css.joined(separator: ";"))\">\(piece)</span>" }
            out += piece
        }
        return out
    }

    /// Картинка из редактора: PNG или JPEG как есть (их уже пережали при
    /// вставке), иное — в PNG. Размер в письме — как на экране.
    static func inlineImage(_ attachment: NSTextAttachment, number: Int) -> (part: MailBody.Attachment, tag: String)? {
        var data = attachment.fileWrapper?.regularFileContents
        var type = "image/png"
        if let bytes = data, bytes.starts(with: [0xFF, 0xD8, 0xFF]) {
            type = "image/jpeg"
        } else if let bytes = data, bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            type = "image/png"
        } else if let image = attachment.image ?? data.flatMap(NSImage.init(data:)),
                  let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
            data = bitmap.representation(using: .png, properties: [:])
        } else {
            data = nil
        }
        guard let data else { return nil }
        // Номер — от содержимого: тот же текст даёт то же письмо, и черновик
        // не считается поправленным при каждой проверке.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let id = "image\(number).\(String(hash, radix: 16))@trudaybook"
        let ext = type == "image/jpeg" ? "jpg" : "png"
        var size = attachment.bounds.size
        if size.width <= 0 || size.height <= 0, let image = NSImage(data: data) { size = image.size }
        let dimensions = size.width > 0 ? " width=\"\(Int(size.width.rounded()))\" height=\"\(Int(size.height.rounded()))\"" : ""
        let part = MailBody.Attachment(name: "image\(number).\(ext)", size: data.count, mimeType: type, data: data, contentID: id)
        return (part, "<img src=\"cid:\(id)\"\(dimensions) alt=\"\">")
    }

    /// Шрифт для CSS; `nil` — системный (обычный): его не пишем, у получателя
    /// будет его обычный шрифт.
    static func fontFamily(_ font: NSFont) -> String? {
        guard let family = font.familyName, !family.hasPrefix("."),
              family != NSFont.systemFont(ofSize: font.pointSize).familyName else { return nil }
        if let known = fontStacks.first(where: { $0.family == family }) { return known.css }
        // Чужое имя — в кавычках и без символов, которые сломали бы стиль.
        let safe = family.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
        return safe.isEmpty ? nil : "'\(safe)'"
    }

    /// `#RRGGBB`; `nil` — у системных цветов (цвет текста, фон), их не пишем.
    static func hex(_ color: NSColor) -> String? {
        guard color.type != .catalog, let rgb = color.usingColorSpace(.sRGB), rgb.alphaComponent > 0.05 else { return nil }
        let value = { (component: CGFloat) in Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", value(rgb.redComponent), value(rgb.greenComponent), value(rgb.blueComponent))
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
