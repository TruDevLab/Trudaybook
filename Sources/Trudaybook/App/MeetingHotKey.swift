import AppKit
import Carbon.HIToolbox
import Combine
import TrudaybookCore

/// ⌃⌥⌘J из любой программы — подключиться к текущей или ближайшей онлайн-встрече.
@MainActor
final class MeetingHotKey {
    /// Показ в меню и настройках — те же клавиши, что регистрируются.
    static let title = "⌃⌥⌘J"
    static let menuKey = "j"
    static let menuModifiers: NSEvent.ModifierFlags = [.control, .option, .command]
    private let model: AppModel
    private let fallback: () -> Void
    private var watch: AnyCancellable?

    /// `fallback` — когда подключаться не к чему (показать окошко с днём).
    init(model: AppModel, fallback: @escaping () -> Void) {
        self.model = model
        self.fallback = fallback
        watch = model.$joinHotKey.sink { [weak self] enabled in
            DispatchQueue.main.async { [weak self] in
                let shortcut = SystemHotKeys.Shortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: UInt32(controlKey | optionKey | cmdKey))
                SystemHotKeys.shared.set(.join, enabled: enabled, shortcut: shortcut) { [weak self] in self?.join() }
            }
        }
    }

    /// Открыть ссылку текущей или ближайшей встречи сегодня; не к чему — окошко дня.
    func join() {
        // Во время записи сочетания Carbon может забрать эту клавишу раньше
        // локального обработчика. Проверка не должна подключать к звонку.
        if let source = CaptureSources.current, source.recording {
            source.rejectJoinShortcut()
            return
        }
        Task {
            if let link = await model.nearestMeetingLink() {
                DebugLog.write("быстрое подключение: \(link.provider.rawValue)")
                MeetingOpener.open(link)
            } else {
                NSSound.beep()
                fallback()
            }
        }
    }
}
