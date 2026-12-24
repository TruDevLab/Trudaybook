import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Подписи и рекламные блоки в мессенджере")
struct ConversationFooterTests {
    private let sender = "Озерова Марина Павловна"
    private let request = "Добрый день!\n\n1. Подготовьте сводку.\n2. Уточните даты.\n\nСпасибо."
    private let contact = """
        Марина Озёрова
        Помощник директора
        ООО «Маяк»
        Тел. : +7 (000) 000-00-00, доб. 123
        """
    private let schedule = #"<img src="cid:first"><img src="cid:second"><p>Внимание! Вход через главный зал.</p>"#
    private let button = "Закажите на САЙТЕ<https://shop.example.test/promo?q=%D0%9C&utm_medium=mail>"

    @Test("В переписке остаются оба поручения и благодарность, контакты, логотип и сайт можно раскрыть")
    func signatureWithLogo() throws {
        let text = request + "\n\n" + contact + "\n[cid:badge]\n<https://company.example.test/>"
        let html = text.replacingOccurrences(of: "\n", with: "<br>")
            .replacingOccurrences(of: "[cid:badge]", with: "<img src='cid:badge'>")
            .replacingOccurrences(of: "<https://company.example.test/>", with: "<a href='https://company.example.test/'>https://company.example.test/</a>")
        let logo = MailBody.Attachment(name: "mark.png", size: 2, mimeType: "image/png", data: Data([1, 2]), contentID: "badge")
        for letter in [MailBody(text: text), MailBody(html: html, attachments: [logo]),
                       MailBody(html: html, text: text.replacingOccurrences(of: "\n", with: "\r\n"), attachments: [logo])] {
            let message = ConversationMessage(letter, sender: sender)
            #expect(message.hasSignature)
            #expect(message.display(signatures: .hidden).parts == [.text(request)])
            #expect(message.display(signatures: .text).parts.first == .text(request + "\n\n" + contact))
            #expect(!message.display(signatures: .text).hasEmbeddedPictures)
            #expect(message.display(signatures: .full).parts.count == 3)
        }
    }

    @Test("Две иллюстрации и предупреждение остаются, рекламный баннер вместе с адресом магазина скрывается")
    func banner() {
        let address = "https://news.example.test/banners/sale.jpg"
        let html = schedule + "<img src='\(address)'><p><a href='https://shop.example.test'>Закажите на САЙТЕ</a></p>"
        let plain = "[cid:first]\n[cid:second]\nВнимание! Вход через главный зал.\n\n[\(address)]\n\n\(button)"
        for letter in [MailBody(html: html), MailBody(text: plain), MailBody(html: html, text: plain),
                       MailBody(text: plain.replacingOccurrences(of: address, with: "cid:promotion"))] {
            let message = ConversationMessage(letter)
            let shown = message.display(signatures: .hidden)
            #expect(shown.parts.count == 3)
            #expect(shown.parts.last == .text("Внимание! Вход через главный зал."))
            #expect(shown.parts.filter(\.isRemotePicture).isEmpty)
            #expect(message.display(signatures: .full).parts.count == 5)
        }
    }

    @Test("Явная подпись без рисунков, в том числе в HTML без прощания")
    func textSignature() {
        for letter in [MailBody(text: "Договорились.\n\nС уважением,\nМарина"),
                       MailBody(html: "<p>Договорились.</p><div id='Signature'>Отдел закупок</div>", text: "Договорились.\nОтдел закупок"),
                       MailBody(text: "Договорились.\n-- \nОтдел закупок")] {
            let message = ConversationMessage(letter)
            #expect(message.display(signatures: .hidden).parts == [.text("Договорились.")])
            #expect(message.display(signatures: .text).parts == message.parts)
        }
    }

    @Test("После контактной подписи идёт баннер с длинной ссылкой из нескольких строк")
    func contactAndPromotion() {
        let link = "Закажите на сайте<https://shop.example.test/promo?q=\n%20%20%20\n%20%20&ut\nm_medium=email>"
        let text = request + "\n\n" + contact + "\n[cid:logo]\n[cid:banner]\n" + link
        let message = ConversationMessage(.init(text: text), sender: sender)
        #expect(message.display(signatures: .hidden).parts == [.text(request)])
    }

    @Test("Имя без контактов, схема с отслеживаемой ссылкой и письмо из одного баннера остаются целиком")
    func noFooter() {
        for letter in [MailBody(text: "Спасибо.\nМарина Озёрова\nПодтвердите время встречи."),
                       MailBody(text: "Маршрут\n[https://example.test/banners/map.png]\nСхема<https://example.test/?utm_source=mail>"),
                       MailBody(html: schedule + "<img src='https://example.test/banners/map.png'>"),
                       MailBody(text: "Схема\n[https://example.test/banners/order.png]\n\(button)\nПришлите мне договор."),
                       MailBody(text: "[https://example.test/banners/sale.jpg]\n\(button)"),
                       MailBody(html: "<div class='signature'>Весь текст</div>")] {
            let message = ConversationMessage(letter, sender: sender)
            #expect(!message.hasSignature)
            #expect(message.display(signatures: .hidden).parts == message.parts)
        }
    }

    @Test("Длинный текст можно развернуть отдельно от скрытой подписи")
    func longText() {
        let body = String(repeating: "Важно. ", count: 180) + "Спасибо."
        let footer = "<div class='gmail_signature'>Марина<img src='https://example.test/logo.png'></div>"
        let message = ConversationMessage(.init(html: "<p>\(body)</p>" + footer))
        let visible = message.display(signatures: .hidden)
        #expect(visible.collapsed != nil)
        #expect(visible.parts == [.text(body)])
        #expect(message.parts.filter(\.isRemotePicture).count == 1)
    }
}
