import Foundation

/// Для Carbon и локальных нажатий нужна одна и та же физическая клавиша.
/// «N» остаётся на месте и после переключения на русскую раскладку.
public struct CaptureShortcut: Hashable, Sendable {
    public let code: UInt16
    public let modifiers: KeyCombo.Modifiers
    public let key: String

    public var combo: KeyCombo { KeyCombo(key, modifiers) }
    public var storage: String { "\(code):\(modifiers.rawValue)" }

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
        guard let key = KeyCombo.ansi[code],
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
