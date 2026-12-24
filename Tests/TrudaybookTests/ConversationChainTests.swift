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
