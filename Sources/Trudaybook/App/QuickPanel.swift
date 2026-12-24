import AppKit
import SwiftUI
import TrudaybookCore

/// ⌘O принадлежит приложению. Закрытие палитры возвращает курсор прежнему
/// редактору, а нажатия в ней не применяются к письму под окном.
@MainActor
final class QuickPanel: NSPanel {
    private(set) static var current: QuickPanel?
    private let search: QuickSearch
    private let top: CGFloat

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    static func show(model: AppModel) {
        guard current == nil, !CaptureCoordinator.isKey, NSApp.modalWindow == nil else { return }
        let parent = NSApp.keyWindow ?? NSApp.mainWindow
        guard let screen = parent?.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: Space.xl, dy: Space.xl)
        let anchor = parent?.frame ?? bounds
        let width = min(650, bounds.width)
        let left = min(bounds.maxX - width, max(bounds.minX, anchor.midX - width / 2))
        let top = min(bounds.maxY, max(bounds.minY + 630, anchor.maxY - min(145, anchor.height * 0.18)))
        let frame = NSRect(x: left, y: top - 330, width: width, height: 330)
        let panel = QuickPanel(model: model, frame: frame)
        current = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private init(model: AppModel, frame: NSRect) {
        search = QuickSearch(model: model)
        top = frame.maxY
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        title = String(localized: "Найти или создать…")
        isReleasedWhenClosed = false
        isRestorable = false
        isOpaque = false
        backgroundColor = .clear
        isExcludedFromWindowsMenu = true
        hasShadow = true
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        let hosting = NSHostingView(rootView: QuickSearchView(search: search).glassControls())
        hosting.sizingOptions = []
        contentView = hosting
    }

    func fit(_ height: CGFloat) {
        guard let screen, height > 0 else { return }
        let bottom = screen.visibleFrame.minY + Space.xl
        let size = min(top - bottom, ceil(height))
        guard abs(frame.height - size) >= 1 else { return }
        setFrame(NSRect(x: frame.minX, y: top - size, width: frame.width, height: size), display: true)
    }

    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isKeyWindow else { return }
            self.dismiss()
        }
    }

    override func performClose(_ sender: Any?) { dismiss() }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    func dismiss() {
        guard Self.current === self else { return }
        Self.current = nil
        search.stop()
        close()
    }

    func handle(_ event: NSEvent) -> Bool {
        guard isKeyWindow, (firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command {
            if let key = event.charactersIgnoringModifiers, let digit = Int(key), (1...4).contains(digit) {
                if !event.isARepeat { search.create(QuickSearch.kinds[digit - 1]) }
                return true
            }
            if event.charactersIgnoringModifiers == "o" || event.charactersIgnoringModifiers == "w" {
                if !event.isARepeat { dismiss() }
                return true
            }
        }
        if event.keyCode == 48, flags.isEmpty || flags == .shift {
            search.switchGroup()
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case KeyNavigation.up: search.move(-1)
        case KeyNavigation.down: search.move(1)
        case KeyNavigation.escape: dismiss()
        case KeyNavigation.returnKey, KeyNavigation.enter:
            if !event.isARepeat { search.enter() }
        default: return false
        }
        return true
    }
}

private extension QuickDocument.Kind {
    var symbol: String {
        switch self {
        case .reminder: "bell"
        case .event: "calendar"
        case .mail: "envelope"
        case .note: "note.text"
        }
    }
    var title: String {
        switch self {
        case .reminder: String(localized: "Напоминание")
        case .event: String(localized: "Встреча")
        case .mail: String(localized: "Письмо")
        case .note: String(localized: "Заметка")
        }
    }
    var plural: String {
        switch self {
        case .reminder: String(localized: "Напоминания")
        case .event: String(localized: "Встречи")
        case .mail: String(localized: "Письма")
        case .note: String(localized: "Заметки")
        }
    }
}

private struct QuickSearchView: View {
    @ObservedObject var search: QuickSearch
    @FocusState private var focused: Bool
    private static let resultHeight: CGFloat = 48
    private static let shortDate = AppLanguage.formatter(ru: "d MMM", template: "dMMM")
    private static let longDate = AppLanguage.formatter(ru: "d MMM yyyy", template: "dMMMyyyy")

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.sm) {
                    if search.empty {
                        Text("Разделы").modifier(GroupTitle())
                    } else {
                        filter
                    }
                    destinations
                    if let suggestion = search.query?.suggestion {
                        if !search.destinations.isEmpty { Divider().padding(.horizontal, Space.lg) }
                        HStack {
                            Text("Создать").modifier(GroupTitle())
                            Spacer()
                            if !search.busy && search.destinations.isEmpty {
                                Text("Совпадений нет").font(.app(.label)).foregroundStyle(Palette.secondaryText)
                                    .padding(.trailing, Space.lg)
                            }
                        }
                        VStack(spacing: Space.xxs) {
                            ForEach(Array(QuickSearch.kinds.enumerated()), id: \.offset) { index, kind in
                                creation(kind, number: index + 1, suggestion: suggestion)
                            }
                        }
                    }
                    if let message = search.error {
                        InlineNotice(message).padding(.horizontal, Space.lg)
                    }
                }
                .padding(Space.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    QuickPanel.current?.fit(height + Self.headerHeight + Self.footerHeight + Space.hairline * 2)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            footer
        }
        .modifier(QuickPanelSurface())
        // При создании NSHostingView панель ещё не ключевая. Фокус должен
        // перейти в поле после показа, иначе пробел нажимает кнопку «Esc».
        .defaultFocus($focused, true)
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private static let headerHeight: CGFloat = 58
    private static let footerHeight: CGFloat = 36

    private var header: some View {
        HStack(spacing: Space.xl) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondaryText)
            TextField("Найти или создать…", text: $search.text)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel("Найти или создать…")
            if search.busy {
                ProgressView().controlSize(.small)
            }
            if !search.text.isEmpty {
                Button {
                    search.text = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.app(.large)).foregroundStyle(.secondary)
                }.buttonStyle(.plain).labelHelp(String(localized: "Очистить поиск"))
            }
            Button { QuickPanel.current?.dismiss() } label: { QuickKey(value: "Esc") }
                .buttonStyle(.plain).labelHelp(String(localized: "Закрыть"))
        }
        .font(.app(.title))
        .padding(.horizontal, Space.section)
        .frame(height: Self.headerHeight)
    }

    private var filter: some View {
        CapsulePicker("Где искать", selection: $search.scope,
                      values: [nil] + QuickSearch.kinds.map(Optional.some)) { kind in
            Text(kind?.plural ?? String(localized: "Везде")).frame(maxWidth: .infinity)
        }
        .onChange(of: search.scope) { _, _ in focused = true }
    }

    private var destinations: some View {
        let sections = search.sections
        let day = search.day
        let count = search.results.count + sections.count + (day == nil ? 0 : 1)
        return Group {
            if count > 0 {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(sections) { section in
                                row(.section(section), symbol: section.symbol, title: section.title)
                            }
                            if let day {
                                row(.day(day), symbol: "calendar.day.timeline.leading", title: Format.dayTitle(day),
                                    detail: String(localized: "Открыть день в календаре"))
                            }
                            ForEach(search.results, id: \.target) { document in
                                let detail = [document.kind.title, document.subtitle].filter { !$0.isEmpty }.joined(separator: " · ")
                                row(document.target, symbol: document.kind.symbol, title: document.title,
                                    detail: detail, trailing: resultDate(document))
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: CGFloat(min(5, count)) * Self.resultHeight)
                    .onChange(of: search.selected) { _, target in
                        if let target, search.destinations.contains(target) { reader.scrollTo(target) }
                    }
                }
            }
        }
    }

    private func row(_ target: QuickTarget, symbol: String, title: String,
                     detail: String = "", trailing: String = "") -> some View {
        QuickRow(selected: search.selected == target, action: { search.perform(target) }) {
            glyph(symbol)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(verbatim: title.isEmpty ? String(localized: "Без названия") : title)
                    .font(.app(.body, weight: .medium))
                if !detail.isEmpty {
                    Text(verbatim: detail).font(.app(.label)).foregroundStyle(Palette.secondaryText)
                }
            }
            Spacer(minLength: Space.md)
            if !trailing.isEmpty {
                Text(verbatim: trailing).font(.app(.label)).foregroundStyle(Palette.secondaryText)
                    .monospacedDigit().layoutPriority(1)
            }
            Image(systemName: "arrow.up.right").font(.app(.label, weight: .medium))
                .foregroundStyle(Palette.secondaryText)
        }
        .frame(height: Self.resultHeight)
        .id(target)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.app(.large, weight: .medium))
            .foregroundStyle(Color.accentColor).frame(width: Space.page)
    }

    private func creation(_ kind: QuickDocument.Kind, number: Int, suggestion: CaptureSuggestion) -> some View {
        let dated = kind == .event || kind == .reminder
        let title = kind == .note ? search.source : suggestion.title
        return QuickRow(selected: search.selected == .create(kind), action: { search.create(kind) }) {
            glyph(kind.symbol)
            Text(kind.title).font(.app(.body, weight: .medium)).layoutPriority(1)
            Text(verbatim: title).foregroundStyle(Palette.secondaryText)
            Spacer(minLength: 0)
            if dated, let date = suggestion.dates.first {
                let label = suggestion.needsDateChoice ? String(localized: "Уточнить дату")
                    : dateText(date.start, time: date.hasTime) + (date.end.map { "–" + Format.time($0) } ?? "")
                Text(verbatim: label).font(.app(.label, weight: .medium))
                    .foregroundStyle(Palette.secondaryText).layoutPriority(1)
            }
            QuickKey(value: "⌘\(number)").layoutPriority(1)
        }
        .frame(height: ControlMetrics.primaryAction)
    }

    private func resultDate(_ document: QuickDocument) -> String {
        guard let date = document.date else { return "" }
        return dateText(date, time: document.kind == .mail || search.hasTime(document))
    }

    private func dateText(_ date: Date, time: Bool) -> String {
        let calendar = search.model.calendar
        let label: String
        if calendar.isDate(date, inSameDayAs: search.now) { label = String(localized: "Сегодня") }
        else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: search.now),
                calendar.isDate(date, inSameDayAs: tomorrow) { label = String(localized: "Завтра") }
        else {
            let formatter = calendar.isDate(date, equalTo: search.now, toGranularity: .year) ? Self.shortDate : Self.longDate
            label = formatter.string(from: date)
        }
        return time ? label + ", " + Format.time(date) : label
    }

    private var footer: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "arrow.up.arrow.down")
            Text("Выбрать")
            if !search.empty && !search.destinations.isEmpty {
                Spacer()
                Text(verbatim: "Tab").fontWeight(.medium)
                if case .create = search.selected { Text("К результатам") }
                else { Text("К созданию") }
            }
            Spacer()
            Image(systemName: "return")
            if case .create(.note) = search.selected { Text("Создать заметку") }
            else if case .create = search.selected { Text("Проверить поля") }
            else { Text("Открыть") }
        }
        .lineLimit(1)
        .font(.app(.label))
        .foregroundStyle(Palette.secondaryText)
        .padding(.horizontal, Space.section)
        .frame(height: Self.footerHeight)
    }

    private struct GroupTitle: ViewModifier {
        func body(content: Content) -> some View {
            content.font(.app(.label, weight: .semibold)).foregroundStyle(Palette.secondaryText)
                .padding(.horizontal, Space.lg).padding(.vertical, Space.xs)
        }
    }
}

private struct QuickKey: View {
    let value: String
    var body: some View {
        Text(verbatim: value).font(.app(.label, weight: .medium))
            .foregroundStyle(Palette.secondaryText).padding(.horizontal, Space.sm).padding(.vertical, Space.xxs)
            .background(Fill.subtle, in: RoundedRectangle(cornerRadius: Radius.xs))
            .fixedSize()
    }
}

private struct QuickRow<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.lg, content: content)
                .lineLimit(1)
                .padding(.horizontal, Space.lg)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .background(selected ? Fill.accentSoft : hovering ? Fill.hover : .clear,
                            in: RoundedRectangle(cornerRadius: Radius.md))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}
