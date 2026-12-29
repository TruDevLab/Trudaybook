import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Одна цепочка внутри переписки с человеком")
struct ConversationChainTests {
    private func mail(_ n: Int, _ title: String, from: String = "alex", account: String = "work",
                      mid: String? = nil, parent: String? = nil, refs: [String] = [], moved: Bool = false) -> TimelineItem {
        let info = MailInfo(accountID: account, from: Person(name: nil, address: from + "@example.test"),
                            to: [Person(name: nil, address: "me@example.test")],
                            messageID: mid ?? "\(n)@x", references: refs, inReplyTo: parent, movedAway: moved)
        return TimelineItem(id: "\(n)", title: title, time: Date(timeIntervalSince1970: Double(n)), detail: .mail(info))
    }

    @Test("Подсказка учитывает только предыдущие реплики нужного ящика и убирает повторы цитат")
    func typingContext() async {
        func letter(_ n: Int, _ title: String, _ text: String, account: String = "work", parent: String? = nil) -> TimelineItem {
            var item = mail(n, title, account: account, parent: parent)
            if case .mail(var info) = item.detail { info.snippet = text; item.detail = .mail(info) }
            return item
        }
        let anchor = letter(7, "Re: Смета", "Устаревший фрагмент", parent: "3@x")
        let history = [
            letter(1, "Смета", "Нужны цены."),
            letter(2, "Отпуск", "Другая тема."),
            letter(3, "Re: Смета", "До пятницы.\n> Нужны цены.", parent: "1@x"),
            letter(4, "Re: Смета", "Другой ящик.", account: "home", parent: "3@x"),
            letter(5, "Re: Смета", "Удалено.", parent: "3@x"),
            letter(6, "Re: Смета", "Соседняя переписка без ссылок."),
            letter(8, "Re: Смета", "Более поздний ответ.", parent: "7@x")
        ]
        let provider = DemoMailProvider(clock: { Date(timeIntervalSince1970: 1_790_182_800) })
        let result = await MailCompletionHistory.texts(for: anchor, original: "Какая сумма?", among: history,
                                                       provider: provider) { $0.id != "5" }
        #expect(result == ["Какая сумма?", "До пятницы.", "Нужны цены."])
    }

    @Test("При отсутствии прямого родителя используем References без соседней ветки и без повторов")
    func typingReferences() async {
        var root = mail(1, "Договор", parent: "1@x")
        var sibling = mail(2, "Re: Договор", parent: "1@x")
        let reply = mail(4, "Re: Договор", parent: "missing", refs: ["<1@X>", "missing"])
        if case .mail(var info) = root.detail { info.snippet = "Договор приложен."; root.detail = .mail(info) }
        if case .mail(var info) = sibling.detail { info.snippet = "Другой вопрос."; sibling.detail = .mail(info) }
        let provider = DemoMailProvider(clock: { Date(timeIntervalSince1970: 1_790_182_800) })
        let result = await MailCompletionHistory.texts(for: reply, original: "Подпишем?", among: [root, sibling],
                                                       provider: provider) { _ in true }
        #expect(result == ["Подпишем?", "Договор приложен."])
        let orphan = mail(5, "Re: Договор")
        let isolated = await MailCompletionHistory.texts(for: orphan, original: "Привет!", among: [root, sibling],
                                                         provider: provider) { _ in true }
        #expect(isolated == ["Привет!"])
    }

    @Test func includeThirdPartyButNotPersonsOtherTopicsOrMailbox() {
        let first = mail(1, "Старт")
        let samePeer = mail(2, "Цена")
        let other = mail(3, "Смена темы", from: "ivan", parent: "1@x")
        let reply = mail(4, "Re: Смена темы", parent: "<3@X>", refs: ["1@x"])
        let copy = mail(5, reply.title, mid: "<4@X>")
        let foreign = mail(6, first.title, account: "home", parent: "1@x")
        let old = mail(7, first.title, parent: "1@x", moved: true)
        let chain = ConversationChain.letters(around: reply, among: [copy, first, samePeer, other, reply, foreign, old])
        #expect(chain == [reply, other, first])
        let parents = ConversationChain.parents(in: chain)
        #expect(parents[reply.id] == other)
        #expect(parents[other.id] == first)
        #expect(parents[first.id] == nil)
    }

    @Test func ambiguousTopicsStaySeparate() {
        let first = mail(1, "Договор")
        let unrelated = mail(2, first.title)
        let reply = mail(3, "Re: Договор", parent: "1@x")
        let orphan = mail(4, reply.title)
        #expect(ConversationChain.letters(around: first, among: [reply, unrelated, orphan]) == [reply, first])
        #expect(ConversationChain.letters(around: orphan, among: [first, unrelated, reply]) == [orphan])
    }

    @Test func noGuessedQuotesAcrossAccountsOrMissingParents() {
        let first = mail(1, "План")
        let sent = mail(2, "Re: План", refs: ["1@x"])
        let other = mail(3, "План", account: "home", parent: "1@x")
        let broken = mail(4, "План", parent: "4@x")
        #expect(ConversationChain.parents(in: [first, sent, other, broken]).isEmpty)
    }

    @Test func replyUsesChosenMessageAndItsRecipients() throws {
        let original = mail(1, "Бюджет", from: "vera", refs: ["prior@x"])
        let other = mail(2, "Встреча", from: "sasha")
        let target = try #require(ConversationChain.letters(around: original, among: [other]).first)
        let draft = try #require(ReplyBuilder.reply(to: target, body: nil, all: true,
                                                     ownAddresses: ["me@example.test"]))
        #expect(draft.to.first?.address == "vera@example.test")
        #expect(draft.cc.isEmpty)
        #expect(draft.inReplyTo == "1@x")
        #expect(draft.references == ["prior@x", "1@x"])
        #expect(draft.subject == "Re: Бюджет")
    }
}
