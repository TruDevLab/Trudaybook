import AppKit
import Combine
import TrudaybookCore

/// Идентификатор записи устойчив при появлении результатов из другого источника.
/// Ключ заметки при этом не может совпасть с идентификатором письма.
enum QuickTarget: Hashable {
    case section(AppSection)
    case day(Date)
    case item(QuickDocument.Kind, String)
    case create(QuickDocument.Kind)
}

extension QuickDocument {
    var target: QuickTarget { .item(kind, id) }

    init(calendarItem item: TimelineItem) {
        if let event = item.event {
            let people = event.attendees.map(\.person) + [event.organizer].compactMap { $0 }
            let details = [event.calendarTitle, event.location].compactMap { $0 }.joined(separator: " · ")
            self.init(kind: .event, id: item.id, title: item.title, subtitle: details,
                      text: [Person.formatList(people), event.notes ?? ""].joined(separator: "\n"),
                      date: item.time, end: item.end)
        } else {
            self.init(kind: .reminder, id: item.id, title: item.title, subtitle: item.reminder?.listTitle ?? "",
                      text: item.reminder?.notes ?? "", date: item.time)
        }
    }
}

@MainActor
final class QuickSearch: ObservableObject {
    static let kinds: [QuickDocument.Kind] = [.reminder, .event, .mail, .note]
    let model: AppModel
    let now: Date
    private let span: Range<Date>
    @Published var text = "" { didSet { if text != oldValue { changed() } } }
    @Published private(set) var query: QuickQuery?
    @Published private(set) var results: [QuickDocument] = []
    @Published private(set) var selected: QuickTarget?
    @Published private(set) var busy = false
    @Published private(set) var parsingInput = false
    @Published var error: String?
    @Published var scope: QuickDocument.Kind? { didSet { if oldValue != scope { changed() } } }

    private var mail = QuickMailIndex()
    private var notes: [QuickDocument] = []
    private var dates: [QuickDocument] = []
    private var calendarItems: [String: TimelineItem] = [:]
    private var loadedDays: Set<Date> = []
    private var loads: [Task<Void, Never>] = []
    private var outstanding = 0
    private var parsing: Task<Void, Never>?
    private var matching: Task<Void, Never>?
    private var moved = false
    private var waitingForMatches = false
    private var pendingReturn = false
    private var pendingCreation: QuickDocument.Kind?
    private var active = true

    init(model: AppModel) {
        self.model = model
        now = model.currentTime
        let date = model.calendar.startOfDay(for: now)
        let days = model.options.demo ? 60 : 365
        let start = model.calendar.date(byAdding: .day, value: -days, to: date) ?? date
        let end = model.calendar.date(byAdding: .day, value: days + 1, to: date) ?? date
        span = start..<end
        selected = .section(.home)
    }

    var source: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var empty: Bool { source.isEmpty }
    func hasTime(_ document: QuickDocument) -> Bool {
        guard document.kind == .event || document.kind == .reminder else { return false }
        return calendarItems[document.id]?.isAllDay == false
    }
    var sections: [AppSection] {
        if empty { return AppSection.byKey }
        guard scope == nil, let query, !query.terms.isEmpty, query.days.isEmpty else { return [] }
        return AppSection.byKey.filter { $0.title.localizedCaseInsensitiveContains(source) }
    }
    var day: Date? {
        guard scope == nil, let query, query.terms.isEmpty, query.days.count == 1 else { return nil }
        return query.days.first?.lowerBound
    }
    var destinations: [QuickTarget] {
        sections.map(QuickTarget.section) + [day.map(QuickTarget.day)].compactMap { $0 } + results.map(\.target)
    }
    var creations: [QuickTarget] {
        query?.suggestion == nil ? [] : Self.kinds.map(QuickTarget.create)
    }
    private var suggested: QuickTarget? {
        guard let suggestion = query?.suggestion else { return nil }
        if let scope { return .create(scope) }
        switch suggestion.kind {
        case .reminder: return .create(.reminder)
        case .event: return .create(.event)
        case .mail: return .create(.mail)
        case .note: return .create(.note)
        }
    }

    func stop() {
        active = false
        parsing?.cancel()
        matching?.cancel()
        for load in loads { load.cancel() }
        loads.removeAll()
    }

    private func changed() {
        parsing?.cancel()
        matching?.cancel()
        moved = false
        pendingReturn = false
        pendingCreation = nil
        error = nil
        selected = nil
        waitingForMatches = true
        guard active else { return }
        let input = source, calendar = model.calendar, now = now
        guard !input.isEmpty, input.utf8.count <= 64 * 1024 else {
            query = nil
            results = []
            busy = false
            parsingInput = false
            waitingForMatches = false
            if input.isEmpty {
                selected = .section(.home)
                if scope != nil { scope = nil }
            } else {
                error = String(localized: "Выберите фрагмент поменьше (до 64 КБ).")
            }
            return
        }
        // Пока человек печатает, прежние строки сохраняют высоту окна.
        // Выбрать их нельзя, даже если Return нажат до завершения разбора.
        parsingInput = true
        busy = true
        if loads.isEmpty { loadSources() }
        parsing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(65))
            guard !Task.isCancelled else { return }
            let query = await Self.parse(input, now: now, calendar: calendar)
            guard !Task.isCancelled, let self, self.active else { return }
            self.query = query
            self.parsingInput = false
            if let kind = self.pendingCreation {
                self.pendingCreation = nil
                self.perform(.create(kind))
                if !self.active { return }
            }
            // Явная дата вне обычного диапазона, например через два года.
            for day in query.days.prefix(3) where !self.span.contains(day.lowerBound) {
                if self.loadedDays.insert(day.lowerBound).inserted { self.loadCalendar(day, extraDay: true) }
            }
            self.rank()
        }
    }

    private nonisolated static func parse(_ text: String, now: Date, calendar: Calendar) async -> QuickQuery {
        QuickQuery(text, now: now, calendar: calendar)
    }

    private func loadSources() {
        // Медленное чтение папки заметок не задерживает показ встречи или письма.
        outstanding += 2
        loads.append(Task { [weak self, model] in
            let index = await model.quickMailIndex()
            guard let self, !Task.isCancelled else { return }
            self.mail = index
            self.loaded()
        })
        loads.append(Task { [weak self, model] in
            let documents = await model.quickNoteDocuments()
            guard let self, !Task.isCancelled else { return }
            self.notes = documents
            self.loaded()
        })
        loadCalendar(span, extraDay: false)
    }

    private func loadCalendar(_ range: Range<Date>, extraDay: Bool) {
        outstanding += 1
        loads.append(Task { [weak self, model] in
            let items = await model.quickCalendarItems(in: range, extraDay: extraDay)
            guard !Task.isCancelled else { return }
            let documents = await Self.documents(items)
            guard !Task.isCancelled, let self else { return }
            for item in items { self.calendarItems[item.id] = item }
            self.dates += documents
            self.loaded()
        })
    }

    private nonisolated static func documents(_ items: [TimelineItem]) async -> [QuickDocument] {
        items.map(QuickDocument.init(calendarItem:))
    }

    private func loaded() {
        outstanding -= 1
        rank()
    }

    private func rank() {
        guard let query, active, !parsingInput else { return }
        matching?.cancel()
        matching = Task { [weak self, scope, dates, notes, letters = mail.documents] in
            let found = await Self.matches(query, scope: scope, dates: dates, notes: notes, letters: letters)
            guard !Task.isCancelled, let self, self.active else { return }
            self.waitingForMatches = false
            self.results = found
            self.busy = self.outstanding > 0
            let targets = self.destinations
            let stillVisible = self.selected.map { targets.contains($0) || self.creations.contains($0) } ?? false
            if !self.moved || !stillVisible {
                self.selected = targets.first ?? (self.busy ? nil : self.suggested)
            }
            if self.pendingReturn && !self.busy {
                self.pendingReturn = false
                if let selected = self.selected { self.perform(selected) }
            }
        }
    }

    private nonisolated static func matches(_ query: QuickQuery, scope: QuickDocument.Kind?,
                                            dates: [QuickDocument], notes: [QuickDocument],
                                            letters: [QuickDocument]) async -> [QuickDocument] {
        let documents: [QuickDocument]
        switch scope {
        case .event, .reminder: documents = dates.filter { $0.kind == scope }
        case .note: documents = notes
        case .mail: documents = letters
        case nil: documents = letters + dates + notes
        }
        return query.ranked(documents, limit: 40)
    }

    func move(_ step: Int) {
        guard !parsingInput else { return }
        let targets = (waitingForMatches ? [] : destinations) + creations
        guard !targets.isEmpty else { return }
        let index = selected.flatMap { targets.firstIndex(of: $0) } ?? (step > 0 ? -1 : 0)
        choose(targets[(index + step + targets.count) % targets.count])
    }

    func switchGroup() {
        guard !parsingInput else { return }
        if let selected, creations.contains(selected), !waitingForMatches, let first = destinations.first { choose(first) }
        else if let suggested { choose(suggested) }
    }

    private func choose(_ target: QuickTarget) {
        pendingReturn = false
        pendingCreation = nil
        moved = true
        selected = target
    }

    func enter() {
        if let selected { perform(selected) }
        else if busy { pendingReturn = true }
    }

    func create(_ kind: QuickDocument.Kind) {
        guard !empty else { return }
        if parsingInput { pendingCreation = kind; return }
        perform(.create(kind))
    }

    func perform(_ target: QuickTarget) {
        guard active, !parsingInput,
              (!waitingForMatches && destinations.contains(target)) || creations.contains(target) else { return }
        choose(target)
        if case .create(let kind) = target, kind != .note {
            guard var suggestion = query?.suggestion, let capture = CaptureCoordinator.shared else { return }
            guard capture.window == nil else {
                error = String(localized: "Завершите создание в уже открытой панели.")
                return
            }
            suggestion.kind = kind == .mail ? .mail : kind == .event ? .event : .reminder
            let input = source
            QuickPanel.current?.dismiss()
            capture.show(text: input, parsed: suggestion)
            return
        }
        if case .item(.mail, let id) = target {
            guard let item = mail.items[id] else { return }
            QuickPanel.current?.dismiss()
            _ = model.openQuickMail(item)
            return
        }

        // Смена раздела в главном окне закрывает встроенный редактор.
        if let problem = model.quickNavigationProblem {
            error = problem
            return
        }
        let input = source
        QuickPanel.current?.dismiss()
        NSApp.windows.first { $0 is MainWindow }?.makeKeyAndOrderFront(nil)
        switch target {
        case .section(let section):
            model.assistantOpen = false
            model.dayCalendarOpen = false
            model.phoneOpen = false
            model.show(section)
        case .day(let day): model.openQuickDay(day)
        case .item(.note, let id): _ = model.openQuickNote(id)
        case .item(_, let id):
            if let item = calendarItems[id] {
                let day = results.first { $0.target == target }.flatMap { query?.matchingDay($0) }
                model.openQuickDay(day ?? item.time, selecting: item)
            }
        case .create(.note): _ = model.createQuickNote(input)
        case .create: break
        }
    }
}
