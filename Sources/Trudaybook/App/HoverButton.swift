import SwiftUI

/// Меняется только рисунок кнопки. Соседи и область нажатия остаются на месте.
struct ToolbarPressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Motion.pressedScale : 1)
            .opacity(configuration.isPressed && SystemLook.reduceMotion ? Alpha.edge : 1)
            .animation(configuration.isPressed ? Motion.press : Motion.release, value: configuration.isPressed)
            .opacity(isEnabled ? 1 : Alpha.disabled)
    }
}

/// Кнопка-значок, которая под курсором раздвигается и показывает подпись.
/// Одна на всё окно: панель действий и ряды кнопок в правой панели.
enum HoverMotion {
    /// Мягкая пружина без отскока: подпись проявляется, соседи плавно
    /// отъезжают. Меняется внутри `withAnimation` — тогда анимируется
    /// раскладка всего ряда, а не одна кнопка (иначе соседи прыгали).
    static var animation: Animation {
        SystemLook.reduceMotion ? Motion.quick : .spring(response: 0.42, dampingFraction: 0.9)
    }
}

/// Вид кнопки: значок и — когда раскрыта — подпись.
struct HoverLabel: View {
    let title: String
    let symbol: String
    var expanded: Bool
    var tint: Color?

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .foregroundStyle(tint ?? .primary)
            if expanded {
                Text(title)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.asymmetric(
                        insertion: .opacity.animation(HoverMotion.animation.delay(0.05)),
                        removal: .opacity.animation(Motion.quick)))
            }
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, Space.lg)
        .frame(height: ControlMetrics.fieldHeight)
        .frame(minWidth: 40)
        .clipped()
        // Свёрнутая кнопка — один значок; VoiceOver читает подпись всегда.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
    }
}

/// Компактное действие в области чтения: фиксированный размер позволяет
/// безопасно навести курсор даже на самом узком краю панели.
struct HoverIconButton: View {
    let title: String
    let symbol: String
    var tint: Color?
    var help: String?
    let action: () -> Void
    @ViewState private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(tint ?? Color.primary)
                .frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
                .background(Capsule().fill(hovered && isEnabled ? Fill.hover : Fill.subtle))
                .contentShape(Capsule())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .help(help ?? title)
        .accessibilityLabel(Text(title))
    }
}

/// Значок в шапке письма: «белый лист», приоритет, сохранить, открыть
/// в окне. Без рамки — это второстепенное рядом с заголовком; под
/// курсором подсвечен, чтобы было видно, что нажимается. Раньше рядом
/// стояли три разных вида: без рамки, в рамке и в пунктире.
struct HeaderIcon: View {
    let symbol: String
    var tint: Color?
    @ViewState private var hovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(.app(.text, weight: .medium))
            // `Color.primary`, а не `.primary`: у `.borderless` иерархическое
            // `.primary` — вторичное, значок казался выключенным.
            .foregroundStyle(tint ?? Color.primary)
            .frame(width: ControlMetrics.fieldHeight, height: ControlMetrics.fieldHeight)
            .background(Capsule()
                .fill(hovered ? Fill.hover : .clear))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}
