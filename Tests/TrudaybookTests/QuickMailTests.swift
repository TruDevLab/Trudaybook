import Foundation
import Testing
@testable import TrudaybookCore
@testable import TrudaybookMail

@Suite("Быстрый переход к письмам")
struct QuickMailTests {
    private let now = Date(timeIntervalSince1970: 1_790_182_800)

    private func message(_ mailbox: String, _ uid: UInt32) -> CachedMessage {
        let header = "Subject: Report \(uid)\r\nFrom: Ann <a@example.test>\r\nTo: Bob <b@example.test>\r\nCc: c@example.test\r\n\r\n"
        return CachedMessage(mailbox: mailbox, uid: uid, internalDate: now, flags: [], header: Data(header.utf8), size: 100)
    }

    @Test("Читает все папки только подключённых ящиков, не обращаясь к паролям и не меняя флаги")
    func cachedAccounts() async throws {
        let key = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        let cache = try MailCache.inMemory(sealer: key)
        func box(_ id: String, _ kind: MailAccount.Kind) -> CombinedMailProvider.Box {
            let account = MailAccount(id: id, email: "\(id)@example.test", displayName: id,
                                      imapHost: "example.test", imapUser: id, smtpHost: "example.test",
                                      smtpPort: 465, smtpSecurity: .tls, smtpUser: id, kind: kind)
            let provider = MailAccounts.provider(for: account, cache: cache, syncSince: now, password: {
                Issue.record("Локальный поиск не должен запрашивать пароль")
                return nil
            }, log: { _ in })
            return CombinedMailProvider.Box(accountID: id, name: account.email, provider: provider)
        }
        try cache.upsert([message("INBOX", 7), message("INBOX", 8), message("Work:2026", 7)], account: "A")
        try cache.markMoved([8], mailbox: "INBOX", account: "A")
        try cache.upsert([message("inbox", 7)], account: "B")
        try cache.upsert([message("INBOX", 7)], account: "C")
        let plain = "Content-Type: text/plain; charset=utf-8\r\n\r\n" + String(repeating: "я", count: 1600)
        let html = "Content-Type: text/html; charset=utf-8\r\n\r\n<p>Протокол</p>"
        try cache.storeBody(Data(plain.utf8), uid: 7, mailbox: "INBOX", account: "A")
        try cache.storeBody(Data(html.utf8), uid: 7, mailbox: "inbox", account: "B")
        try cache.storeBody(Data(repeating: 65, count: 70_000), uid: 7, mailbox: "Work:2026", account: "A")
        let provider = CombinedMailProvider([box("A", .imap), box("B", .exchange)])
        let result = await provider.localMessages()
        #expect(result.map(\.id).sorted() == ["mail:A:7:INBOX", "mail:A:7:Work:2026", "mail:B:7:inbox"])
        #expect(result.allSatisfy { $0.mail?.isRead == false })
        let first = try #require(result.first { $0.id == "mail:A:7:INBOX" }?.mail)
        #expect(first.from.name == "Ann")
        #expect(first.to.first?.name == "Bob")
        #expect(first.cc.first?.address == "c@example.test")
        #expect(first.snippet == String(repeating: "я", count: 1024))
        #expect(result.first { $0.id == "mail:B:7:inbox" }?.mail?.snippet.contains("Протокол") == true)
        #expect(result.first { $0.id == "mail:A:7:Work:2026" }?.mail?.snippet.isEmpty == true)
        #expect(MailItemID.folderID(of: "mail:A:7:Work:2026") == "A:Work:2026")
        #expect(cache.message(uid: 7, mailbox: "INBOX", account: "A")?.flags == [])
    }

    @Test("Для поиска пропускает вложения и повреждённый параметр MIME, берёт простой текст")
    func snippet() {
        let body = [
            "Content-Type: multipart/mixed; *=unknown; boundary=x", "",
            "--x", "Content-Type: text/plain", "Content-Disposition: attachment", "", "Attachment",
            "--x", "Content-Type: text/html", "", "<p>Alternative</p>",
            "--x", "Content-Type: text/plain", "", "Body", "--x--", ""
        ].joined(separator: "\r\n")
        #expect(CachedItem.snippet(Data(body.utf8)) == "Body")
    }

    @Test("Обход страниц сохраняет письма с одинаковой датой и маленькие папки")
    func fairPages() async throws {
        let cache = try MailCache.inMemory()
        try cache.upsert((1...300).map { message("INBOX", UInt32($0)) } + [message("Archive", 1)], account: "A")
        let result = await cache.localMessages(account: "A", headers: [:], limit: 260)
        #expect(result.count == 260)
        #expect(Set(result.map(\.id)).count == 260)
        #expect(result.contains { $0.id == "mail:A:1:Archive" })
        let interrupted = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await cache.localMessages(account: "A", headers: [:])
        }
        #expect(await interrupted.value.isEmpty)
    }

    @Test("В демонстрации есть черновики и отправленные, в архиве нет дублей")
    func demoFolders() async throws {
        let demo: any MailProvider = DemoMailProvider(clock: { [now] in now })
        let mail = OutgoingMail(to: [], subject: "Тест", text: "Содержимое")
        let draft = try await demo.saveDraft(mail)
        try await demo.send(mail, replyingTo: nil)
        let result = await demo.localMessages()
        #expect(result.count == Set(result.map(\.id)).count)
        #expect(result.contains { $0.id == "mail:demo:\(draft)" })
        #expect(result.contains { $0.id == "mail:demo:sent-0" })
    }
}
