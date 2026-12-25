import Foundation

/// Сочетание клавиш как его видит меню: клавиша и модификаторы.
///
/// Ядро не знает AppKit, поэтому модификаторы — свои; приложение
/// переводит их в `NSEvent.ModifierFlags`. Здесь — то, что легко
/// сломать и стоит проверять тестами: запись ⇧, вид «⇧⌘N» и повторы.
public struct KeyCombo: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    static let ansi: [UInt16: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
        11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0", 31: "o",
        32: "u", 34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m", 49: " "
    ]

    /// У собственных обработчиков нет переключения раскладки AppKit.
    /// Латинские раскладки оставляем как есть, а для кириллицы и символов
    /// над цифрами с ⇧ смотрим на физическую клавишу, как при захвате.
    public static func commandKey(code: UInt16, characters: String?) -> String? {
        let key = characters?.lowercased()
        if let key, key.count == 1, let character = key.first, character.isASCII && (character.isLetter || character.isNumber) {
            return key
        }
        return ansi[code] ?? key
    }

    /// В справке проще набрать «cmd+shift+u», чем вставить значки ⇧⌘U.
    public init?(query: String) {
        var parts = query.lowercased().components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count > 1, var key = parts.popLast(), !key.isEmpty else { return nil }
        var modifiers: Modifiers = []
        for word in parts {
            switch word {
            case "cmd", "command", "⌘": modifiers.insert(.command)
            case "alt", "opt", "option", "⌥": modifiers.insert(.option)
            case "ctrl", "control", "⌃": modifiers.insert(.control)
            case "shift", "⇧": modifiers.insert(.shift)
            default: return nil
            }
        }
        switch key {
        case "enter", "return": key = "\r"
        case "delete", "backspace": key = "\u{7f}"
        case "tab": key = "\t"
        case "space": key = " "
        default: guard key.count == 1 else { return nil }
        }
        self.init(key, modifiers)
    }

    public let key: String
    public let modifiers: Modifiers

    /// ⇧ с буквой — заглавной буквой и без ⇧ в маске, как в стандартном
    /// меню AppKit. Строчная буква с маской ⇧ в меню рисуется верно, но
    /// нажатие до пункта не доходит. Заглавная без маски — то же самое,
    /// и два таких пункта — повтор.
    public init(_ key: String, _ modifiers: Modifiers = .command) {
        var key = key
        var modifiers = modifiers
        if key.count == 1, let letter = key.first, letter.isLetter, modifiers.contains(.shift) {
            key = key.uppercased()
            modifiers.remove(.shift)
        }
        self.key = key
        self.modifiers = modifiers
    }

    /// Нажат ли ⇧: в маске или заглавной буквой.
    public var hasShift: Bool {
        modifiers.contains(.shift) || (key.count == 1 && key.first.map { $0.isLetter && $0.isUppercase } == true)
    }

    /// Как в меню macOS: «⌃⌥⇧⌘» в этом порядке, затем клавиша.
    public var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if hasShift { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.symbol(for: key)
    }

    static func symbol(for key: String) -> String {
        switch key {
        case "\r": "↩"
        case "\u{1b}": "Esc"
        case "\u{8}", "\u{7f}": "⌫"
        case "\t": "⇥"
        case " ": String(localized: "Пробел")
        case "-": "−"
        default: key.uppercased()
        }
    }

    /// Сочетания, занятые больше одного раза: `[сочетание: кем]`.
    /// Пустое — повторов нет.
    public static func duplicates(_ entries: [(combo: KeyCombo, title: String)]) -> [KeyCombo: [String]] {
        Dictionary(grouping: entries, by: \.combo)
            .filter { $0.value.count > 1 }
            .mapValues { $0.map(\.title) }
    }
}
