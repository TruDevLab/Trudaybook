import Foundation
import Testing
import TrudaybookCore

@Suite("Локальные черновики")
struct DraftRecoveryTests {
    @Test func encryptedDraftSurvivesReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = DataSealer.newKeyData()
        let sealer = try #require(DataSealer(keyData: key))
        let store = try DraftRecoveryStore(directory: directory, sealer: sealer)
        let id = UUID()
        var mail = OutgoingMail(to: [Person(name: nil, address: "test@example.test")],
                                subject: "Локальная тема", text: "Первый текст",
                                accountID: "box", attachments: [.init(name: "test.txt", size: 3, mimeType: "text/plain", data: Data([1, 2, 3]))])
        mail.recoveryID = id
        mail.recoveryRichText = Data([4, 5, 6])
        try store.save(.init(id: id, mail: mail, replyID: "reply"))
        mail.text = "Последние изменения"
        mail.draftHandle = "remote-id"
        try store.save(.init(id: id, mail: mail, replyID: "reply"))
        let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("draft")
        let encrypted = try Data(contentsOf: file)
        #expect(DataSealer.isSealed(encrypted))
        #expect(encrypted.range(of: Data(mail.text.utf8)) == nil)
        let restored = try DraftRecoveryStore(directory: directory, sealer: sealer)
        #expect(restored.all.count == 1)
        #expect(restored.all.first?.mail == mail)
        #expect(restored.all.first?.replyID == "reply")
        let unrelatedKey = try #require(DataSealer(keyData: DataSealer.newKeyData()))
        #expect(try DraftRecoveryStore(directory: directory, sealer: unrelatedKey).all.isEmpty)
        try restored.remove(id)
        #expect(try DraftRecoveryStore(directory: directory, sealer: sealer).all.isEmpty)
    }
}
