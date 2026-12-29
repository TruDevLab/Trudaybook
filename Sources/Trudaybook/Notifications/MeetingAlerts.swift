import AppKit
import SwiftUI
import TrudaybookCore

struct MeetingAlertSettings: Codable, Equatable {
    private static let key = "meetingAlertSettings"

    var enabled = true
    var lead = MeetingAlertSchedule.Lead.ten
    var atStart = true
    var sound = true
    var fullScreen = false

    var active: Bool { enabled && (atStart || lead != .none) }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

@MainActor
final class MeetingAlerts {
    private static let historyKey = "meetingAlertHistory"
    private typealias Notice = MeetingAlertSchedule.Notice

    private weak var model: AppModel?
    private var schedule = MeetingAlertSchedule()
    private var meetings: [TimelineItem] = []
    private var load: Task<Void, Never>?
    private var refreshAgain = false
    private var lastRead: Date?
    private var wakeObserver: NSObjectProtocol?
    private var timer: Timer?
    private var panel: NSPanel?
    private var visible: (notice: Notice, until: Date)?

    var window: NSWindow? { panel }

    func start(model: AppModel) {
        guard !model.options.demo, self.model == nil else { return }
        self.model = model
        schedule = MeetingAlertSchedule(saved: UserDefaults.standard.data(forKey: Self.historyKey))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                                        object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: true) }
        }
        refresh(force: true)
    }

    func stop() {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        model = nil
        resetCalendar()
    }

    func settingsChanged() {
        guard model?.meetingAlertSettings.active == true else { resetCalendar(); return }
        update()
        refresh()
    }

    func refresh(force: Bool = false) {
        guard let model, !model.options.demo else { return }
        guard model.meetingAlertSettings.active else { resetCalendar(); return }
        if load != nil {
            refreshAgain = refreshAgain || force
            return
        }
        let now = model.currentTime
        guard force || lastRead.map({ now.timeIntervalSince($0) >= 55 || now < $0 }) != false else { return }
        lastRead = now
        load = Task { [weak self, weak model] in
            guard let self, let model else { return }
            let fresh = await model.meetingAlertCandidates(now: now)
            guard !Task.isCancelled else { return }
            self.load = nil
            if self.refreshAgain {
                self.refreshAgain = false
                self.refresh(force: true)
                return
            }
            self.meetings = fresh
            self.update()
        }
    }

    private func resetCalendar() {
        load?.cancel()
        load = nil
        refreshAgain = false
        lastRead = nil
        meetings = []
        timer?.invalidate()
        timer = nil
        close()
    }

    private func update() {
        timer?.invalidate()
        timer = nil
        guard let model, model.meetingAlertSettings.active else { close(); return }
        let settings = model.meetingAlertSettings
        let now = model.currentTime
        schedule.prune(now: now)
        let notices = meetings.compactMap { schedule.next(for: $0, now: now, lead: settings.lead, atStart: settings.atStart) }
        let due = notices.filter { $0.due <= now }.min {
            ($0.phase == .start ? 0 : 1, $0.due, $0.meeting.id) < ($1.phase == .start ? 0 : 1, $1.due, $1.meeting.id)
        }
        if let visible {
            let notice = visible.notice
            let key = MeetingAlertSchedule.Occurrence(notice.meeting)
            let stillScheduled = meetings.contains { MeetingAlertSchedule.Occurrence($0) == key }
            let phaseEnabled = notice.phase == .start ? settings.atStart : settings.lead != .none
            let startingNow = due.map { $0.phase == .start && !$0.isSnoozed } ?? false
            if now >= visible.until || !stillScheduled || !phaseEnabled || (startingNow && notice.phase == .advance) {
                close()
            }
        }
        if visible == nil, let due,
           show(due, fullScreen: settings.fullScreen && due.phase == .start && !due.isSnoozed, now: now) {
            schedule.delivered(due, now: now)
            saveHistory()
            if settings.sound, !model.options.demo { AlertSound.meeting.play() }
        }
        let next = notices.lazy.map(\.due).filter { $0 > now }.min()
        let followUp = visible.flatMap { schedule.next(for: $0.notice.meeting, now: now, lead: settings.lead, atStart: settings.atStart) }
        let wake = [next, followUp?.due, visible?.until].compactMap { $0 }.filter { $0 > now }.min()
        if let wake {
            let timer = Timer(timeInterval: max(wake.timeIntervalSince(model.currentTime), 0.05), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func saveHistory() {
        if model?.options.demo == false, let data = schedule.saved() {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    private func dismiss() {
        close()
        update()
    }

    private func snooze(_ notice: Notice, minutes: Int) {
        guard let now = model?.currentTime else { return }
        let until = now.addingTimeInterval(TimeInterval(minutes * 60))
        guard notice.canSnooze(until: until) else { return }
        schedule.snooze(notice, until: until)
        saveHistory()
        if model?.options.demo == true { DebugLog.write("уведомление о встрече (демо): отложено на \(minutes) мин") }
        dismiss()
    }

    private func open(_ notice: Notice) {
        guard let model, !model.options.demo else { dismiss(); return }
        dismiss()
        LetterWindow.showMainWindow()
        model.show(.calendar, restore: false)
        model.show(day: notice.meeting.time)
        model.selectTimelineItem(notice.meeting)
    }

    private func close() {
        panel?.close()
        panel = nil
        visible = nil
    }

    private func show(_ notice: Notice, fullScreen: Bool, now: Date) -> Bool {
        guard let screen = NotificationPanel.pointerScreen else { return false }
        let snoozes = MeetingAlertSchedule.snoozeMinutes.filter {
            notice.canSnooze(until: now.addingTimeInterval(TimeInterval($0 * 60)))
        }
        let view = MeetingAlertView(notice: notice, fullScreen: fullScreen, snoozes: snoozes,
                                    close: { [weak self] in self?.dismiss() },
                                    snooze: { [weak self] in self?.snooze(notice, minutes: $0) },
                                    open: { [weak self] in self?.open(notice) })
        let panel = NotificationPanel(title: String(localized: "Уведомления о встречах"), level: .statusBar,
                                      screen: screen, placement: fullScreen ? .fullScreen : .above,
                                      width: MeetingAlertView.popupWidth, view: view)
        self.panel = panel
        visible = (notice, min(notice.expires, now.addingTimeInterval(30)))
        if fullScreen { panel.makeKeyAndOrderFront(nil) }
        panel.orderFrontRegardless()
        return true
    }

    func preview(_ mode: String, model: AppModel) {
        guard model.options.demo else { return }
        self.model = model
        model.meetingAlertSettings.enabled = true
        model.meetingAlertSettings.fullScreen = mode == "fullscreen"
        let now = model.currentTime
        let start = mode == "advance" ? now.addingTimeInterval(600) : now
        meetings = [TimelineItem(id: "event:meeting-alert-preview", title: String(localized: "Планёрка команды"),
                                 time: start, end: start.addingTimeInterval(1800),
                                 detail: .event(EventInfo(calendarTitle: "")))]
        update()
    }
}

private struct MeetingAlertView: View {
    static let popupWidth: CGFloat = 410
    let notice: MeetingAlertSchedule.Notice
    let fullScreen: Bool
    let snoozes: [Int]
    let close: () -> Void
    let snooze: (Int) -> Void
    let open: () -> Void

    private var heading: String {
        if notice.isSnoozed { return String(localized: "Повторное напоминание о встрече") }
        return notice.phase == .start ? String(localized: "Встреча начинается") : String(localized: "Скоро встреча")
    }

    var body: some View {
        VStack(alignment: fullScreen ? .center : .leading, spacing: fullScreen ? Space.section : Space.lg) {
            Label(heading, systemImage: "calendar.badge.clock")
                .font(.app(fullScreen ? .title : .label, weight: .semibold))
                .foregroundStyle(Palette.secondaryText)
            Text(notice.meeting.title)
                .font(.app(fullScreen ? .hero : .heading, weight: .semibold))
                .multilineTextAlignment(fullScreen ? .center : .leading)
                .lineLimit(fullScreen ? 5 : 3)
            Text(Format.time(notice.meeting.time))
                .font(.app(fullScreen ? .title : .body))
                .foregroundStyle(Palette.secondaryText)
                .monospacedDigit()
            HStack(spacing: Space.md) {
                Button("Открыть встречу", action: open)
                if !snoozes.isEmpty {
                    Menu("Отложить") {
                        ForEach(snoozes, id: \.self) { minutes in
                            Button("На \(minutes) мин") { snooze(minutes) }
                        }
                    }
                }
                Button("Закрыть", action: close).keyboardShortcut(.cancelAction)
            }
            .controlSize(fullScreen ? .large : .regular)
            .controlGlassGroup()
        }
        .padding(Space.page)
        .frame(width: fullScreen ? 680 : Self.popupWidth, alignment: fullScreen ? .center : .leading)
        .controlGlass(in: RoundedRectangle(cornerRadius: Radius.xl))
        .background {
            if !fullScreen { GlassPanelBackground(cornerRadius: Radius.xl) }
        }
        .frame(maxWidth: fullScreen ? .infinity : nil, maxHeight: fullScreen ? .infinity : nil)
        .ignoresSafeArea()
    }
}
