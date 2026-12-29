import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Сегодня: подключение и советы")
struct TodayGuideTests {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 3 * 3600)!
        return result
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 23, minute: 59))!
    }

    private func restored(_ guide: TodayGuide) throws -> TodayGuide {
        try JSONDecoder().decode(TodayGuide.self, from: JSONEncoder().encode(guide))
    }

    @Test func firstDayOffersOnlyMissingConnections() {
        var guide = TodayGuide(newUser: true)
        #expect(guide.visit(now: now, calendar: calendar) == nil)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: false, hasPhone: false) == .both)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: true, hasPhone: false) == .phone)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: false, hasPhone: true) == .mail)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: true, hasPhone: true) == nil)
        #expect(guide.visit(now: now, calendar: calendar) == nil)

        let midnight = now.addingTimeInterval(60)
        #expect(guide.setup(now: midnight, calendar: calendar, hasMail: false, hasPhone: false) == nil)
        #expect(guide.visit(now: midnight, calendar: calendar) == .search)
    }

    @Test func backgroundLaunchDoesNotStartSetupDay() throws {
        var guide = TodayGuide(newUser: true)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: false, hasPhone: false) == nil)
        guide = try restored(guide)
        let firstVisit = now.addingTimeInterval(60)
        #expect(guide.visit(now: firstVisit, calendar: calendar) == nil)
        #expect(guide.setup(now: firstVisit, calendar: calendar, hasMail: false, hasPhone: false) == .both)
    }

    @Test func dismissedSetupStaysHiddenAfterRestart() throws {
        var guide = TodayGuide(newUser: true)
        #expect(guide.visit(now: now, calendar: calendar) == nil)
        guide.dismissSetup()
        guide = try restored(guide)
        #expect(guide.setup(now: now, calendar: calendar, hasMail: false, hasPhone: false) == nil)
        #expect(guide.visit(now: now, calendar: calendar) == nil)
        #expect(guide.visit(now: now.addingTimeInterval(60), calendar: calendar) == .search)
    }

    @Test func existingProfileGetsOneVisibleTipPerLocalDay() throws {
        var guide = TodayGuide()
        #expect(guide.setup(now: now, calendar: calendar, hasMail: false, hasPhone: false) == nil)
        #expect(guide.visit(now: now, calendar: calendar) == .search)
        #expect(guide.visit(now: now.addingTimeInterval(10), calendar: calendar) == nil)
        guide = try restored(guide)
        #expect(guide.visit(now: now.addingTimeInterval(59), calendar: calendar) == nil)
        #expect(guide.visit(now: now.addingTimeInterval(-86_400), calendar: calendar) == nil)
        #expect(guide.visit(now: now.addingTimeInterval(60), calendar: calendar) == .ai)
    }

    @Test func disablingTipsPreservesPosition() throws {
        var guide = TodayGuide()
        #expect(guide.visit(now: now, calendar: calendar) == .search)
        guide.tipsEnabled = false
        guide = try restored(guide)
        let later = calendar.date(byAdding: .day, value: 5, to: now)!
        #expect(guide.visit(now: later, calendar: calendar) == nil)
        guide.tipsEnabled = true
        #expect(guide.visit(now: later, calendar: calendar) == .ai)
    }

    @Test func skippedDaysDoNotSkipTipsAndSequenceRepeats() {
        var guide = TodayGuide()
        var day = now
        for tip in TodayGuide.Tip.allCases {
            #expect(guide.visit(now: day, calendar: calendar) == tip)
            day = calendar.date(byAdding: .day, value: 3, to: day)!
        }
        #expect(guide.visit(now: day, calendar: calendar) == .search)
    }
}
