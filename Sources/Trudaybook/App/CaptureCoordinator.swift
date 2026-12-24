import AppKit
import SwiftUI
import TrudaybookCore

/// Плавающая панель не переводит главное окно на текущий рабочий стол.
/// После её закрытия система сама отдаёт клавиатуру исходному приложению.
@MainActor
private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performClose(_ sender: Any?) { CaptureCoordinator.shared?.cancel() }
    override func cancelOperation(_ sender: Any?) { CaptureCoordinator.shared?.escape() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.isARepeat, [36, 76].contains(event.keyCode),
           (firstResponder as? NSTextView)?.isFieldEditor != false { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if let text = firstResponder as? NSTextView {
            // Return подтверждает составной символ или вставляет перевод строки.
            if text.hasMarkedText() && [36, 76, 53].contains(event.keyCode) { return false }
            if flags.isEmpty && !text.isFieldEditor && [36, 76].contains(event.keyCode) { return false }
        }
        if flags == .command, let key = event.charactersIgnoringModifiers, let digit = Int(key), (1...4).contains(digit) {
            if !event.isARepeat { CaptureCoordinator.shared?.selectKind(CaptureKind.allCases[digit - 1]) }
            return true
        }
        if flags.isEmpty, firstResponder === self, [123, 124].contains(event.keyCode) {
            CaptureCoordinator.shared?.moveKind(by: event.keyCode == 123 ? -1 : 1)
            return true
        }
        if flags == .command, event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        // У неактивирующей панели в строке меню всё ещё другое приложение.
        if flags == .command, let text = firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers {
            case "v": text.pasteAsPlainText(nil)
            case "c": text.copy(nil)
            case "x": text.cut(nil)
            case "a": text.selectAll(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class CaptureCoordinator {
    static var shared: CaptureCoordinator?
    static var isKey: Bool { shared?.window?.isKeyWindow == true }
    private let model: AppModel
    private var session: CaptureSession?
    private(set) var window: NSPanel?
    private(set) var receivedService = false
    var isSaving: Bool { session?.saving == true }
    var isWriting: Bool { session?.writing == true }

    init(model: AppModel) { self.model = model }

    func receiveService(text: String) {
        receivedService = true
        // Службе достаточно принять данные. Обработку и показ начинаем после
        // возврата из запроса, даже если он пришёл при запуске приложения.
        DispatchQueue.main.async { [weak self] in self?.show(text: text) }
    }

    func show(text: String, mailID: String? = nil, parsed: CaptureSuggestion? = nil, external: Bool = false) {
        if let window, let session {
            if session.source.isEmpty { session.external = external }
            if !session.saving, session.replacement == nil, text != session.source || mailID != session.mailID {
                if session.source.isEmpty { session.start(text: text, mailID: mailID) }
                else { session.offerReplacement(text: text, mailID: mailID) }
            }
            window.makeKeyAndOrderFront(nil)
            return
        }

        let session = CaptureSession(model: model)
        session.external = external
        self.session = session
        let screen = (parsed == nil ? nil : NSApp.keyWindow?.screen)
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let size = NSSize(width: min(530, available.width - Space.page), height: min(440, available.height))
        let panel = CapturePanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = parsed == nil ? String(localized: "Создать из выделения…") : String(localized: "Быстрое создание")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isRestorable = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.setFrameOrigin(NSPoint(x: available.midX - size.width / 2, y: available.midY - size.height / 2))
        window = panel
        session.start(text: text, mailID: mailID, parsed: parsed)
        let view = CaptureView(session: session, model: model).glassControls()
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.makeKeyAndOrderFront(nil)
    }

    func fit(_ height: CGFloat, session: CaptureSession) {
        guard session === self.session, let window, let screen = window.screen, height > 0 else { return }
        let visible = screen.visibleFrame.insetBy(dx: Space.md, dy: Space.md)
        var frame = window.frame
        let target = min(ceil(height), visible.height)
        guard abs(target - frame.height) >= 1 else { return }
        frame.origin.y = max(visible.minY, min(frame.maxY, visible.maxY) - target)
        frame.size.height = target
        window.setFrame(frame, display: true)
    }

    func moveKind(by offset: Int) {
        guard let session, !session.saving, session.replacement == nil, let kind = session.draft?.kind,
              let index = CaptureKind.allCases.firstIndex(of: kind) else { return }
        let count = CaptureKind.allCases.count
        session.draft?.kind = CaptureKind.allCases[(index + offset + count) % count]
    }

    func selectKind(_ kind: CaptureKind) {
        guard let session, !session.saving, session.replacement == nil else { return }
        session.draft?.kind = kind
    }

    func escape() {
        if session?.replacement != nil { session?.replace(false) } else { cancel() }
    }

    func cancel() {
        guard !isSaving else { return }
        session?.stop()
        session = nil
        window?.close()
        window?.contentView = nil
        window = nil
    }

    func showSample(_ name: String, sources: CaptureSources) {
        guard model.options.demo else { return }
        let text = Demo.captureSample(name)
        if text.isEmpty {
            show(text: "")
        } else {
            // Реальный селектор службы с отдельным буфером, без регистрации в системе.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.setString(text, forType: .string)
            var error: NSString?
            sources.captureInTrudaybook(board, userData: nil, error: &error)
            if error != nil { DebugLog.write("демо: служба не приняла выделение") }
        }
    }
}
