import AppKit
import Carbon.HIToolbox
import Combine
import TrudaybookCore
import WebKit

/// Буфер запроса службы, своё окно и AX — независимые источники.
/// Если выделение получить нельзя, остаётся явная вставка в пустую панель.
@MainActor
final class CaptureSources: NSObject, ObservableObject {
    static let testingService = Bundle.main.bundleIdentifier == "com.trudaybook.Trudaybook.demo.service"
    private(set) static weak var current: CaptureSources?
    static var menuTitle: String { String(localized: "Создать из выделения…") }
    private(set) weak var menuItem: NSMenuItem?

    let demo: Bool
    @Published private(set) var shortcut: CaptureShortcut
    @Published private(set) var recording = false
    @Published private(set) var recordingError: String?
    @Published var hotKeyEnabled: Bool {
        didSet {
            request = UUID()
            guard !demo else { return }
            UserDefaults.standard.set(hotKeyEnabled, forKey: "captureHotKey")
            configureHotKey()
            refreshAccess()
        }
    }
    @Published var readSelection: Bool {
        didSet {
            request = UUID()
            guard !demo else { return }
            UserDefaults.standard.set(readSelection, forKey: "captureReadSelection")
            refreshAccess()
        }
    }
    @Published private(set) var accessGranted = false
    @Published private(set) var accessOpenFailed = false
    @Published private(set) var targetRequested = false
    // Храним только последнюю программу для проверки разрешения по возвращении.
    // Состояние не записывается в настройки и сбрасывается при отключении захвата.
    private var lastSource: NSRunningApplication?
    private var request = UUID()

    var accessTarget: String? {
        guard CapturePrivacy.perApplication, let source = lastSource, !source.isTerminated else { return nil }
        return source.localizedName ?? source.bundleIdentifier
    }

    init(model: AppModel) {
        demo = model.options.demo
        let defaults = UserDefaults.standard
        // Выключившим глобальный вызов оставляем его выключенным. Открыть
        // пустую панель можно без разрешения читать другие программы.
        hotKeyEnabled = !demo && (defaults.object(forKey: "captureHotKey") as? Bool ?? true)
        readSelection = !demo && defaults.bool(forKey: "captureReadSelection")
        shortcut = demo ? .standard : defaults.string(forKey: "captureShortcut")
            .flatMap(CaptureShortcut.init(storage:)) ?? .standard
        super.init()
        Self.current = self
        if !demo || Self.testingService { NSApp.servicesProvider = self }
    }

    func connect(to item: NSMenuItem) {
        menuItem = item
        // После обновления программы прежнюю комбинацию мог занять новый пункт меню.
        if conflict(for: shortcut) != nil { shortcut = .standard }
        applyShortcut()
    }

    private func conflict(for candidate: CaptureShortcut) -> String? {
        let items = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(ShortcutsWindow.items(in:)) ?? []
        return items.first { $0 !== menuItem && KeyCombo($0) == candidate.combo }?.title
            ?? ShortcutsWindow.windowCombos.first { $0.combo == candidate.combo }?.title
    }

    func choose(_ candidate: CaptureShortcut) {
        if let command = conflict(for: candidate) {
            recordingError = String(localized: "Это сочетание уже назначено команде «\(command)».")
            return
        }
        cancelRecording()
        shortcut = candidate
        if !demo { UserDefaults.standard.set(candidate.storage, forKey: "captureShortcut") }
        applyShortcut()
        ShortcutsWindow.refresh()
    }

    private func applyShortcut() {
        request = UUID()
        menuItem?.keyEquivalent = shortcut.combo.key
        var flags: NSEvent.ModifierFlags = []
        let modifiers = shortcut.combo.modifiers
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.command) { flags.insert(.command) }
        menuItem?.keyEquivalentModifierMask = flags
        configureHotKey()
    }

    func configureHotKey() {
        guard !demo else { return }
        let modifiers = shortcut.modifiers
        var mask: UInt32 = 0
        if modifiers.contains(.control) { mask |= UInt32(controlKey) }
        if modifiers.contains(.option) { mask |= UInt32(optionKey) }
        if modifiers.contains(.shift) { mask |= UInt32(shiftKey) }
        if modifiers.contains(.command) { mask |= UInt32(cmdKey) }
        let binding = SystemHotKeys.Shortcut(keyCode: UInt32(shortcut.code), modifiers: mask)
        SystemHotKeys.shared.set(.capture, enabled: hotKeyEnabled, shortcut: binding) { [weak self] in
            guard let self else { return }
            if self.recording { self.cancelRecording() }
            else { self.captureSelection() }
        }
    }

    func startRecording() {
        SettingsWindow.current?.makeFirstResponder(nil)
        recordingError = nil
        recording = true
    }

    func rejectJoinShortcut() {
        let command = String(localized: "Подключиться к ближайшей встрече")
        recordingError = String(localized: "Это сочетание уже назначено команде «\(command)».")
    }

    func cancelRecording() {
        recording = false
        recordingError = nil
    }

    /// Используем только уже полученные приложением события. Это сохраняет
    /// локальное сочетание и в редакторах, где Ctrl обрабатывает само поле.
    func handleLocalKey(_ event: NSEvent) -> Bool {
        if recording, let settings = SettingsWindow.current, settings.isKeyWindow, event.window === settings {
            if event.isARepeat { return true }
            if event.keyCode == KeyNavigation.escape { cancelRecording(); return true }
            if event.keyCode == kVK_ANSI_J, KeyCombo.Modifiers(event.modifierFlags) == [.control, .option, .command] {
                rejectJoinShortcut()
                return true
            }
            guard let candidate = CaptureShortcut(code: event.keyCode, modifiers: .init(event.modifierFlags)) else {
                recordingError = String(localized: "Выберите букву или цифру с двумя модификаторами либо ⌥Пробел.")
                return true
            }
            choose(candidate)
            return true
        }
        guard event.keyCode == shortcut.code, KeyCombo.Modifiers(event.modifierFlags) == shortcut.modifiers,
              !CaptureCoordinator.isKey, QuickPanel.current?.isKeyWindow != true, TourWindow.keyModel == nil,
              (event.window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        if !event.isARepeat { captureLocal(in: event.window?.firstResponder as? NSView) }
        return true
    }

    func refreshAccess() {
        guard !demo, hotKeyEnabled, readSelection else {
            lastSource = nil
            targetRequested = false
            accessGranted = false
            accessOpenFailed = false
            return
        }
        if lastSource?.isTerminated == true { lastSource = nil }
        accessGranted = CapturePrivacy.isTrusted(for: lastSource?.bundleIdentifier)
    }

    /// Прямой переход работает и при повторном нажатии, когда система
    /// не показывает запрос. Пользователь сам выбирает разрешённые приложения.
    func openAccessSettings() {
        guard !demo, hotKeyEnabled, readSelection else { return }
        accessOpenFailed = !CapturePrivacy.openSettings(using: NSWorkspace.shared.open)
    }

    /// В режиме «Сначала спрашивать» доверие может быть временным.
    /// Вызывать только по явной кнопке в настройках, не при чтении текста.
    func requestTargetAccess() {
        guard !demo, hotKeyEnabled, readSelection, accessTarget != nil,
              let id = lastSource?.bundleIdentifier else { return }
        accessGranted = CapturePrivacy.isTrusted(for: id, prompt: true)
        targetRequested = true
    }

    /// macOS ждёт синхронного ответа на запрос службы. Нельзя удерживать буфер
    /// до показа панели или ждать загрузки календарей и почты.
    @objc func captureInTrudaybook(_ board: NSPasteboard, userData: String?,
                                   error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        request = UUID()
        guard board.name != .general, let text = board.string(forType: .string) else {
            error.pointee = String(localized: "Выделите обычный текст и повторите команду.") as NSString
            return
        }
        CaptureCoordinator.shared?.receiveService(text: text)
    }

    func captureSelection() {
        // У неактивирующей панели «передним» может остаться чужое приложение.
        // Повторное нажатие внутри неё не должно запрашивать его выделение.
        guard !CaptureCoordinator.isKey, QuickPanel.current?.isKeyWindow != true else { return }
        if TourWindow.tryCaptureExample() { return }
        request = UUID()
        if NSApp.isActive {
            captureLocal(in: NSApp.keyWindow?.firstResponder as? NSView)
            return
        }
        guard !demo, hotKeyEnabled, readSelection, !IsSecureEventInputEnabled(),
              let source = NSWorkspace.shared.frontmostApplication, source != NSRunningApplication.current else {
            CaptureCoordinator.shared?.show(text: "", external: true)
            return
        }
        targetRequested = false
        lastSource = source
        refreshAccess()
        guard accessGranted else {
            CaptureCoordinator.shared?.show(text: "", external: true)
            return
        }

        // Пока другая программа отвечает, фокус должен оставаться у неё.
        // Запоздалый результат не должен открывать панель поверх нового окна.
        let id = request
        let pid = source.processIdentifier
        // Координаты AX отсчитываются от верхнего края основного экрана.
        // Фиксируем точку в момент вызова, пока указатель над сообщением.
        let mouse = NSEvent.mouseLocation
        let pointer = NSScreen.screens.first.map { CGPoint(x: mouse.x, y: $0.frame.maxY - mouse.y) }
        let panel = CaptureCoordinator.shared?.window
        Task { [weak self] in
            let text = await Task.detached(priority: .userInitiated) {
                CaptureSelection.read(pid: pid, pointer: pointer)
            }.value
            guard let self, self.request == id, self.hotKeyEnabled, self.readSelection,
                  source.isActive, !source.isTerminated, !CaptureCoordinator.isKey,
                  CaptureCoordinator.shared?.window === panel else { return }
            CaptureCoordinator.shared?.show(text: IsSecureEventInputEnabled() ? "" : text ?? "", external: true)
        }
    }

    static func addCommand(to menu: NSMenu, for view: NSView) {
        guard TourWindow.keyModel == nil else { return }
        let item = ClosureItem(menuTitle, key: "") { [weak view] in
            guard let view, view.window?.isKeyWindow == true else { return }
            current?.captureLocal(in: view)
        }
        item.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
    }

    private func captureLocal(in view: NSView?) {
        guard TourWindow.keyModel == nil else { return }
        request = UUID()
        var current = view
        while let source = current {
            if let editor = source as? NSTextView {
                CaptureCoordinator.shared?.show(text: Self.selectedText(in: editor))
                return
            }
            if let web = source as? WKWebView, web is MailWebView || web is VisualNoteWebView {
                captureWebSelection(in: web)
                return
            }
            current = source.superview
        }
        CaptureCoordinator.shared?.show(text: "")
    }

    private static func selectedText(in editor: NSTextView) -> String {
        guard !IsSecureEventInputEnabled(), !editor.hasMarkedText() else { return "" }
        if editor.isFieldEditor {
            guard let field = editor.delegate as? NSTextField, !(field is NSSecureTextField),
                  !(field.cell is NSSecureTextFieldCell) else { return "" }
        }
        let content = editor.string as NSString
        return editor.selectedRanges.compactMap { selection -> String? in
            let range = selection.rangeValue
            guard range.length > 0, range.location <= content.length,
                  range.length <= content.length - range.location else { return nil }
            return content.substring(with: range)
        }.joined(separator: "\n")
    }

    private func captureWebSelection(in web: WKWebView) {
        let id = request
        let mailID = (web as? MailWebView)?.images?.loadedInput?.messageID
        let script = "document.activeElement?.type === 'password' ? '' : window.getSelection().toString()"
        web.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self, weak web] result in
            MainActor.assumeIsolated {
                guard self?.request == id, let web, web.window?.isKeyWindow == true,
                      !web.isHiddenOrHasHiddenAncestor, TourWindow.keyModel == nil,
                      (web as? MailWebView)?.images?.loadedInput?.messageID == mailID else { return }
                let text = (try? result.get()) as? String ?? ""
                CaptureCoordinator.shared?.show(text: text, mailID: text.isEmpty ? nil : mailID)
            }
        }
    }
}
