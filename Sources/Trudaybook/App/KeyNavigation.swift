import AppKit
import WebKit
import TrudaybookCore

extension NSEvent {
    var commandKey: String? { KeyCombo.commandKey(code: keyCode, characters: charactersIgnoringModifiers) }
}

/// Стрелки вверх-вниз без модификаторов — к соседнему письму или событию
/// (с ⇧ — растянуть выделение);
/// цифры 0–3 — приоритет выбранного;
/// Esc — снять выбор и вернуться к сводке дня (или очистить поиск);
/// ↩ — открыть выбранное письмо в отдельном окне.
///
/// Через перехват клавиш окна, а не фокус SwiftUI: список писем и таймлайн
/// — не поля ввода, фокуса у них нет, а переходить хочется сразу после
/// щелчка по письму. Стрелки не трогаются, когда их ждёт кто-то другой:
/// поле ввода, текст письма, открытый лист или ответ.
@MainActor
enum KeyNavigation {
    static let up: UInt16 = 126
    static let down: UInt16 = 125
    static let delete: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let escape: UInt16 = 53
    static let returnKey: UInt16 = 36
    static let enter: UInt16 = 76

    /// Общая проверка для пунктов меню и обычных клавиш списка.
    static func selectionVisible(in window: NSWindow, model: AppModel) -> Bool {
        guard model.section == .home || model.section == .mail || model.section == .calendar,
              !model.createKeyboardFocused, !model.chatInputFocused, window.attachedSheet == nil else { return false }
        guard model.dayCalendarOpen || model.assistantOpen || model.phoneOpen else { return true }
        let width = window.contentView?.bounds.width ?? window.frame.width
        return width >= (model.section == .mail ? 1308 : 1108)
    }

    /// `true` — клавиша обработана и дальше не идёт.
    static func handle(_ event: NSEvent, window: NSWindow?, model: AppModel) -> Bool {
        let arrow = event.keyCode == up || event.keyCode == down
        // ⌫ (и ⌘⌫, как в Почте) — выбранные письма в «Корзину».
        let erase = event.keyCode == delete || event.keyCode == forwardDelete
        // Цифры 0–3 — приоритет выбранного письма (как ⌘0…⌘3 в меню).
        let priority = event.charactersIgnoringModifiers.flatMap(Int.init).flatMap(Priority.init(rawValue:))
        let escape = event.keyCode == Self.escape
        let open = event.keyCode == returnKey || event.keyCode == enter
        // ⇧ со стрелкой — растянуть выделение в списке.
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let extend = arrow && modifiers == .shift
        // Пока инструмент закрывает основную рабочую область, клавиши
        // списка не должны менять скрытое письмо или помечать другое прочитанным.
        if event.type == .keyDown, let window, event.window === window, window.attachedSheet == nil,
           model.dayCalendarOpen || model.assistantOpen || model.phoneOpen {
            if escape, modifiers.isEmpty, !model.createKeyboardFocused, !model.chatInputFocused,
               !(window.firstResponder is NSText) {
                if model.dayCalendarOpen { model.dayCalendarOpen = false }
                else if model.assistantOpen { model.assistantOpen = false }
                else { model.phoneOpen = false }
                return true
            }
            if !selectionVisible(in: window, model: model) { return false }
        }
        guard event.type == .keyDown, arrow || priority != nil || erase || escape || open,
              let window, event.window === window, window.attachedSheet == nil,
              modifiers.isEmpty || extend || (erase && modifiers == .command),
              model.draft == nil, !model.createKeyboardFocused,
              // Список и таймлайн, по которым ходят стрелки, — на домашней
              // и в почте; в календаре Esc закрывает встречу справа.
              model.section == .home || model.section == .mail || (escape && model.section == .calendar)
        else { return false }
        if let responder = window.firstResponder, isTextOrWeb(responder) { return false }
        // В очереди «Сегодня» фокус принадлежит её кнопкам. Стрелки не
        // должны выбирать невидимую строку обычной почты или таймлайна.
        if model.showsTodayQueue && (!escape || model.selectedID == nil) { return false }
        if escape {
            // Как щелчок по пустому месту: к сводке дня.
            if model.selectedID != nil || !model.multiSelection.isEmpty {
                model.showDayOverview()
            } else if model.relatedTarget != nil {
                model.exitRelated()
            } else if model.showsDashboard, !model.dashboardSearch.isEmpty {
                model.dashboardSearch = ""
            } else if model.showsDashboard, model.dashboardListOpen {
                model.closeDashboardList()
            } else if model.showsDashboard {
                model.hideSavedFilters()
            } else if !model.searchText.isEmpty {
                model.searchText = ""
            } else {
                return false
            }
        } else if open {
            guard let item = model.selectedLetter else { return false }
            LetterWindow.show(item, model: model)
        } else if erase {
            let targets = model.trashTargets
            guard !targets.isEmpty else { return false }
            if !event.isARepeat { model.trash(targets) }
        } else if let priority {
            guard model.multiSelection.isEmpty, let id = model.selectedID else { return false }
            model.setPriority(priority, for: id)
        } else if extend {
            model.extendSelection(by: event.keyCode == down ? 1 : -1)
        } else {
            model.moveSelection(by: event.keyCode == down ? 1 : -1)
        }
        return true
    }

    private static func isTextOrWeb(_ responder: NSResponder) -> Bool {
        if responder is NSText { return true }
        var view = responder as? NSView
        while let current = view {
            if current is WKWebView || current is NSTextView || current is NSTextField
                || current is NSDatePicker || current is NSPopUpButton || current is NSStepper { return true }
            view = current.superview
        }
        return false
    }
}
