import Foundation
import Testing
@testable import TrudaybookCore
@testable import TrudaybookMail

@Suite("Шифрование кэша писем")
struct MailCacheSealingTests {
    @Test func markFolderReadPreservesOtherFlagsAndFolders() throws {
        let cache = try MailCache.inMemory()
        func letter(_ mailbox: String, _ uid: UInt32, _ flags: [String]) -> CachedMessage {
            CachedMessage(mailbox: mailbox, uid: uid, internalDate: .distantPast, flags: flags,
                          header: Data(), size: 0)
        }
        try cache.upsert([
            letter("Work", 1, ["\\Answered"]), letter("Work", 2, ["\\seen"]), letter("Work", 3, [MailCache.movedFlag]),
            letter("Work/Projects", 1, []),
        ], account: "A")
        try cache.upsert([letter("Work", 1, [])], account: "B")
        try cache.markFolderRead("Work", account: "A")
        #expect(cache.message(uid: 1, mailbox: "Work", account: "A")?.flags == ["\\Answered", "\\Seen"])
        #expect(cache.message(uid: 2, mailbox: "Work", account: "A")?.flags == ["\\seen"])
        #expect(cache.message(uid: 3, mailbox: "Work", account: "A")?.flags == [MailCache.movedFlag])
        #expect(cache.message(uid: 1, mailbox: "Work/Projects", account: "A")?.flags == [])
        #expect(cache.message(uid: 1, mailbox: "Work", account: "B")?.flags == [])
    }
    @Test("Подсказки получают только небольшой фрагмент из кэша своего ящика")
    func completionExcerpt() async throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let cache = try MailCache.inMemory(sealer: key)
        let letter = Data("Content-Type: text/plain; charset=utf-8\r\n\r\nСмета на пятницу".utf8)
        try cache.storeBody(letter, uid: 3, mailbox: "INBOX", account: "a")
        #expect(await cache.excerpt(of: "mail:a:3:INBOX", account: "a") == "Смета на пятницу")
        #expect(await cache.excerpt(of: "mail:b:3:INBOX", account: "a") == nil)
        #expect(await cache.excerpt(of: "mail:a:4:INBOX", account: "a") == nil)
        try cache.storeBody(letter + Data(repeating: 65, count: 1 << 20), uid: 3, mailbox: "INBOX", account: "a")
        #expect(await cache.excerpt(of: "mail:a:3:INBOX", account: "a") == nil)
    }

    @Test("Заголовки и тела на диске зашифрованы, чужой ключ не читает, подделка не проходит")
    func шифр() throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let plain = Data("Subject: Секрет\r\n\r\n".utf8)
        let sealed = try key.seal(plain)
        #expect(DataSealer.isSealed(sealed))
        #expect(!sealed.contains(plain))
        #expect(key.open(sealed) == plain)
        let other = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        #expect(other.open(sealed) == nil)
        var tampered = sealed
        tampered[tampered.count - 1] ^= 0xFF
        #expect(key.open(tampered) == nil)
        // Старая запись открытым текстом читается как есть.
        #expect(key.open(plain) == plain)
        #expect(DataSealer(keyData: Data(count: 16)) == nil)
    }

    @Test("Кэш с ключом: пишет шифром, читает обратно")
    func кэш() throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let cache = try MailCache.inMemory(sealer: key)
        let header = Data("Subject: Отчёт\r\nFrom: a@x\r\n\r\n".utf8)
        try cache.upsert([CachedMessage(mailbox: "INBOX", uid: 1, internalDate: Date(), flags: [], header: header, size: 10)],
                         account: "a")
        try cache.storeBody(Data("тело".utf8), uid: 1, mailbox: "INBOX", account: "a")
        #expect(cache.body(uid: 1, mailbox: "INBOX", account: "a") == Data("тело".utf8))
        #expect(cache.message(uid: 1, mailbox: "INBOX", account: "a")?.header == header)
    }

    @Test("Вернувшееся во Входящие письмо: прежняя унесённая копия забывается, остальные — нет")
    func возврат() throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let cache = try MailCache.inMemory(sealer: key)
        func header(_ id: String) -> Data { Data("Message-ID: <\(id)>\r\nSubject: x\r\n\r\n".utf8) }
        try cache.upsert([
            CachedMessage(mailbox: "INBOX", uid: 1, internalDate: Date(), flags: [], header: header("a@x"), size: 1),
            CachedMessage(mailbox: "INBOX", uid: 2, internalDate: Date(), flags: [],
                          header: Data("References: <a@x>\r\n".utf8) + header("b@x"), size: 1),
            CachedMessage(mailbox: "INBOX", uid: 3, internalDate: Date(), flags: [], header: header("a@x"), size: 1),
        ], account: "a")
        try cache.markMoved([1, 2], mailbox: "INBOX", account: "a")
        try cache.deleteMoved(messageID: "a@x", mailbox: "INBOX", account: "a")
        #expect(cache.message(uid: 1, mailbox: "INBOX", account: "a") == nil)
        #expect(cache.message(uid: 2, mailbox: "INBOX", account: "a") != nil)
        // Новая копия (не унесённая) остаётся.
        #expect(cache.message(uid: 3, mailbox: "INBOX", account: "a") != nil)
    }
}
