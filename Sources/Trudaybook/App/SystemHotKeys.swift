import Carbon.HIToolbox
import Combine
import Foundation

/// Carbon отдаёт только зарегистрированные комбинации, без наблюдения
/// за набором текста. События приходят на один application target, поэтому
/// у них общий обработчик, различающий и программу, и команду.
@MainActor
final class SystemHotKeys: ObservableObject {
    static let shared = SystemHotKeys()
    enum Command: UInt32 {
        case join = 1, capture = 2
    }

    struct Shortcut: Equatable {
        let keyCode: UInt32
        let modifiers: UInt32
    }

    nonisolated private static let signature: OSType = 0x5444_424B // 'TDBK'
    private var handler: EventHandlerRef?
    private var registered: [Command: (shortcut: Shortcut, reference: EventHotKeyRef, perform: () -> Void)] = [:]
    @Published private(set) var conflicts: Set<Command> = []

    private init() {}

    func set(_ command: Command, enabled: Bool, shortcut: Shortcut, perform: @escaping () -> Void) {
        if enabled, registered[command]?.shortcut == shortcut { return }
        if let binding = registered.removeValue(forKey: command) {
            UnregisterEventHotKey(binding.reference)
        }
        conflicts.remove(command)
        guard enabled else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == SystemHotKeys.signature, let command = Command(rawValue: key.id)
                else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async { SystemHotKeys.shared.registered[command]?.perform() }
                return noErr
            }, 1, &type, nil, &handler)
            guard result == noErr else { conflicts.insert(command); return }
        }
        let id = EventHotKeyID(signature: Self.signature, id: command.rawValue)
        var reference: EventHotKeyRef?
        // Иначе Carbon может принять занятое сочетание, даже когда
        // все его нажатия будет получать другая программа.
        let flags = command == .capture ? UInt32(kEventHotKeyExclusive) : 0
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id,
                                         GetApplicationEventTarget(), flags, &reference)
        guard status == noErr, let reference else {
            conflicts.insert(command)
            DebugLog.write("глобальное сочетание: команда \(command.rawValue) недоступна (\(status))")
            return
        }
        registered[command] = (shortcut, reference, perform)
    }
}
