import Foundation
import Testing
import TrudaybookCore
@testable import TrudaybookMail

@Suite("Перенос одного письма по IMAP")
struct IMAPMoveTests {
    @Test("COPYUID от MOVE и COPY", arguments: [
        "* OK [COPYUID 100 8 65] Moved\r\n",
        "t1 OK [copyuid 100 8 65] Copied\r\n"
    ])
    func copyUID(_ line: String) throws {
        let response = try IMAPParser.parse(Data(line.utf8))
        let result = try #require(IMAPCopyUID([response], moving: 8))
        #expect(result.uidValidity == 100)
        #expect(result.uid == 65)
    }

    @Test("Ошибку и ответ с другим письмом нельзя принять за новый UID", arguments: [
        "t1 NO [COPYUID 100 8 65] Failed", "* OK [COPYUID 100 7 65]",
        "* OK [COPYUID 100 8:9 65:66]", "* OK [COPYUID 100 8 65,67]",
        "* OK [COPYUID 0 8 65]", "* OK [COPYUID 100 8 0]", "t1 OK Moved"
    ])
    func incomplete(_ line: String) throws {
        let response = try IMAPParser.parse(Data((line + "\r\n").utf8))
        #expect(IMAPCopyUID([response], moving: 8) == nil)
    }

    @Test("После смены UIDVALIDITY в папке назначения открывается именно перемещённое письмо")
    func newMailboxVersion() async throws {
        let cache = try MailCache.inMemory()
        let account = MailAccount(id: "a", email: "a@example.test", displayName: "A", imapHost: "example.test",
                                  imapUser: "a", smtpHost: "example.test", smtpPort: 465, smtpSecurity: .tls, smtpUser: "a")
        let provider = IMAPMailProvider(account: account, cache: cache, syncSince: Date(), password: { nil })
        let folder = "Work:Projects"
        let incoming = CachedMessage(mailbox: "INBOX", uid: 8, internalDate: Date(), flags: [],
                                      header: Data("Subject: New\r\nMessage-ID: <a@example.test>\r\n\r\n".utf8), size: 1)
        let old = CachedMessage(mailbox: folder, uid: 65, internalDate: Date(), flags: [],
                                header: Data("Subject: Old\r\n\r\n".utf8), size: 1)
        try cache.resetIfNeeded(uidValidity: 10, mailbox: folder, account: "a")
        try cache.upsert([incoming, old], account: "a")
        try cache.storeBody(Data("Subject: New\r\n\r\nOK".utf8), uid: 8, mailbox: "INBOX", account: "a")
        try cache.storeBody(Data("Subject: Old\r\n\r\nX".utf8), uid: 65, mailbox: folder, account: "a")
        _ = try await provider.search("Old", inFolder: folder, fullText: false)
        let copy = IMAPCopyUID(uidValidity: 100, uid: 65)
        let moved = try await provider.recordMove(incoming, to: folder, copy: copy, keepTimeline: true)
        let letter = try #require(moved)
        #expect(letter.id == "mail:a:65:Work:Projects")
        #expect(letter.title == "New")
        #expect(letter.mail?.movedAway == false)
        #expect(cache.uidValidity(mailbox: folder, account: "a") == 100)
        let body = try await provider.peekBody(of: letter.id)
        #expect(body.text == "OK")
    }
}
