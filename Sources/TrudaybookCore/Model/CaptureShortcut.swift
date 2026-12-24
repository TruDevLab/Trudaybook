import Foundation

/// Для Carbon и локальных нажатий нужна одна и та же физическая клавиша.
/// «N» остаётся на месте и после переключения на русскую раскладку.
public struct CaptureShortcut: Hashable, Sendable {
    public let code: UInt16
    public let modifiers: KeyCombo.Modifiers
    public let key: String

    public var combo: KeyCombo { KeyCombo(key, modifiers) }
    public var storage: String { "\(code):\(modifiers.rawValue)" }

    private static let ansi: [UInt16: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
        11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0", 31: "o",
        32: "u", 34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m", 49: " "
    ]

    public static let standard = CaptureShortcut(code: 45, modifiers: [.control, .shift])!
    public static let presets = [
        standard,
        CaptureShortcut(code: 49, modifiers: .option)!,
        CaptureShortcut(code: 45, modifiers: [.control, .option])!,
        CaptureShortcut(code: 45, modifiers: [.control, .option, .command])!
    ]

    public init?(code: UInt16, modifiers: KeyCombo.Modifiers) {
        // Не перехватываем обычный набор, ввод символов через ⌥, ⌘C, ⌘V
        // или системный пробел переключения раскладки и Spotlight.
        guard let key = Self.ansi[code],
              modifiers.isSubset(of: [.control, .option, .command, .shift]),
              key == " " ? modifiers == .option : modifiers.rawValue.nonzeroBitCount >= 2,
              KeyCombo(key, modifiers) != KeyCombo("j", [.control, .option, .command]) else { return nil }
        self.key = key
        self.code = code
        self.modifiers = modifiers
    }

    public init?(storage: String) {
        let parts = storage.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let code = UInt16(parts[0]), let mask = Int(parts[1]) else { return nil }
        self.init(code: code, modifiers: .init(rawValue: mask))
    }
}
