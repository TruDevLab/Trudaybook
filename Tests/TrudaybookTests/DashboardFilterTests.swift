import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Фильтры дашборда")
struct DashboardFilterTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private let me = Person(name: "Я", address: "me@example.test")
    private let colleague = Person(name: "Коллега", address: "other@example.test")

    private func letter(answered: Bool = false, age: Double = 1, moved: Bool = false,
                        to: [Person]? = nil, cc: [Person] = []) -> TimelineItem {
        TimelineItem(id: "mail:work:1", title: "Договор", time: now.addingTimeInterval(-age * 86_400),
                     detail: .mail(MailInfo(accountID: "work", from: Person(name: "Анна", address: "anna@example.test"),
                                            to: to ?? [me, colleague], cc: cc, isAnsweredOnServer: answered, movedAway: moved)))
    }

    private func matches(_ filter: DashboardFilter, _ item: TimelineItem, read: Bool = false,
                         state: LocalState? = nil, priority: Priority = .none, label: MailLabel? = nil) -> Bool {
        filter.matches(item, now: now, local: state, isRead: read, ownAddresses: ["me@example.test"], label: label, priority: priority)
    }

    @Test func readAndAnswerAreIndependent() {
        let unread = DashboardFilter(name: "", condition: .unread)
        let answer = DashboardFilter(name: "", condition: .answer)
        #expect(matches(unread, letter()))
        #expect(!matches(unread, letter(), read: true))
        #expect(matches(answer, letter(), read: true))
        #expect(!matches(answer, letter(answered: true)))
    }

    @Test func scopeAndPeriod() {
        let filter = DashboardFilter(name: "", condition: .all, accountID: "work", query: "договор", days: 7)
        #expect(matches(filter, letter()))
        #expect(!matches(filter, letter(age: 8)))
        #expect(!matches(filter, letter(moved: true)))
        var other = filter
        other.accountID = "personal"
        #expect(!matches(other, letter()))
    }

    @Test func senderFilterUsesExactAddressesAndAnySelectedSender() throws {
        var filter = DashboardFilter(name: "", condition: .all)
        filter.senders = [colleague, Person(name: "Другое имя", address: "ANNA@example.test")]
        #expect(matches(filter, letter()))
        filter.senders = [Person(name: "Анна", address: "other@example.test")]
        #expect(!matches(filter, letter()))
        let saved = try JSONEncoder().encode(filter)
        #expect(try JSONDecoder().decode(DashboardFilter.self, from: saved) == filter)
        filter.senders = nil
        #expect(matches(filter, letter()))
    }

    @Test func snoozeTransitions() {
        let state = LocalState(snoozedUntil: now.addingTimeInterval(60))
        let snoozed = DashboardFilter(name: "", condition: .snoozed)
        let all = DashboardFilter(name: "", condition: .all)
        #expect(matches(snoozed, letter(age: 14), state: state))
        #expect(!matches(all, letter(), state: state))
        #expect(matches(all, letter(), state: LocalState(snoozedUntil: now)))
    }
    @Test func conditionsCanAllOrAnyMatch() {
        var filter = DashboardFilter(name: "Моя почта", condition: .unread)
        filter.extraConditions = [.important]
        #expect(!matches(filter, letter()))
        filter.matchAny = true
        #expect(matches(filter, letter()))
        #expect(!matches(filter, letter(), read: true))
    }

    @Test func recipientConditionsDoNotDependOnReadState() {
        let direct = DashboardFilter(name: "", condition: .direct)
        let onlyMe = DashboardFilter(name: "", condition: .onlyMe)
        #expect(matches(direct, letter(), read: true))
        #expect(!matches(direct, letter(to: [colleague], cc: [me])))
        #expect(!matches(onlyMe, letter()))
        #expect(matches(onlyMe, letter(to: [me]), read: true))
        #expect(!matches(onlyMe, letter(to: [me], cc: [colleague])))
        #expect(matches(DashboardFilter(name: "", condition: .copy), letter(to: [colleague], cc: [me])))
    }

    @Test func highPriorityDoesNotRequireOrUseAILabel() {
        let high = DashboardFilter(name: "", condition: .important)
        #expect(matches(high, letter(), priority: .high))
        #expect(!matches(high, letter(), label: .important))
    }

    @Test func missedCallsCountUsesJournalAndPeriod() {
        let filter = DashboardFilter(name: "", condition: .missedCalls, days: 1)
        let incoming = CallRecord(number: "205", direction: .incoming, outcome: .missed, start: now.addingTimeInterval(-60))
        let declined = CallRecord(number: "205", direction: .incoming, outcome: .declined, start: now.addingTimeInterval(-60))
        let old = CallRecord(number: "205", direction: .incoming, outcome: .missed, start: now.addingTimeInterval(-90_000))
        #expect(filter.matchesCall(incoming, displayName: "Анна", now: now))
        #expect(!filter.matchesCall(declined, displayName: "Анна", now: now))
        #expect(!filter.matchesCall(old, displayName: "Анна", now: now))
        #expect(!matches(filter, letter()))
    }

}
