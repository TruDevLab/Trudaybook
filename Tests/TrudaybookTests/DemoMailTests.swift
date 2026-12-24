import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Переписка в тестовом ящике")
struct DemoMailTests {
    private func provider(hour: Int = 10, minute: Int = 15) -> any MailProvider {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: hour, minute: minute))!
        return DemoMailProvider(clock: { now }, calendar: calendar)
    }

    @Test("Входящие и отправленные связаны заголовками, чтение предпросмотра не меняет отметку")
    func sampleThread() async throws {
        let demo = provider()
        let inbox = try await demo.messages(inFolder: "INBOX", limit: 30)
        let sent = try await demo.messages(inFolder: "Sent", limit: 30)
        let first = try #require(inbox.first { $0.id == "mail:demo:20260923-4" })
        let reply = try #require(sent.first { $0.mail?.inReplyTo == first.mail?.messageID })
        let latest = try #require(inbox.first { $0.mail?.inReplyTo == reply.mail?.messageID })
        #expect(first.time < reply.time && reply.time < latest.time)
        #expect(latest.mail?.references == [first, reply].compactMap { $0.mail?.messageID })
        #expect(reply.mail?.from == Demo.me)
        for item in [first, reply, latest] {
            let body = try await demo.peekBody(of: item.id)
            #expect(body.text == item.mail?.snippet)
        }
        let reloaded = try await demo.messages(inFolder: "INBOX", limit: 30)
        #expect(reloaded.first { $0.id == latest.id }?.mail?.isRead == false)
    }

    @Test("Ответ с телефона не появляется до времени отправки")
    func noFutureReply() async throws {
        let demo = provider(hour: 9, minute: 15)
        let inbox = try await demo.messages(inFolder: "INBOX", limit: 30)
        let sent = try await demo.messages(inFolder: "Sent", limit: 30)
        let first = try #require(inbox.first { $0.id == "mail:demo:20260923-4" })
        #expect(first.mail?.isAnsweredOnServer == false)
        #expect(!sent.contains { $0.mail?.inReplyTo == first.mail?.messageID })
    }

    @Test("Ответ из редактора сохраняет текст, вложения и цепочку без второго ответа с телефона")
    func manualReply() async throws {
        let demo = provider()
        let inbox = try await demo.messages(inFolder: "INBOX", limit: 30)
        let latest = try #require(inbox.first { $0.id == "mail:demo:20260923-8" })
        let body = try await demo.peekBody(of: latest.id)
        var reply = try #require(ReplyBuilder.reply(to: latest, body: body, all: false, ownAddresses: demo.ownAddresses))
        reply.text = "Отлично, спасибо!"
        reply.attachments = [.init(name: "plan.txt", size: 2, mimeType: "text/plain", data: Data("OK".utf8))]
        try await demo.send(reply, replyingTo: latest.id)
        let sent = try await demo.messages(inFolder: "Sent", limit: 30)
        let replies = sent.filter { $0.mail?.inReplyTo == latest.mail?.messageID }
        #expect(replies.count == 1)
        let message = try #require(replies.first)
        #expect(message.mail?.messageID != nil)
        #expect(message.mail?.references == reply.references)
        #expect(message.mail?.hasAttachments == true)
        let stored = try await demo.peekBody(of: message.id)
        #expect(stored.text == MessageBuilder.plainText(of: reply))
        #expect(stored.attachments == reply.attachments)
        #expect(stored.html?.contains(reply.text) == true)
    }
}
