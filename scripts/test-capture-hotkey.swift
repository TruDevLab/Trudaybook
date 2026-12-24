import AppKit
import Carbon.HIToolbox

// Проба собирается вместе с SystemHotKeys.swift, без профиля и журнала приложения.
enum DebugLog {
    static func write(_ message: String) {}
}

@main @MainActor
private enum HotKeyProbe {
    typealias Shortcut = SystemHotKeys.Shortcut
    static let keys = SystemHotKeys.shared
    static let candidates = [kVK_ANSI_H, kVK_ANSI_B, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_W,
                             kVK_ANSI_V, kVK_ANSI_U, kVK_ANSI_Y, kVK_ANSI_Z, kVK_ANSI_X].map {
        Shortcut(keyCode: UInt32($0), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
    }

    static func check(_ ok: Bool, _ message: String) {
        if !ok {
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }

    // Проверяем занятость через Carbon независимо от состояния SystemHotKeys.
    static func available(_ shortcut: Shortcut) -> Bool {
        let id = EventHotKeyID(signature: 0x5445_5354, id: 1) // 'TEST'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(),
                                         UInt32(kEventHotKeyExclusive), &ref)
        if status == eventHotKeyExistsErr { return false }
        check(status == noErr && ref != nil, "Carbon не принял пробную регистрацию (\(status))")
        check(UnregisterEventHotKey(ref) == noErr, "Не удалось освободить пробную клавишу")
        return true
    }

    // Событие адресовано только обработчику нашего процесса. Не посылаем
    // нажатия в активное приложение, не читаем выделение и системный буфер.
    static func press(signature: OSType = 0x5444_424B) {
        var event: EventRef?
        let status = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                 GetCurrentEventTime(), 0, &event)
        check(status == noErr && event != nil, "Не удалось создать событие Carbon (\(status))")
        defer { ReleaseEvent(event) }
        var key = EventHotKeyID(signature: signature, id: SystemHotKeys.Command.capture.rawValue)
        check(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                MemoryLayout<EventHotKeyID>.size, &key) == noErr, "Не задан идентификатор команды")
        SendEventToEventTarget(event, GetApplicationEventTarget())
        // Обработчик вызывает замыкание в следующем обороте главной очереди.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let free = candidates.indices.shuffled().lazy.filter { available(candidates[$0]) }
        guard let firstIndex = free.first else {
            check(false, "Нет свободного сочетания для проверки")
            return
        }
        let first = candidates[firstIndex]
        var calls = [Int]()
        keys.set(.capture, enabled: true, shortcut: first) { calls.append(1) }
        check(!keys.conflicts.contains(.capture) && !available(first), "Команда не заняла сочетание")

        if CommandLine.arguments.count == 2, let index = Int(CommandLine.arguments[1]), candidates.indices.contains(index) {
            // Родитель уже держит эту комбинацию. Неэксклюзивная регистрация
            // здесь дала бы ложный успех без доставки нажатий.
            keys.set(.capture, enabled: true, shortcut: candidates[index]) { calls.append(2) }
            check(keys.conflicts.contains(.capture) && available(first), "Конфликт не обнаружен или осталась старая клавиша")
            press()
            check(calls.isEmpty, "При конфликте сработал обработчик")
            keys.set(.capture, enabled: true, shortcut: first) { calls.append(3) }
            press()
            check(!keys.conflicts.contains(.capture) && calls == [3], "После конфликта не удалось сменить клавишу")
            keys.set(.capture, enabled: false, shortcut: first) {}
            return
        }

        press(signature: 0x5445_5354)
        check(calls.isEmpty, "Команда приняла событие с чужой сигнатурой")
        press()
        check(calls == [1], "Событие Carbon не дошло ровно до одного обработчика")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = [String(firstIndex)]
        try child.run()
        child.waitUntilExit()
        check(child.terminationStatus == 0, "Проверка конфликта между процессами не прошла")

        guard let nextIndex = free.first(where: { $0 != firstIndex }) else {
            check(false, "Нет второго свободного сочетания для проверки")
            return
        }
        let next = candidates[nextIndex]
        keys.set(.capture, enabled: true, shortcut: next) { calls.append(2) }
        check(available(first) && !available(next), "Назначение не перешло на другое сочетание")
        press()
        check(calls == [1, 2], "После смены сочетания вызван неверный обработчик")
        keys.set(.capture, enabled: false, shortcut: next) {}
        press()
        check(available(next) && calls == [1, 2], "Сочетание или обработчик остались после отключения")
        print("Carbon — регистрация, событие, смена, конфликт между процессами, восстановление и отключение прошли")

        let standard = Shortcut(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | shiftKey))
        if available(standard) {
            keys.set(.capture, enabled: true, shortcut: standard) {}
            check(!keys.conflicts.contains(.capture) && !available(standard), "Не удалось назначить ⌃⇧N")
            keys.set(.capture, enabled: false, shortcut: standard) {}
            check(available(standard), "Не удалось освободить ⌃⇧N")
            print("⌃⇧N — сочетание доступно, проверено и освобождено")
        } else {
            print("⌃⇧N — сочетание уже занято, проверка пропущена")
        }
    }
}
