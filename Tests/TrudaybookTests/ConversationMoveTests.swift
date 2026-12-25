import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Папки отдельных сообщений в чате")
struct ConversationMoveTests {
    private let archive = MailFolder(id: "work:Archive", name: "Архив", role: .archive)
    private let author = Person(name: "Анна", address: "anna@example.test")

    private func letter(_ id: String, _ messageID: String, account: String = "work",
                        reply: String? = nil, movedAway: Bool = false) -> TimelineItem {
        let info = MailInfo(accountID: account, from: author, messageID: messageID, inReplyTo: reply, movedAway: movedAway)
        return TimelineItem(id: "mail:\(account):\(id)", title: "Тема", time: Date(timeIntervalSince1970: reply == nil ? 1 : 2),
                            detail: .mail(info))
    }

    @Test("При смене номера сохраняется реплика, при отмене восстанавливается её папка")
    func stableIdentity() {
        let before = letter("1:INBOX", "a")
        let archived = letter("4:Archive", "a")
        let filed = letter("15:Work", "a")
        var moves = ConversationMoves()
        moves.begin(before, to: archive)
        #expect(moves.destination(before.id) == archive)
        moves.cancel(before.id)
        #expect(moves.context.isEmpty)
        moves.begin(before, to: archive)
        moves.finish(before.id, moved: archived)
        #expect(moves.identity(archived.id) == before.id)
        let work = MailFolder(id: "work:Work", name: "Работа", role: .other)
        moves.begin(archived, to: work)
        moves.cancel(archived.id)
        #expect(moves.context == [archived])
        #expect(moves.destination(archived.id) == nil)
        moves.begin(archived, to: work)
        moves.finish(archived.id, moved: filed)
        #expect(moves.identity(filed.id) == before.id)
        #expect(moves.context == [filed])
    }

    @Test("Без нового UID показываем папку и сохраняем кэш, старый номер заблокирован")
    func missingUID() {
        let item = letter("1:INBOX", "a")
        var moves = ConversationMoves()
        moves.begin(item, to: archive)
        moves.finish(item.id, moved: nil)
        #expect(moves.context == [item])
        #expect(moves.destination(item.id) == archive)
        #expect(moves.needsSync(item.id))
        #expect(!moves.isPending(item.id))
    }

    @Test("В архив предлагают одну цепочку из доступных папок без дублей и других ящиков")
    func archiveCandidates() {
        let moves = ConversationMoves()
        var chain: [TimelineItem] = []
        var origins: [String: MailFolder] = [:]
        for role in MailFolder.Role.allCases {
            let item = letter("1:\(role.rawValue)", role.rawValue)
            chain.append(item)
            origins[item.id] = MailFolder(id: role.rawValue, name: role.rawValue, role: role)
        }
        chain += [chain[0], letter("2:unknown", "unknown")]
        let candidates = moves.archiveCandidates(chain) { origins[$0.id] }
        #expect(candidates.compactMap { origins[$0.id]?.role } == [.inbox, .sent, .other])
        chain.append(letter("1:inbox", "inbox", account: "personal"))
        #expect(moves.archiveCandidates(chain) { origins[$0.id] }.isEmpty)
    }

    @Test("Отмена всей цепочки возвращает все её сообщения, отдельный перенос остаётся")
    func undoChain() {
        let inbox = MailFolder(id: "work:INBOX", name: "Входящие", role: .inbox)
        let chain = [letter("1:INBOX", "a"), letter("2:INBOX", "b", reply: "a")]
        let other = letter("3:INBOX", "c")
        var moves = ConversationMoves()
        moves.begin(other, to: archive)
        moves.begin(chain, to: archive)
        #expect(chain.allSatisfy { moves.destination($0.id) == archive })
        #expect(moves.archiveCandidates(chain) { _ in inbox }.isEmpty)
        moves.cancel(chain.map(\.id))
        #expect(moves.context == [other])
        #expect(moves.isPending(other.id))
        #expect(moves.archiveCandidates(chain + [other]) { _ in inbox } == chain)
    }

    @Test("При сбое посередине цепочки подтверждённые переносы сохраняются")
    func partialChain() {
        let inbox = MailFolder(id: "work:INBOX", name: "Входящие", role: .inbox)
        let first = letter("1:INBOX", "a")
        let second = letter("2:INBOX", "b")
        let rest = letter("3:INBOX", "c")
        let archived = letter("5:Archive", "a")
        let chain = [first, second, rest]
        var moves = ConversationMoves()
        moves.begin(chain, to: archive)
        moves.finish(first.id, moved: archived)
        moves.finish(second.id, moved: nil)
        moves.cancel([rest.id])
        #expect(moves.identity(archived.id) == first.id)
        #expect(moves.needsSync(second.id))
        #expect(moves.archiveCandidates(chain) { _ in inbox } == [rest])
        #expect(!moves.canMove(first))
        #expect(moves.canMove(archived))
    }

    @Test("Старое подтверждение нельзя применить после смены папки с прежним номером")
    func stableIDChangedFolder() {
        let first = letter("1", "a")
        var moved = first
        guard case .mail(var info) = moved.detail else { return }
        info.mailboxID = "Archive"
        moved.detail = .mail(info)
        var moves = ConversationMoves()
        moves.begin(first, to: archive)
        moves.finish(first.id, moved: moved)
        #expect(!moves.canMove(first))
        #expect(moves.canMove(moved))
    }

    @Test("Последняя реплика остаётся в чате, исходная папка опустела", arguments: [false, true])
    func detached(byPerson: Bool) {
        let first = letter("4:Archive", "a")
        let other = letter("2:Work", "b", reply: "a")
        let combined = MailConversations(matches: [], context: [first, other], byPriority: false,
                                         groupByPerson: byPerson, retaining: other.id)
        #expect(combined.threads.isEmpty)
        #expect(combined.detached?.items == [other, first])
        #expect(combined.thread(containing: first.id) == combined.detached)
        #expect(combined.thread(containing: "unknown") == nil)
        let matched = MailConversations(matches: [first], context: [first, other], byPriority: false,
                                        groupByPerson: byPerson, retaining: other.id)
        #expect(matched.detached == nil)
        #expect(matched.threads.first?.items == [other, first])
        #expect(matched.threads.first.flatMap { matched.target(of: $0) } == first)
    }

    @Test("После повторного открытия цепочка пополняется из локальных папок своего ящика")
    func restoredTopic() {
        let first = letter("4:Archive", "a")
        let old = letter("1:INBOX", "a", movedAway: true)
        let reply = letter("2:INBOX", "b", reply: "a")
        let thread = MailThread(key: "topic", items: [reply])
        let history = MailConversations.History([first, old, reply, letter("1:Sent", "x", account: "other", reply: "a"),
                                                 letter("4:INBOX", "c")], ownAddresses: [], groupByPerson: false)
        #expect(history.letters(in: thread, excluding: []) == [reply, first])
        #expect(history.letters(in: thread, excluding: [first.id]) == [reply])
    }

    @Test("Нельзя переместить в общую папку или в другой ящик")
    func boundaries() async throws {
        let demo = DemoMailProvider(clock: { Date() }, accountID: "work")
        let combined = CombinedMailProvider([.init(accountID: "work", name: "Work", provider: demo)])
        let item = letter("1", "a")
        for destination in ["other:Archive", "all:archive", "Archive", "work:"] {
            await #expect(throws: CombinedMailProvider.Failure.unknownAccount) {
                try await combined.moveMessage(item, to: destination)
            }
        }
        let moved = try await combined.moveMessage(item, to: archive.id)
        #expect(moved?.mail?.mailboxID == "Archive")
    }
}
