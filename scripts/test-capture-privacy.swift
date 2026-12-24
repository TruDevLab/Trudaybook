import ApplicationServices
import Foundation

/// Проверяем переход и адресность запроса, не трогая разрешения компьютера.
@main private enum CapturePrivacyProbe {
    static func main() {
        var links: [String] = []
        func check(at success: Int?) {
            links = []
            let opened = CapturePrivacy.openSettings { url in
                links.append(url.absoluteString)
                return links.count == success
            }
            precondition(opened == (success != nil))
            precondition(links.count == (success ?? 3))
            precondition(links.first == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        }

        check(at: 1)
        check(at: 2)
        check(at: 3)
        check(at: nil)
        precondition(Set(links).count == 3)
        precondition(links[1].hasSuffix("?Privacy_Accessibility"))
        precondition(links[2].hasSuffix("PrivacySecurity.extension"))

        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let key = "AXTrustedCheckOptionTargetBundleIdentifier"
        precondition(CapturePrivacy.targetOptions(for: nil, prompt: true) == nil)
        precondition(CapturePrivacy.targetOptions(for: "", prompt: false) == nil)
        for ask in [false, true] {
            let options = CapturePrivacy.targetOptions(for: "org.example.Editor", prompt: ask)
            precondition(options?[key] as? String == "org.example.Editor")
            precondition(options?[prompt] as? Bool == ask)
        }
        print("Переход в настройки, отказ открытия и запрос для выбранной программы проверены.")
    }
}
