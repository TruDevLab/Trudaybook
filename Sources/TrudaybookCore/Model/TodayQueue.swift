import Foundation

/// Очередь действий собирается из фактов, известных приложению. Прочитанность
/// письма и важность, указанная отправителем, сами по себе работу не создают.
public enum TodayQueue {
    public enum Group: Int, CaseIterable, Sendable {
        case now, flexible, scheduled
    }

    public enum Reason: Int, Sendable {
        case imminentMeeting, overdueReminder, scheduledReminder, nextMeeting, allDayReminder
        case returnedMail, invitation, pinnedMail, markedMail, missedCall
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let group: Group
        public let reason: Reason
        public let date: Date
        public let item: TimelineItem?
        public let call: CallRecord?

        public var id: String { item?.id ?? "call:" + (call?.id.uuidString ?? "") }

        init(_ item: TimelineItem, _ reason: Reason, _ group: Group, date: Date? = nil) {
            self.item = item
            self.reason = reason
            self.group = group
            self.date = date ?? item.time
            self.call = nil
        }

        init(call: CallRecord) {
            item = nil
            self.call = call
            reason = .missedCall
            group = .flexible
            date = call.start
        }
    }

    public static func entries(now: Date, calendar: Calendar, calendarItems: [TimelineItem], mail: [TimelineItem],
                               states: [String: LocalState], pinnedMail: Set<String> = [], markedMail: Set<String> = [],
                               invitations: [String: Invitation] = [:], cancellations: [Invitation] = [],
                               ownAddresses: Set<String> = [], calls: [CallRecord] = [], handledCalls: Set<UUID> = []) -> [Entry] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        var seen = Set<String>()
        let agenda = calendarItems.filter { seen.insert($0.id).inserted }
        let meetings = agenda.filter { item in
            guard let event = item.event, !event.isCancelled, event.myResponse != .declined,
                  !StatusRules.status(of: item, local: states[item.id], now: now).isDone else { return false }
            return (item.end ?? item.time) > now
        }
        let nearest = NearestMeeting.pick(meetings.filter { $0.time < tomorrow }, now: now, needsLink: false)
        var result: [Entry] = []
        for item in agenda where item.kind == .reminder {
            guard !StatusRules.status(of: item, local: states[item.id], now: now).isDone, item.time < tomorrow else { continue }
            let withoutTime = item.isAllDay || item.reminder?.hasTime == false
            if item.time < (withoutTime ? today : now) {
                result.append(Entry(item, .overdueReminder, .now))
            } else if withoutTime {
                result.append(Entry(item, .allDayReminder, .flexible))
            } else {
                result.append(Entry(item, .scheduledReminder, item.time <= now.addingTimeInterval(3600) ? .now : .scheduled))
            }
        }
        for meeting in meetings {
            if meeting.id == nearest?.id {
                let imminent = meeting.time <= now.addingTimeInterval(NearestMeeting.lead)
                let reason: Reason = meeting.event?.myResponse == .pending ? .invitation : imminent ? .imminentMeeting : .nextMeeting
                result.append(Entry(meeting, reason, meeting.time <= now.addingTimeInterval(3600) ? .now : .scheduled))
            } else if meeting.event?.myResponse == .pending, meeting.time < tomorrow {
                result.append(Entry(meeting, .invitation, .flexible))
            }
        }
        // Письмо с запросом может дублировать встречу в календаре или новую
        // версию того же приглашения. Учитываем экземпляр серии и номер версии.
        func sameEvent(_ invitation: Invitation, _ item: TimelineItem) -> Bool {
            guard let event = item.event, event.uid == invitation.uid, !invitation.uid.isEmpty else { return false }
            return abs(item.time.timeIntervalSince(invitation.recurrenceID ?? invitation.start)) < 60
        }
        let incoming = mail.filter { item in
            guard invitations[item.id] != nil || states[item.id]?.snoozedUntil != nil ||
                    pinnedMail.contains(item.id) || markedMail.contains(item.id) else { return false }
            guard let info = item.mail, !info.movedAway, item.time <= now,
                  info.from.normalizedAddress.map({ !ownAddresses.contains($0) }) ?? true,
                  StatusRules.status(of: item, local: states[item.id], now: now) == .open else { return false }
            return true
        }
        let requests = incoming.compactMap { item -> (TimelineItem, Invitation)? in
            guard let invitation = invitations[item.id], invitation.method == .request, invitation.end > now,
                  invitation.attendees.contains(where: { $0.normalizedAddress.map(ownAddresses.contains) == true }),
                  !cancellations.contains(where: { cancel in
                      !invitation.uid.isEmpty && cancel.uid == invitation.uid && cancel.sequence >= invitation.sequence &&
                      (cancel.isSeriesCancellation || abs((cancel.recurrenceID ?? cancel.start).timeIntervalSince(invitation.recurrenceID ?? invitation.start)) < 60)
                  }), !agenda.contains(where: { item in
                      sameEvent(invitation, item) && (item.time < tomorrow || item.event?.myResponse != .pending || item.event?.isCancelled == true)
                  }) else { return nil }
            return (item, invitation)
        }.sorted { lhs, rhs in
            lhs.1.sequence != rhs.1.sequence ? lhs.1.sequence > rhs.1.sequence : lhs.0.time > rhs.0.time
        }
        var requestsShown: [Invitation] = []
        for (item, request) in requests {
            guard !requestsShown.contains(where: { !request.uid.isEmpty && $0.uid == request.uid && abs(($0.recurrenceID ?? $0.start).timeIntervalSince(request.recurrenceID ?? request.start)) < 60 }) else { continue }
            requestsShown.append(request)
            result.append(Entry(item, .invitation, .flexible, date: request.start))
        }
        seen = Set(result.map(\.id))
        for item in incoming where seen.insert(item.id).inserted {
            if let date = states[item.id]?.snoozedUntil, date <= now {
                result.append(Entry(item, .returnedMail, .flexible, date: date))
            } else if pinnedMail.contains(item.id) {
                result.append(Entry(item, .pinnedMail, .flexible))
            } else if markedMail.contains(item.id) {
                result.append(Entry(item, .markedMail, .flexible))
            }
        }
        result += missedCalls(calls, handled: handledCalls, now: now, calendar: calendar).map(Entry.init(call:))
        return result.sorted { lhs, rhs in
            if lhs.group != rhs.group { return lhs.group.rawValue < rhs.group.rawValue }
            if lhs.group == .now, (lhs.item?.kind == .event) != (rhs.item?.kind == .event) {
                return lhs.item?.kind == .event
            }
            if lhs.group == .flexible, lhs.reason != rhs.reason { return flexibleRank(lhs.reason) < flexibleRank(rhs.reason) }
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id < rhs.id
        }
    }

    private static func flexibleRank(_ reason: Reason) -> Int {
        switch reason {
        case .returnedMail: 0
        case .invitation: 1
        case .missedCall: 2
        case .pinnedMail: 3
        case .markedMail: 4
        case .allDayReminder: 5
        default: 6 + reason.rawValue
        }
    }

    /// Один неразобранный звонок на номер. Поговорили после пропущенного —
    /// задача закрыта; неудачный исходящий звонок оставляет её в очереди.
    public static func missedCalls(_ calls: [CallRecord], handled: Set<UUID>, now: Date, calendar: Calendar) -> [CallRecord] {
        let from = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        var numbers: [String] = []
        var result: [CallRecord] = []
        for call in calls.filter({ $0.start >= from && $0.start <= now }).sorted(by: { $0.start > $1.start }) {
            guard !PhoneNumber.dialable(call.number).isEmpty,
                  !numbers.contains(where: { PhoneNumber.same($0, call.number) }) else { continue }
            if call.outcome == .answered || call.isMissed {
                numbers.append(call.number)
                if call.isMissed, !handled.contains(call.id) { result.append(call) }
            }
        }
        return result
    }
}
