import AppKit
import SwiftUI

// Доступность: VoiceOver и управление с клавиатуры.
//
// `.help` даёт подсказку под курсором, но VoiceOver читает её лишь как
// пояснение — кнопка-значок без своего названия звучит как имя картинки
// («chevron.left»). А вид с `onTapGesture` вместо `Button` (нужен там, где
// кнопка мешала бы перетаскиванию или двойному щелчку) для VoiceOver
// вообще не кнопка.

extension View {
    /// Подсказка и название для VoiceOver — у кнопки, на которой только значок.
    /// Строку — через `String(localized:)`: свои функции компилятор
    /// в выгрузку перевода не берёт.
    func labelHelp<S: StringProtocol>(_ text: S) -> some View {
        help(text).accessibilityLabel(Text(text))
    }

    /// Вид, который нажимается жестом, — для VoiceOver кнопка с тем же действием.
    /// `label` — название, если по содержимому его не понять.
    func actsAsButton(_ label: String? = nil, action: @escaping () -> Void) -> some View {
        modifier(ActsAsButton(label: label, action: action))
    }

    /// Строка с действием по щелчку, внутри которой есть свои кнопки: группа,
    /// у группы — названное действие, кнопки внутри остаются доступными.
    func actsAsRow(_ actionName: String, action: @escaping () -> Void) -> some View {
        accessibilityElement(children: .contain)
            .accessibilityAction(named: Text(actionName), action)
    }
}

private struct ActsAsButton: ViewModifier {
    let label: String?
    let action: () -> Void

    func body(content: Content) -> some View {
        let element = content
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
        if let label {
            element.accessibilityLabel(Text(label))
        } else {
            element
        }
    }
}

/// Кольцо появляется после перехода к управлению с клавиатуры, а не при
/// автоматическом назначении первого фокуса AppKit при открытии окна.
@MainActor
final class KeyboardInteraction: ObservableObject {
    static let shared = KeyboardInteraction()
    @Published private(set) var showsFocus = false

    func observe(_ event: NSEvent) {
        let next: Bool
        switch event.type {
        case .leftMouseDown, .rightMouseDown: next = false
        case .keyDown where event.keyCode == 48: next = true
        default: return
        }
        if next != showsFocus { showsFocus = next }
    }
}

/// Пунктирная рамка фокуса отличается от непрерывной заливки выбранного режима.
struct KeyboardFocusRing: ViewModifier {
    @FocusState private var focused: Bool
    @ObservedObject private var interaction = KeyboardInteraction.shared
    func body(content: Content) -> some View {
        content
            .focused($focused)
            .focusEffectDisabled()
            .overlay {
                // Смены активного окна касаются лишь текущей рамки.
                if focused && interaction.showsFocus {
                    ActiveRing()
                }
            }
    }

    private struct ActiveRing: View {
        @Environment(\.controlActiveState) private var active
        var body: some View {
            if active == .key {
                RoundedRectangle(cornerRadius: Radius.sm)
                    .strokeBorder(Palette.controlBorder, style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func keyboardFocusRing() -> some View { modifier(KeyboardFocusRing()) }
}
