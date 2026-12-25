import AppKit
import SwiftUI
import TrudaybookCore

/// «Справка → Сочетания клавиш» (⌘/).
///
/// Меню — из самого меню: список не разойдётся с тем, что на деле работает.
/// Ниже — клавиши, которых в меню нет: список, ответ, чат.
@MainActor
enum ShortcutsWindow {
    private static var window: NSWindow?
    static let focusSearch = Notification.Name("Trudaybook.ShortcutsSearch")

    struct Row: Identifiable {
        let id = UUID()
        let keys: String
        let title: String
    }

    struct Section: Identifiable {
        var id = UUID()
        let title: String
        let rows: [Row]
    }

    static func refresh() {
        if current != nil { current?.contentViewController = content() }
    }

    private static func content() -> NSViewController {
        let hosting = NSHostingController(rootView: ShortcutsView(sections: menuSections() + extraSections).glassControls())
        // Размер окна — свой, а не наименьший у SwiftUI: иначе названия переносятся.
        hosting.sizingOptions = []
        return hosting
    }

    static func show() {
        let hosting = content()
        if let window {
            window.contentViewController = hosting
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .resizable]
        window.title = String(localized: "Сочетания клавиш")
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 760, height: 720))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }

    /// Открытое окно — для отладочного снимка.
    static var current: NSWindow? { window?.isVisible == true ? window : nil }

    /// Пункты меню с сочетаниями, по меню. Системные (диктовка, эмодзи)
    /// и скрытые запасные пункты — не наши, их не показываем.
    static func menuSections() -> [Section] {
        (NSApp.mainMenu?.items ?? []).compactMap { holder in
            guard let menu = holder.submenu else { return nil }
            let rows = items(in: menu).compactMap { item -> Row? in
                guard let combo = KeyCombo(item) else { return nil }
                return Row(keys: combo.display, title: item.title)
            }
            return rows.isEmpty ? nil : Section(title: menu.title, rows: rows)
        }
    }

    /// Пункты меню вместе с вложенными (приоритет, «Найти»).
    static func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item -> [NSMenuItem] in
            if let submenu = item.submenu { return items(in: submenu) }
            guard !item.isSeparatorItem, !item.isAlternate, !item.isHidden,
                  !item.keyEquivalentModifierMask.contains(.function),
                  item.keyEquivalent != " " || item === CaptureSources.current?.menuItem else { return [] }
            return [item]
        }
    }

    /// Клавиши без пункта в меню — где они работают.
    static var extraSections: [Section] {
        [
            Section(title: String(localized: "Найти или создать…"), rows: [
                Row(keys: "↑ ↓", title: String(localized: "Выбрать результат или действие")),
                Row(keys: "Tab", title: String(localized: "Перейти от результатов к созданию и обратно")),
                Row(keys: "⌘1…⌘4", title: String(localized: "Напоминание, встреча, письмо или заметка")),
                Row(keys: "↩", title: String(localized: "Открыть выбранное")),
                Row(keys: "Esc", title: String(localized: "Закрыть")),
            ]),
            Section(title: String(localized: "Захват текста"), rows: [
                Row(keys: "⌘1…⌘4", title: String(localized: "Напоминание, встреча, письмо или заметка")),
                Row(keys: "⌘↩", title: String(localized: "Разобрать текст")),
                Row(keys: "Esc", title: String(localized: "Закрыть")),
            ]),
            Section(title: String(localized: "Список и таймлайн"), rows: [
                Row(keys: "↑ ↓", title: String(localized: "Соседнее письмо или событие")),
                Row(keys: "⇧↑ ⇧↓", title: String(localized: "Выделить несколько")),
                Row(keys: "↩", title: String(localized: "Открыть письмо в окне")),
                Row(keys: "Esc", title: String(localized: "Снять выбор — к сводке дня")),
                Row(keys: "⌫  ⌘⌫", title: String(localized: "В «Корзину»")),
                Row(keys: "1 2 3 0", title: String(localized: "Приоритет: высокий, средний, низкий, без")),
            ]),
            Section(title: String(localized: "Письма и ответы"), rows: [
                Row(keys: "⌘↩", title: String(localized: "Отправить")),
                Row(keys: "Esc", title: String(localized: "Отмена")),
                Row(keys: "⌘B ⌘I ⌘U", title: String(localized: "Жирный, курсив, подчёркнутый")),
            ]),
            Section(title: String(localized: "Заметки"), rows: [
                Row(keys: "⌘F", title: String(localized: "Найти в заметке")),
                Row(keys: "⌥⌘F", title: String(localized: "Поиск в заметках")),
                Row(keys: "⌘B ⌘I", title: String(localized: "Жирный, курсив")),
            ] + NoteFormatting.lists.map { Row(keys: $0.combo.display, title: $0.title) } + [
                Row(keys: "↩", title: String(localized: "Продолжить список или выйти из пустого пункта")),
                Row(keys: "Tab ⇧Tab", title: String(localized: "Вложенность списка или переход между ячейками")),
            ]),
            Section(title: String(localized: "Чат с ассистентом"), rows: [
                Row(keys: "⌘↩", title: String(localized: "Отправить вопрос")),
                Row(keys: "⌘K", title: String(localized: "Новый разговор")),
                Row(keys: "⌘.", title: String(localized: "Остановить ответ")),
            ]),
        ]
    }

    /// Сочетания, которые ловят не меню, а кнопки в окне: с меню они
    /// не должны совпадать.
    static let windowCombos: [(combo: KeyCombo, title: String)] = [
        (KeyCombo("\r"), String(localized: "Отправить")),
        (KeyCombo("k"), String(localized: "Новый разговор")),
        (KeyCombo("."), String(localized: "Остановить ответ")),
        (KeyCombo("b"), String(localized: "Жирный")),
        (KeyCombo("i"), String(localized: "Курсив")),
        (KeyCombo("u"), String(localized: "Подчёркнутый")),
    ] + NoteFormatting.lists.map { ($0.combo, $0.title) }

    /// В журнал при запуске: занято ли какое-то сочетание дважды.
    static func logDuplicates() {
        let menu = (NSApp.mainMenu?.items ?? []).compactMap(\.submenu).flatMap(items(in:))
            .compactMap { item in KeyCombo(item).map { (combo: $0, title: item.title) } }
        let duplicates = KeyCombo.duplicates(menu + windowCombos)
        if duplicates.isEmpty {
            DebugLog.write("сочетания: \(menu.count) в меню, повторов нет")
        } else {
            for (combo, titles) in duplicates {
                DebugLog.write("сочетания: \(combo.display) занято дважды — \(titles.joined(separator: ", "))")
            }
        }
    }
}

private struct ShortcutsView: View {
    let sections: [ShortcutsWindow.Section]
    @ViewState private var query = ""
    @FocusState private var focused: Bool

    private var matches: [ShortcutsWindow.Section] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return sections }
        let combination = KeyCombo(query: text)?.display
        return sections.compactMap { section in
            if section.title.localizedCaseInsensitiveContains(text) { return section }
            let rows = section.rows.filter { row in
                if let combination { return row.keys.split(separator: " ").contains { $0 == combination } }
                return row.title.localizedCaseInsensitiveContains(text) || row.keys.localizedCaseInsensitiveContains(text)
            }
            return rows.isEmpty ? nil : .init(id: section.id, title: section.title, rows: rows)
        }
    }

    var body: some View {
        VStack(spacing: Space.sm) {
            ListSearchField(text: $query, focus: $focused, prompt: "Действие или сочетание клавиш")
                .padding(.horizontal, Space.page)
                .padding(.top, Space.page)
            let results = matches
            if results.isEmpty {
                EmptyState(symbol: "magnifyingglass", text: String(localized: "Ничего не нашлось"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid(results)
            }
        }
        .frame(minWidth: 560, minHeight: 400)
        .onAppear { focused = true }
        .onReceive(NotificationCenter.default.publisher(for: ShortcutsWindow.focusSearch)) { _ in focused = true }
        .onExitCommand {
            if query.isEmpty { ShortcutsWindow.current?.performClose(nil) }
            else { query = "" }
        }
    }

    private func grid(_ results: [ShortcutsWindow.Section]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)],
                      alignment: .leading, spacing: Space.section) {
                ForEach(results) { section in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(section.title).font(.headline)
                        ForEach(section.rows) { row in
                            HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                                Text(row.keys)
                                    .font(.body.monospaced())
                                    .foregroundStyle(Palette.secondaryText)
                                    .frame(width: 72, alignment: .trailing)
                                Text(row.title)
                                Spacer(minLength: 0)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .padding(Space.page)
        }
        .id(query.isEmpty)
    }
}
