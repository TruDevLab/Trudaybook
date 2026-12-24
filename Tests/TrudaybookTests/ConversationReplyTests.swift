import AppKit
import Testing
@testable import TrudaybookCore

@Suite("Быстрый ответ в мессенджере")
@MainActor
struct ConversationReplyTests {
    private let me = Person(name: "Я", address: "me@example.test")
    private let author = Person(name: "Анна", address: "anna@example.test")
    private let colleague = Person(name: "Иван", address: "ivan@example.test")
    private let file = MailBody.Attachment(name: "план.txt", size: 2, mimeType: "text/plain", data: Data([65, 66]))

    private func draft() throws -> OutgoingMail {
        let info = MailInfo(accountID: "work", from: author, to: [me, colleague], cc: [me],
                            messageID: "second@example.test", references: ["first@example.test"])
        let item = TimelineItem(id: "mail:work:2", title: "План", time: Date(), detail: .mail(info))
        var reply = try #require(ReplyBuilder.reply(to: item, body: nil, all: true, ownAddresses: ["me@example.test"]))
        reply.accountID = info.accountID
        return reply
    }

    @Test func recipientModeKeepsThreadButDropsQuoteAndBlindCopy() throws {
        var reply = try draft()
        reply.bcc = [me]
        reply.quote = OutgoingMail.Quote(attribution: "Анна", html: nil, text: "Исходное письмо")
        for all in [false, true] {
            let text = "  Всё <готово> & проверено\n  Вторая строка  "
            let mail = ConversationReply.compose(reply, text: NSAttributedString(string: text), files: [],
                                                 all: all, signature: NSAttributedString())
            #expect(mail.to == [author])
            #expect(mail.cc == (all ? [colleague] : []))
            #expect(mail.bcc.isEmpty)
            #expect(mail.quote == nil)
            #expect(mail.accountID == "work")
            #expect(mail.subject == "Re: План")
            #expect(mail.inReplyTo == "second@example.test")
            #expect(mail.references == ["first@example.test", "second@example.test"])
            #expect(mail.text == text)
            #expect(mail.html?.contains("&lt;готово&gt; &amp;") == true)
        }
    }

    @Test func onlyActualRecipientsMustHaveAddresses() throws {
        var reply = try draft()
        reply.cc = [Person(name: "Иван", address: nil)]
        #expect(ConversationReply.canSend(reply, text: "Да", files: [], all: false))
        #expect(!ConversationReply.canSend(reply, text: "Да", files: [], all: true))
        reply.cc = [colleague]
        reply.to = []
        #expect(!ConversationReply.canSend(reply, text: "Да", files: [], all: true))
        reply.to = [Person(name: "Анна", address: " ")]
        #expect(!ConversationReply.canSend(reply, text: "Да", files: [], all: false))
    }

    @Test func recipientChangesApplyToThisReplyAndRespectSendMode() throws {
        let reply = try draft()
        var people = ConversationRecipients(reply)
        people.remove(author)
        #expect(!ConversationReply.canSend(people.applying(to: reply), text: "Да", files: [], all: true))
        people.move(colleague)
        let added = Person.parseList("Ольга <olga@example.test>; alex@example.test")
        #expect(people.add(added, copy: false) == .added)
        #expect(people.add([author], copy: true) == .added)
        people.move(added[1])
        let edited = people.applying(to: reply)
        #expect(reply.to == [author])
        #expect(reply.cc == [colleague])
        for all in [false, true] {
            #expect(ConversationReply.canSend(edited, text: "Да", files: [], all: all))
            let mail = ConversationReply.compose(edited, text: NSAttributedString(string: "Да"), files: [],
                                                 all: all, signature: NSAttributedString())
            #expect(mail.to == [colleague, added[0]])
            #expect(mail.cc == (all ? [author, added[1]] : []))
            #expect(mail.accountID == reply.accountID)
            #expect(mail.inReplyTo == reply.inReplyTo)
            #expect(mail.references == reply.references)
        }
    }

    @Test func malformedAndRepeatedAddressesNeverPartiallyChangeRecipients() throws {
        let original = ConversationRecipients(try draft())
        var people = original
        let duplicate = Person(name: "Другой текст", address: "IVAN@Example.test")
        #expect(people.add([me, duplicate], copy: false) == .duplicate)
        #expect(people.add([author], copy: true) == .duplicate)
        #expect(people.add([me, me], copy: true) == .duplicate)
        #expect(people.add([], copy: true) == .invalid)
        let unsafe = Person(name: "Анна\r\nBcc: other@example.test", address: "new@example.test")
        #expect(people.add([unsafe], copy: false) == .invalid)
        for address in ["", "не адрес", "one@two@three", "x@example.test\nBcc: other@example.test"] {
            #expect(people.add([me, Person(name: nil, address: address)], copy: true) == .invalid)
        }
        #expect(people == original)
    }

    @Test func fileCanReplaceTextButMustHaveData() throws {
        let reply = try draft()
        #expect(!ConversationReply.canSend(reply, text: "", files: [], all: false))
        #expect(!ConversationReply.canSend(reply, text: " \t\n  ", files: [], all: true))
        #expect(ConversationReply.canSend(reply, text: "", files: [file], all: true))
        let mail = ConversationReply.compose(reply, text: NSAttributedString(), files: [file],
                                             all: true, signature: NSAttributedString())
        #expect(mail.attachments == [file])
        #expect(mail.text.isEmpty)
        var missing = file
        missing.data = nil
        #expect(!ConversationReply.canSend(reply, text: "См. файл", files: [missing], all: true))
    }

    @Test func formattingIsSharedByMessageAndRecoveryWithoutChangingEditorText() throws {
        let reply = try draft()
        let font = NSFont.systemFont(ofSize: RichTextHTML.bodySize)
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        let text = NSMutableAttributedString(string: "План", attributes: [.font: bold])
        text.append(NSAttributedString(string: " на завтра", attributes: [.font: italic]))
        text.append(NSAttributedString(string: "\n• Обсудить\n• Утвердить\n"))
        text.append(NSAttributedString(string: "Материалы", attributes: [.link: "https://example.test/plan"]))
        let original = NSAttributedString(attributedString: text)
        let signature = NSAttributedString(string: "Команда", attributes: [.underlineStyle: 1])
        let recovery = ConversationReply.body(text: text, signature: signature)
        let mail = ConversationReply.compose(reply, text: text, files: [], all: false, signature: signature)
        let html = try #require(mail.html)
        #expect(html.contains("<b>План</b>"))
        #expect(html.contains("<i> на завтра</i>"))
        #expect(html.contains("<ul><li>Обсудить</li><li>Утвердить</li></ul>"))
        #expect(html.contains("<a href=\"https://example.test/plan\">Материалы</a>"))
        #expect(html.contains("<u>Команда</u>"))
        #expect(mail.text == "План на завтра\n• Обсудить\n• Утвердить\nМатериалы\n\nКоманда")
        #expect(text.isEqual(to: original))
        text.mutableString.append("Правка после сохранения")
        #expect(recovery.string == mail.text)
        #expect(RichTextHTML.html(from: recovery) == html)
    }

    @Test func signatureKeepsFormattingAndLogoSeparateFromFiles() throws {
        let reply = try draft()
        let png = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1,
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB,
                                                bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        let logo = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: png))
        logo.bounds = CGRect(x: 0, y: 0, width: 120, height: 60)
        let signature = NSMutableAttributedString(string: "Команда", attributes: [.underlineStyle: 1])
        signature.append(NSAttributedString(attachment: logo))
        let mail = ConversationReply.compose(reply, text: NSAttributedString(string: "Готово"), files: [file],
                                             all: false, signature: signature)
        #expect(mail.text == "Готово\n\n" + signature.string)
        #expect(mail.html?.contains("<u>Команда</u>") == true)
        #expect(mail.attachments == [file])
        #expect(mail.inlineImages.count == 1)
        #expect(mail.inlineImages.first?.data == png)
        let id = try #require(mail.inlineImages.first?.contentID)
        #expect(mail.html?.contains("cid:\(id)") == true)
        let sent = MailBody(html: MessageBuilder.htmlDocument(of: mail), text: MessageBuilder.plainText(of: mail),
                            attachments: mail.inlineImages)
        let message = ConversationMessage(sent)
        #expect(message.hasEmbeddedPictures)
        let hidden = message.display(signatures: .text)
        #expect(!hidden.hasEmbeddedPictures)
        #expect(hidden.parts == [.text("Готово\n\nКоманда")])
    }
}
