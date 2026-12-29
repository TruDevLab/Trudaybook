import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Картинки внутри сообщений чата")
struct ConversationMessageTests {
    private let bytes = Data([137, 80, 78, 71, 13, 10, 26, 10])

    @Test("В чат передаётся разметка таблицы, а границы подписи и цитаты остаются известны")
    func formattedTable() throws {
        let body = MailBody(html: """
            <p><strong>&#128680; Сводка</strong></p>
            <table><tr><th colspan="2">Статус</th></tr>
            <tr><td>План</td><td><em>Готов</em></td></tr></table>
            <p><a href="https://example.test/plan">Подробнее</a></p>
            <div class="gmail_signature">Команда проекта</div>
            <p>Анна пишет:</p><p>Старая сводка</p>
            """, text: "Сводка. План готов.")
        let message = ConversationMessage(body)
        let formatted = try #require(message.formatting)
        #expect(formatted.html.contains(#"<th colspan="2">"#))
        #expect(formatted.html.contains("<em>Готов</em>"))
        #expect(formatted.html.contains(#"href="https://example.test/plan""#))
        #expect(formatted.currentText?.contains("🚨 Сводка") == true)
        #expect(formatted.currentText?.contains("Старая сводка") == false)
        #expect(formatted.beforeSignature?.contains("Команда проекта") == false)
        #expect(message.hasSignature)
    }

    @Test func numericReferencesDecodeOnce() {
        #expect(MailModel.stripHTML("&#128680; &#x1F534; &amp;#64; &#0;") == "🚨 🔴 &#64; &#0;")
    }

    private func mail(html: String? = nil) -> MailBody {
        var lines = [
            "Content-Type: multipart/related; boundary=rel", "",
            "--rel", "Content-Type: multipart/alternative; boundary=alt", "",
            "--alt", "Content-Type: text/plain; charset=utf-8", "",
            "[cid:logo@x]", "Объявление", "[https://images.example.test/banner.jpg]", "Подробности"
        ]
        if let html {
            lines += ["--alt", "Content-Type: text/html; charset=utf-8", "", html]
        }
        lines += [
            "--alt--", "--rel", "Content-Type: image/png", "Content-ID: <logo@x>",
            "Content-Transfer-Encoding: base64", "", bytes.base64EncodedString(), "--rel--"
        ]
        return ParsedMessage.body(of: Data(lines.joined(separator: "\r\n").utf8))
    }

    @Test("Встроенные и внешние картинки в исходном порядке, в том числе в текстовом письме Exchange")
    func multipart() {
        let html = """
            <div><img src="cid:logo@x"></div><p>Объявление</p>
            <img src='https://images.example.test/banner.jpg'><p>Подробности</p>
            """
        for letter in [mail(html: html), mail()] {
            #expect(letter.attachments.isEmpty)
            #expect(ConversationMessage(letter).parts == [
                .picture(.init(source: .embedded(bytes), alt: "", width: nil)),
                .text("Объявление"),
                .picture(.init(source: .remote(URL(string: "https://images.example.test/banner.jpg")!), alt: "", width: nil)),
                .text("Подробности")
            ])
        }
    }

    @Test("Почтовый клиент убрал картинки из текстовой копии, включая подпись")
    func htmlAndContentIDs() {
        let file = MailBody.Attachment(name: "plan.png", size: bytes.count, mimeType: "image/png", data: bytes, contentID: "logo@x")
        let html = #"<p>Привет</p><IMG ALT="План > бюджет" WIDTH=190 SRC = 'CID:logo%40x'><img src="data:image/png;base64,iVBORw0KGgo=">"#
        let message = ConversationMessage(.init(html: html, text: "Привет", attachments: [file]))
        #expect(message.parts == [
            .text("Привет"),
            .picture(.init(source: .embedded(bytes), alt: "План > бюджет", width: 190)),
            .picture(.init(source: .embedded(bytes), alt: "", width: nil))
        ])
    }

    @Test("В HTML только картинки, в текстовой копии между ними есть текст и обычная ссылка")
    func alternateText() throws {
        let html = #"<img src="cid:logo@x"><img src="https://images.example.test/banner.jpg">"#
        let message = ConversationMessage(mail(html: html))
        try #require(message.parts.count == 4)
        #expect(message.parts[1] == .text("Объявление"))
        #expect(message.parts.last == .text("Подробности"))
        let link = "Адрес [https://example.test/shop]"
        let banner = ConversationMessage(.init(html: html, text: link))
        #expect(banner.parts.last == .text(link))
    }

    @Test("Подпись отделяется по разметке даже без прощания и с текстовой копией Outlook", arguments: [
        #"id="Signature""#, #"id='x_Signature123'"#, #"class="gmail_signature" data-smartmail="gmail_signature""#,
        #"class="moz-signature""#, #"id="AppleMailSignature""#, #"class="extra MsoSignature""#
    ])
    func markedSignature(_ attribute: String) {
        let body = mail(html: """
            <img src='cid:logo@x'><p>Объявление</p>
            <div \(attribute)><img src="https://images.example.test/banner.jpg"><p>Подробности</p></div>
            """)
        let message = ConversationMessage(body)
        #expect(message.display(signatures: .full).parts == message.parts)
        #expect(message.parts.filter(\.isRemotePicture).count == 1)
        #expect(message.display(signatures: .text).parts == [
            .picture(.init(source: .embedded(bytes), alt: "", width: nil)),
            .text("Объявление"), .text("Подробности")
        ])
    }

    @Test("Скрытые картинки из подписи не занимают места в свёрнутом письме, цитата не возвращается")
    func repeatedSignature() {
        let logos = String(repeating: #"<img src='https://images.example.test/logo'>"#, count: 6)
        let body = MailBody(html: """
            <p>План</p><img src="https://images.example.test/plan">
            <div class='gmail_signature'><p>Отдел продаж</p>\(logos)</div>
            <p>Анна пишет:</p><blockquote>Старое письмо\(logos)</blockquote>
            """)
        let message = ConversationMessage(body)
        let hidden = message.display(signatures: .text)
        #expect(message.collapsed != nil)
        #expect(hidden.collapsed == nil)
        #expect(hidden.parts == [
            .text("План"),
            .picture(.init(source: .remote(URL(string: "https://images.example.test/plan")!), alt: "", width: nil)),
            .text("Отдел продаж")
        ])
    }

    @Test("Завершение текстовой подписи оставляет и текст, и картинки самого письма",
          arguments: ["-- ", "С уважением, Анна", "Best regards,", "此致"])
    func plainSignature(_ closing: String) {
        let message = ConversationMessage(.init(text: """
            Отчёт
            [https://images.example.test/report.png]
            \(closing)
            Команда
            [cid:image002]
            [https://images.example.test/footer.png]
            """))
        let parts = message.display(signatures: .text).parts
        #expect(parts.filter(\.isRemotePicture).count == 1)
        #expect(parts.last == .text(closing.trimmingCharacters(in: .whitespaces) + "\nКоманда"))
    }

    @Test("Последняя картинка и упоминание подписи в тексте не считаются подписью")
    func unsigned() {
        let message = ConversationMessage(.init(html: """
            <p>Рассмотрите с уважением к участникам.</p>
            <div title="signature">План<img width=40 src="https://images.example.test/logo.png"></div>
            """))
        #expect(message.display(signatures: .text).parts.filter(\.isRemotePicture).count == 1)
    }

    @Test("Комментарии, скрипты, пиксель 1×1 и процитированные картинки не участвуют в загрузке")
    func onlyVisibleImages() {
        let html = """
            <!-- <img src='https://images.example.test/comment'> -->
            <script>const item = '<img src="https://images.example.test/script">';</script>
            <p>Один</p><img width='1' src="https://images.example.test/pixel">
            <img data-src="https://images.example.test/other" src="//images.example.test/plan?id=2&amp;t=1">
            <p>Два</p><p>Анна пишет:</p><img src="https://images.example.test/quoted">
            """
        #expect(ConversationMessage(.init(html: html)).parts == [
            .text("Один"),
            .picture(.init(source: .remote(URL(string: "https://images.example.test/plan?id=2&t=1")!), alt: "", width: nil)),
            .text("Два")
        ])
    }

    @Test("Неподдерживаемые изображения не вызывают переходов или загрузок")
    func unsafeSources() {
        for source in ["file:///tmp/image.png", "http://images.example.test/one.png", "cid:missing",
                       "https://user@example.test/image.jpg", "data:image/svg+xml;base64,YQ==", "javascript:void(0)"] {
            let html = "<img src=\"\(source)\">"
            #expect(ConversationMessage(.init(html: html)).parts == [
                .picture(.init(source: .unavailable, alt: "", width: nil))
            ])
        }
    }

    @Test("Видимые ссылки остаются обычным текстом, разделители строк и цитаты как в переписке без картинок")
    func plainText() {
        let text = "Текст https://images.example.test/one.png\r\n[https://example.test/shop/?q=1]"
        let message = ConversationMessage(.init(text: text + "\r\n\r\nАлексей пишет:\r\n[cid:quoted]"))
        #expect(message.parts == [.text(text.replacingOccurrences(of: "\r\n", with: "\n"))])
        #expect(message.collapsed == nil)
    }

    @Test("Свернутая реплика никогда не разрезает картинку и не теряет полный текст")
    func collapsed() {
        let text = String(repeating: "я", count: 650)
        let message = ConversationMessage(.init(text: text + "\n[cid:missing]\nконец"))
        #expect(message.collapsed?.last == .text("…"))
        #expect(message.parts.last == .text("конец"))
        let pictures = ConversationMessage(.init(html: String(repeating: "<img src='cid:missing'>", count: 7)))
        #expect(pictures.collapsed?.count == 4)
        #expect(pictures.parts.count == 7)
    }
}
