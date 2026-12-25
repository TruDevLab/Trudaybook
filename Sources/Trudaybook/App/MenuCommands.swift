import AppKit
import WebKit
import TrudaybookCore

extension AppModel {
    /// ⇧⌘U меняет прочитанность только у явно выбранных писем.
    /// Свёрнутая тема не должна заодно менять все ответы внутри неё.
    var readSelection: [TimelineItem] {
        if section == .mail { return quickActionLetters }
        guard let letter = selectedLetter, !EmailFile.isFileItem(letter.id), !isDraft(letter) else { return [] }
        return [letter]
    }

    var visibleSpan: CalendarSpan? {
        if section == .calendar { return calendarSpan }
        if section == .home, !showsTodayQueue { return showsWeek ? .week : .day }
        return nil
    }

    func canChooseSpan(_ span: CalendarSpan) -> Bool {
        visibleSpan != nil && (section == .calendar || span == .day || span == .week)
    }

    var hasDateNavigation: Bool {
        dayCalendarOpen || visibleSpan != nil || (section == .notes && notesSectionState.mode == .day)
    }

    /// Шаг совпадает со стрелками открытого календаря. Панель справа
    /// хранит собственный день, не связанный с основной сеткой.
    func navigateDate(_ offset: Int) {
        if dayCalendarOpen {
            if offset == 0 { showDayCalendarToday() } else { shiftDayCalendar(offset) }
        } else if section == .notes, notesSectionState.mode == .day {
            notesSectionState.moveDay(offset, model: self)
        } else if visibleSpan != nil {
            if offset == 0 { showToday() }
            else if section == .calendar { shiftCalendar(offset) }
            else { shiftDay(offset) }
        }
    }
}

/// «Найти» (⌘F), «Найти далее» (⌘G), «Найти ранее» (⇧⌘G).
///
/// В редакторе и в теле письма ищем по документу, вне них — по списку.
@MainActor
final class FindMenuTarget: NSObject, NSMenuItemValidation {
    static let shared = FindMenuTarget()
    /// Курсор в поиск по списку, настройкам или сочетаниям.
    /// `false` — у этого окна такого поиска нет.
    var focusSearch: (NSWindow) -> Bool = { _ in false }

    static func items() -> [NSMenuItem] {
        [item(String(localized: "Найти…"), "f", .showFindInterface),
         item(String(localized: "Найти далее"), "g", .nextMatch),
         item(String(localized: "Найти ранее"), "G", .previousMatch)]
    }

    private static func item(_ title: String, _ key: String, _ action: NSTextFinder.Action) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(find(_:)), keyEquivalent: key)
        item.keyEquivalentModifierMask = .command
        item.tag = action.rawValue
        item.target = shared
        return item
    }

    @objc func find(_ sender: NSMenuItem) {
        guard let window = NSApp.keyWindow else { return }
        if let target = Self.findable(in: window) {
            target.performTextFinderAction(sender)
        } else if sender.tag == NSTextFinder.Action.showFindInterface.rawValue {
            _ = focusSearch(window)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let window = NSApp.keyWindow else { return false }
        if Self.findable(in: window) != nil { return true }
        guard item.tag == NSTextFinder.Action.showFindInterface.rawValue else { return false }
        return window is MainWindow || window === SettingsWindow.current || window === ShortcutsWindow.current
    }

    /// Где искать: поле с текстом в фокусе, тело письма в фокусе — или
    /// единственное тело письма в окне, где нет поиска по почте.
    private static func findable(in window: NSWindow) -> NSResponder? {
        if let text = window.firstResponder as? NSTextView, !text.isFieldEditor {
            return text.usesFindBar ? text : nil
        }
        let field = (window.firstResponder as? NSTextView)?.delegate as? NSSearchField
        var view = (field as NSView?) ?? window.firstResponder as? NSView
        while let current = view {
            if current is SearchableWebView { return current }
            view = current.superview
        }
        if LetterWindow.key != nil, let content = window.contentView { return LetterPrint.letterView(in: content) }
        return nil
    }
}

/// Для письма и визуальной заметки команды поиска работают одинаково,
/// в том числе когда в фокусе уже само поле поиска.
class SearchableWebView: WKWebView, NSSearchFieldDelegate {
    var findPrompt: String { String(localized: "Найти") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeFindField()
    }

    /// Поле поиска поверх документа. `NSTextFinder` здесь не годится: открыто
    /// `WKWebView` его клиентом не объявлен, и приведение роняло программу.
    private var findField: NSSearchField?

    override func performTextFinderAction(_ sender: Any?) {
        guard let tag = (sender as? NSValidatedUserInterfaceItem)?.tag,
              let action = NSTextFinder.Action(rawValue: tag) else { return }
        switch action {
        case .showFindInterface: showFindField()
        case .nextMatch: findNext(backwards: false)
        case .previousMatch: findNext(backwards: true)
        case .hideFindInterface: hideFindField()
        default: break
        }
    }

    private func showFindField() {
        let field = findField ?? {
            let field = NSSearchField()
            field.placeholderString = findPrompt
            field.sendsSearchStringImmediately = false
            field.target = self
            field.action = #selector(findFromField)
            field.delegate = self
            addSubview(field)
            findField = field
            return field
        }()
        placeFindField()
        window?.makeFirstResponder(field)
    }

    func resetFind() {
        if findField != nil { hideFindField() }
    }

    private func hideFindField() {
        let restoreFocus = findField?.currentEditor() != nil
        findField?.removeFromSuperview()
        findField = nil
        if restoreFocus { window?.makeFirstResponder(self) }
    }

    @objc private func findFromField() { findNext(backwards: false) }

    private func findNext(backwards: Bool) {
        guard let text = findField?.stringValue, !text.isEmpty else {
            showFindField()
            return
        }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        find(text, configuration: configuration) { result in
            if !result.matchFound { NSSound.beep() }
        }
    }

    /// Esc в поле — закрыть поиск, ↩ — следующее совпадение.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        hideFindField()
        return true
    }

    /// В правом верхнем углу документа.
    private func placeFindField() {
        guard let findField else { return }
        let width = min(260, max(0, bounds.width - 16))
        let height = findField.intrinsicContentSize.height
        findField.frame = NSRect(x: bounds.width - width - 8, y: isFlipped ? 8 : bounds.height - height - 8,
                                 width: width, height: height)
    }
}

/// «Напечатать…» (⌘P): письмо в окне письма или выбранное в главном.
@MainActor
enum LetterPrint {
    static func run() {
        guard let window = NSApp.keyWindow, let content = window.contentView,
              let view = letterView(in: content) else {
            NSSound.beep()
            return
        }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let operation = view.printOperation(with: info)
        // Без размера WebKit отдаёт печати пустой лист.
        operation.view?.frame = view.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// Тело письма в окне: в фокусе — оно, иначе первое видимое письмо
    /// (описание встречи — тоже `MailWebView`, но оно листается с панелью).
    static func letterView(in root: NSView) -> MailWebView? {
        if let focused = root.window?.firstResponder as? NSView {
            var view: NSView? = focused
            while let current = view {
                if let web = current as? MailWebView { return web }
                view = current.superview
            }
        }
        var queue = [root]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let web = view as? MailWebView, !web.forwardsScroll, !web.isHiddenOrHasHiddenAncestor { return web }
            queue += view.subviews
        }
        return nil
    }
}

/// Главное окно: ⌘W и красная кнопка его прячут, а не закрывают.
/// Почта, напоминания и значок в строке меню продолжают работать;
/// вернуть окно — щелчок по значку в Dock или «Окно → Trudaybook».
final class MainWindow: NSWindow {
    override func performClose(_ sender: Any?) {
        orderOut(sender)
    }
}
