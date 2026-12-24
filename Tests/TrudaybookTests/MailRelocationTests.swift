import Foundation
import Testing
import TrudaybookCore
@testable import TrudaybookMail

@Suite("Кэш при перемещении письма из чата")
struct MailRelocationTests {
    private let original = CachedMessage(
        mailbox: "INBOX", uid: 7, internalDate: Date(timeIntervalSince1970: 1234), flags: ["\\Seen"],
        header: Data("Message-ID: <a@example.test>\r\nSubject: A\r\n\r\n".utf8), size: 23
    )
    private let body = Data("С вложением".utf8)

    @Test("Сохраняются тело и флаги, возврат из другой папки убирает только исходную копию")
    func roundTrip() throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let cache = try MailCache.inMemory(sealer: key)
        var reply = original
        reply.uid = 8
        reply.header = Data("Message-ID: <b@example.test>\r\nReferences: <a@example.test>\r\n\r\n".utf8)
        try cache.upsert([original, reply], account: "a")
        try cache.upsert([original], account: "b")
        try cache.markMoved([reply.uid], mailbox: "INBOX", account: "a")
        try cache.storeBody(body, uid: 7, mailbox: "INBOX", account: "a")

        let archived = try #require(try cache.relocate(original, to: "Archive", uid: 19, keepTimeline: true, account: "a"))
        #expect(archived.mailbox == "Archive" && archived.uid == 19)
        #expect(archived.header == original.header && archived.flags == original.flags)
        #expect(cache.latest(mailbox: "INBOX", account: "a", limit: 10).isEmpty)
        #expect(cache.body(uid: 7, mailbox: "INBOX", account: "a") == body)
        #expect(cache.body(uid: 19, mailbox: "Archive", account: "a") == body)
        #expect(cache.message(uid: 7, mailbox: "INBOX", account: "b") == original)
        #expect(cache.message(uid: 19, mailbox: "Archive", account: "b") == nil)

        let filed = try #require(try cache.relocate(archived, to: "Work/A", uid: 19, keepTimeline: false, account: "a"))
        #expect(cache.message(uid: 19, mailbox: "Archive", account: "a") == nil)
        #expect(cache.body(uid: 19, mailbox: "Archive", account: "a") == nil)
        let restored = try #require(try cache.relocate(filed, to: "INBOX", uid: 42, keepTimeline: false, account: "a"))
        #expect(restored.mailbox == "INBOX" && restored.uid == 42)
        #expect(cache.body(uid: 42, mailbox: "INBOX", account: "a") == body)
        #expect(cache.message(uid: 7, mailbox: "INBOX", account: "a") == nil)
        #expect(cache.body(uid: 7, mailbox: "INBOX", account: "a") == nil)
        #expect(cache.message(uid: 8, mailbox: "INBOX", account: "a") != nil)
    }

    @Test("Без нового UID тело открывается по старому номеру, из папки письмо уходит")
    func awaitingUID() throws {
        let cache = try MailCache.inMemory()
        try cache.upsert([original], account: "a")
        try cache.storeBody(body, uid: 7, mailbox: "INBOX", account: "a")
        let result = try cache.relocate(original, to: "Work", uid: nil, keepTimeline: false, account: "a")
        #expect(result == nil)
        #expect(cache.latest(mailbox: "INBOX", account: "a", limit: 10).isEmpty)
        #expect(cache.latest(mailbox: "Work", account: "a", limit: 10).isEmpty)
        #expect(cache.body(uid: 7, mailbox: "INBOX", account: "a") == body)
    }
}
