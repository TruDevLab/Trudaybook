import Foundation
import Testing
@testable import TrudaybookCore
@testable import TrudaybookMail

@Suite("Exchange — перенос одного письма из чата")
struct EWSMoveTests {
    private func moveResponse(_ items: String, error: String? = nil) throws -> XMLTreeNode {
        try XMLTreeNode.parse(Data("""
            <m:MoveItemResponse xmlns:m="m" xmlns:t="t"><m:ResponseMessages>
            <m:MoveItemResponseMessage ResponseClass="\(error == nil ? "Success" : "Error")">
            <m:ResponseCode>\(error ?? "NoError")</m:ResponseCode><m:Items>\(items)</m:Items>
            </m:MoveItemResponseMessage></m:ResponseMessages></m:MoveItemResponse>
            """.utf8))
    }

    @Test("Перенос возвращает новый Id только из прямого ответа на одно письмо")
    func movedID() throws {
        let item = #"<t:Message><t:ItemId Id="B2=" ChangeKey="CQ"/><t:ReferenceItemId Id="old"/></t:Message>"#
        #expect(try EWSRequest.parseMovedID(moveResponse(item)) == "B2=")
        #expect(try EWSRequest.parseMovedID(moveResponse("")) == nil)
        #expect(try EWSRequest.parseMovedID(moveResponse(item + item)) == nil)
        #expect(throws: MailNetworkError.gone("ErrorItemNotFound")) {
            try EWSRequest.parseMovedID(moveResponse("", error: "ErrorItemNotFound"))
        }
    }

    @Test("Без Id в ответе нужен единственный точный результат в целевой папке")
    func fallback() throws {
        let query = EWSRequest.findMovedItem(in: "A&B", messageID: "m&2@test")
        #expect(query.contains(#"<t:FolderId Id="A&amp;B"/>"#))
        #expect(query.contains(#"<t:Constant Value="&lt;m&amp;2@test&gt;"/>"#))
        let received = try #require(EWSRequest.parseDate("2026-09-23T07:48:00Z"))
        func find(_ count: Int, id: String = "m@test", at time: Date = received) throws -> String? {
            let response = try XMLTreeNode.parse(Data("""
                <FindItemResponse><ResponseMessages><FindItemResponseMessage ResponseClass="Success">
                <RootFolder TotalItemsInView="\(count)" IncludesLastItemInRange="true"><Items>
                <Message><ItemId Id="B2="/><DateTimeReceived>2026-09-23T07:48:00Z</DateTimeReceived>
                <InternetMessageId>&lt;m@test&gt;</InternetMessageId></Message></Items></RootFolder>
                </FindItemResponseMessage></ResponseMessages></FindItemResponse>
                """.utf8))
            return try EWSRequest.parseFoundMove(response, messageID: id, received: time)
        }
        #expect(try find(1) == "B2=")
        #expect(try find(2) == nil)
        #expect(try find(1, id: "another@test") == nil)
        #expect(try find(1, at: received.addingTimeInterval(60)) == nil)
    }

    private func fixture(in folder: String) throws -> (EWSMailProvider, MailCache, CachedMessage) {
        let cache = try MailCache.inMemory()
        let account = try #require(MailAccount.exchange(email: "me@example.test", name: "",
                                                       server: "exchange.example.test", login: ""))
        let provider = EWSMailProvider(account: account, cache: cache, syncSince: Date(), password: { nil })
        let uid = try cache.localUID(for: "A1", account: account.id)
        let header = Data("Subject: Hello\r\nMessage-ID: <mail@test>\r\n\r\n".utf8)
        let initial = CachedMessage(mailbox: folder, uid: uid, internalDate: Date(), flags: ["\\Seen"],
                                    header: header, size: 0)
        try cache.upsert([initial], account: account.id)
        try cache.storeBody(header + Data("Text".utf8), uid: uid, mailbox: folder, account: account.id)
        return (provider, cache, initial)
    }

    @Test("В архив, в другую папку и обратно — одно письмо в чате, тот же текст, разные серверные Id")
    func roundTrip() async throws {
        let (provider, cache, initial) = try fixture(in: "inbox")
        let account = provider.account
        var source = initial
        for (target, remote) in [("archiveID", "A2"), ("projectsID", "A3"), ("inbox", "A4")] {
            let result = try await provider.recordMove(source, to: target, movedID: remote)
            let moved = try #require(result)
            let (folder, newUID) = try #require(CachedItem.parse(moved.id))
            #expect(folder == target)
            #expect(newUID != source.uid)
            #expect(moved.mail?.isRead == true)
            #expect(moved.mail?.movedAway == false)
            #expect(cache.remoteID(uid: source.uid, account: account.id) == nil)
            #expect(cache.remoteID(uid: newUID, account: account.id) == remote)
            let body = try await provider.peekBody(of: moved.id)
            #expect(body.text == "Text")
            let original = cache.message(uid: initial.uid, mailbox: "inbox", account: account.id)
            if target == "inbox" {
                #expect(original == nil)
            } else {
                #expect(original?.flags.contains(MailCache.movedFlag) == true)
            }
            let local = await provider.localMessages()
            #expect(local.map(\.id) == [moved.id])
            source = try #require(cache.message(uid: newUID, mailbox: folder, account: account.id))
        }
    }

    @Test("При неизвестном новом Id текст остаётся доступен, прежний серверный адрес больше не используется")
    func missingID() async throws {
        let (provider, cache, source) = try fixture(in: "sentitems")
        let account = provider.account
        let moved = try await provider.recordMove(source, to: "projectsID", movedID: nil)
        #expect(moved == nil)
        #expect(cache.remoteID(uid: source.uid, account: account.id) == nil)
        #expect(cache.latest(mailbox: source.mailbox, account: account.id, limit: 1).isEmpty)
        #expect(cache.latest(mailbox: "projectsID", account: account.id, limit: 1).isEmpty)
        let old = CachedItem.id(account: account.id, mailbox: source.mailbox, uid: source.uid)
        let body = try await provider.peekBody(of: old)
        #expect(body.text == "Text")
    }
}
