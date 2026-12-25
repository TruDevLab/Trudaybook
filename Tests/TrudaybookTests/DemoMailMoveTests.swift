import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Перенос одного письма в тестовом ящике")
struct DemoMailMoveTests {
    private let now = Date(timeIntervalSince1970: 1_790_158_500) // 23 сентября 2026 года

    private func provider() -> any MailProvider {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return DemoMailProvider(clock: { [now] in now }, calendar: calendar)
    }

    @Test("При переносе остаются тело, соседние письма и одна актуальная копия в поиске и кэше")
    func inboxToArchiveToProjectsAndBack() async throws {
        let demo = provider()
        let inbox = try await demo.messages(inFolder: "INBOX", limit: 500)
        let original = try #require(inbox.first { $0.id == "mail:demo:20260923-4" })
        let neighbor = try #require(inbox.first { $0.id == "mail:demo:20260923-8" })
        let body = try await demo.peekBody(of: original.id)
        try await demo.setRead(false, itemID: original.id)
        var current = original
        for folder in ["Archive", "Work/Projects", "INBOX"] {
            let moved = try await demo.moveMessage(current, to: folder)
            current = try #require(moved)
            #expect(current.id == original.id && current.mail?.mailboxID == folder)
            #expect(current.mail?.movedAway == false && current.mail?.isRead == false)
            #expect(try await demo.peekBody(of: current.id).text == body.text)
            let local = await demo.localMessages()
            #expect(local.filter { $0.id == original.id } == [current])
            #expect(local.first { $0.id == neighbor.id } == neighbor)
            let matches = try await demo.search(original.title, inFolder: nil, fullText: false)
            #expect(matches.filter { $0.id == original.id } == [current])
            let day = try await demo.messages(from: now.addingTimeInterval(-86_400), to: now)
            #expect(day.first { $0.id == current.id }?.mail?.movedAway == (folder != "INBOX"))
        }
    }

    @Test("Отправленное письмо остаётся доступным в новой папке и возвращается без дублей")
    func sentToProjectsAndBack() async throws {
        let demo = provider()
        let sent = try await demo.messages(inFolder: "Sent", limit: 500)
        let original = try #require(sent.first { $0.id == "mail:demo:sent-20260923-4" })
        let moved = try #require(try await demo.moveMessage(original, to: "Work/Projects"))
        let projects = try await demo.messages(inFolder: "Work/Projects", limit: 500)
        #expect(projects == [moved])
        let after = try await demo.messages(inFolder: "Sent", limit: 500)
        #expect(!after.contains { $0.id == original.id })
        _ = try await demo.moveMessage(moved, to: "Sent")
        let restored = try await demo.messages(inFolder: "Sent", limit: 500)
        #expect(restored.filter { $0.id == original.id } == [original])
    }

    @Test("Архив выбранного исходящего ответа не затрагивает входящие письма")
    func archiveSentReply() async throws {
        let demo = provider()
        let inbox = try await demo.messages(inFolder: "INBOX", limit: 300)
        let sent = try await demo.messages(inFolder: "Sent", limit: 300)
        let threads = ThreadGrouping.folderThreads(matches: inbox, context: [], sent: sent, time: \.time)
        let reply = "mail:demo:sent-20260923-4"
        let chain = try #require(threads.first { $0.items.contains { $0.id == reply } })
        #expect(chain.items.map(\.id) == ["mail:demo:20260923-8", reply, "mail:demo:20260923-4"])
        try await demo.archive(reply)
        let after = try await demo.messages(inFolder: "Sent", limit: 300)
        #expect(!after.contains { $0.id == reply })
        #expect(try await demo.messages(inFolder: "INBOX", limit: 300) == inbox)
        let archive = try await demo.messages(inFolder: "Archive", limit: 300)
        #expect(archive.filter { $0.id == reply }.count == 1)
    }

    @Test("Нельзя перемещать в неизвестную папку или в черновики")
    func invalidFolder() async throws {
        let demo = provider()
        let original = try #require(try await demo.messages(inFolder: "INBOX", limit: 1).first)
        for folder in ["Drafts", "Missing"] {
            await #expect(throws: MoveError.unsupported) {
                try await demo.moveMessage(original, to: folder)
            }
        }
        #expect(try await demo.messages(inFolder: "INBOX", limit: 1).first == original)
    }
}
