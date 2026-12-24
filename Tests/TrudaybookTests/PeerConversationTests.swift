import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Чаты по собеседникам")
struct PeerConversationTests {
    private let me = Person(name: "Я", address: "me@example.test")
    private let anna = Person(name: "Анна", address: "anna@example.test")
    private let ivan = Person(name: "Иван", address: "ivan@example.test")
    private let own: Set<String> = ["me@example.test", "login@example.test"]

    private func letter(_ number: Int, _ title: String, from: Person, to: [Person] = [], cc: [Person] = [],
                        account: String = "work", messageID: String? = nil, references: [String] = []) -> TimelineItem {
        let info = MailInfo(accountID: account, from: from, to: to, cc: cc,
                            messageID: messageID, references: references)
        return TimelineItem(id: String(number), title: title, time: Date(timeIntervalSince1970: Double(number)),
                            detail: .mail(info))
    }

    private func chats(_ matches: [TimelineItem], context: [TimelineItem] = [], byPriority: Bool = false) -> MailConversations {
        MailConversations(matches: matches, context: context, byPriority: byPriority,
                          groupByPerson: true, ownAddresses: own)
    }

    @Test func samePersonAcrossTopicsAndBothDirections() throws {
        let first = letter(1, "Договор", from: anna, to: [me])
        let second = letter(2, "Отгрузка", from: Person(name: "А. Орлова", address: " ANNA@EXAMPLE.TEST "))
        let sent = letter(3, "Бюджет", from: me, to: [anna])
        let result = chats([first, second], context: [sent])
        let thread = try #require(result.threads.first)
        #expect(result.threads.count == 1)
        #expect(thread.items == [sent, second, first])
        #expect(result.target(of: thread) == second)
        #expect(chats([sent]).threads.first?.key == thread.key)
        let usual = MailConversations(matches: [first, second], context: [sent], byPriority: false)
        #expect(usual.threads.count == 2)
    }

    @Test func groupMessagesDoNotBridgePeopleThroughRecipientsOrReferences() throws {
        let incoming = letter(1, "План", from: anna, to: [me, ivan], messageID: "start@x")
        let other = letter(2, "Re: План", from: ivan, to: [me], cc: [anna], references: ["start@x"])
        let alias = Person(name: nil, address: "LOGIN@example.test")
        let sent = letter(3, "Итоги", from: alias, to: [me, anna, ivan], cc: [ivan])
        let copy = letter(4, "Проект", from: me, to: [alias], cc: [ivan, anna])
        let result = chats([incoming, other, sent, copy])
        #expect(result.threads.map(\.items) == [[copy, other], [sent, incoming]])
        let info = try #require(sent.mail)
        #expect(MailConversations.correspondent(of: info, ownAddresses: own) == anna)
    }

    @Test func searchAndAccountBoundariesSurviveDuplicateCopies() {
        let hit = letter(1, "Проект", from: anna, messageID: "a@x")
        let copy = letter(2, "Проект", from: anna, messageID: "<A@X>")
        let elsewhere = letter(3, "Проект", from: anna, account: "home", messageID: "a@x")
        let context = letter(4, "Сроки", from: me, to: [anna])
        let unrelated = letter(5, "Материалы", from: ivan)
        let result = chats([hit, elsewhere], context: [copy, hit, unrelated, context])
        #expect(result.threads.map(\.items) == [[context, hit], [elsewhere]])
        #expect(result.threads.compactMap { result.target(of: $0) } == [hit, elsewhere])
    }

    @Test func dateOrPriorityOrdersChatsWithoutReorderingLetters() {
        let urgent = letter(1, "Срочно", from: ivan)
        let newer = letter(2, "Договор", from: anna)
        let sent = letter(3, "План", from: me, to: [anna])
        let recent = chats([urgent, newer], context: [sent])
        let priority = chats([urgent, newer], context: [sent], byPriority: true)
        #expect(recent.threads.map(\.items) == [[sent, newer], [urgent]])
        #expect(priority.threads.map(\.items) == [[urgent], [sent, newer]])
    }

    @Test func missingOrInvalidAddressesNeverMergeByNameOrWithSelf() {
        let unknown = Person(name: "Анна", address: nil)
        let invalid = Person(name: "Анна", address: "нет адреса")
        let letters = [
            letter(1, "Один", from: anna),
            letter(2, "Два", from: unknown),
            letter(3, "Три", from: me, to: [unknown]),
            letter(4, "Четыре", from: invalid),
            letter(5, "Пять", from: invalid),
            letter(6, "Шесть", from: me),
            letter(7, "Семь", from: me, to: [me]),
            letter(8, "Восемь", from: me, to: [me])
        ]
        let result = chats(letters)
        #expect(result.threads.map { $0.items.map(\.id) } == [["8", "7"], ["6"], ["5"], ["4"], ["3"], ["2"], ["1"]])
    }

    @Test func sentOnlyToCopyContinuesWithTheSamePerson() throws {
        let sent = letter(1, "Отчёт", from: me, to: [me], cc: [anna, ivan])
        let reply = try #require(ReplyBuilder.reply(to: sent, body: nil, all: true, ownAddresses: own, continuingSent: true))
        #expect(reply.to == [anna])
        #expect(reply.cc == [ivan])
    }

    @Test func localHistoryAddsOtherSubjectsButNeverDuplicatesOrCrossesAccounts() throws {
        let hit = letter(4, "План", from: anna, messageID: "plan@x")
        let thread = try #require(chats([hit]).threads.first)
        let old = letter(1, "Протокол", from: anna)
        let sent = letter(2, "Проект", from: me, to: [anna])
        let other = letter(3, "Договор", from: anna, account: "home")
        let duplicate = letter(5, "План", from: anna, messageID: "<PLAN@x>")
        let excluded = letter(6, "Смета", from: anna)
        var history = MailConversations.History([old, sent, other, duplicate, excluded], ownAddresses: own)
        #expect(history.letters(in: thread, excluding: [excluded.id]) == [hit, sent, old])
        history.setRead(true, id: old.id)
        #expect(history.letters(in: thread, excluding: []).last?.mail?.isRead == true)
    }

    @Test func groupReplyAppearsForEachDirectRecipientWithoutJoiningTheirOtherMail() throws {
        let incoming = letter(1, "Договор", from: anna, to: [me, ivan])
        let question = letter(2, "Отгрузка", from: ivan, to: [me])
        let sent = letter(3, "План", from: me, to: [anna, ivan])
        let fresh = letter(4, "График", from: me, to: [anna, ivan])
        let index = chats([incoming, question], context: [sent, fresh])
        let history = MailConversations.History([incoming, question, sent], ownAddresses: own)
        #expect(index.threads.count == 2)
        let ivanChat = try #require(index.threads.first { index.target(of: $0) == question })
        #expect(history.letters(in: ivanChat, excluding: [], recentSent: [fresh, sent]) == [fresh, sent, question])
    }
}
