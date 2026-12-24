import ApplicationServices
import Foundation

/// Разрешение macOS проверяется без чтения содержимого окон.
enum CapturePrivacy {
    static var perApplication: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static func isTrusted(for target: String?, prompt: Bool = false) -> Bool {
        if !perApplication { return AXIsProcessTrusted() }
        guard let options = targetOptions(for: target, prompt: prompt) else { return false }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func targetOptions(for target: String?, prompt: Bool) -> [String: Any]? {
        guard let target, !target.isEmpty else { return nil }
        // В SDK 27.2 ещё нет kAXTrustedCheckOptionTargetBundleIdentifier.
        // В 27.3 общий AXIsProcessTrusted() не отвечает за конкретную программу.
        return [
            "AXTrustedCheckOptionTargetBundleIdentifier": target,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt
        ]
    }

    static func openSettings(using open: (URL) -> Bool) -> Bool {
        // Один и тот же якорь открывает «Универсальный доступ» в старых
        // версиях и «Обход защиты системы и приложений» начиная с 27.3.
        let links = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        ]
        return links.compactMap(URL.init(string:)).contains(where: open)
    }
}
