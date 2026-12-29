import AppKit
import SwiftUI

// Токены оформления — одни числа на всё приложение.
//
// Раньше отступы, скругления, прозрачности и мелкие шрифты писались по
// месту, и одно и то же выглядело чуть по-разному: 12 скруглений, 29
// прозрачностей, шрифты 9.5 и 10.5 рядом. Новое — только из этих шкал;
// если ни одно значение не подходит, сначала подумать, не нужна ли новая
// ступень здесь, а не число в коде.
//
// Исключения — рисунки, а не интерфейс: небо, времена года, «сияние»
// (`SkyBackground`, `SkySeasons`, `Theme`) и иконка. Там числа — часть картинки.

/// Отступы и промежутки. Шаг — 2 до 12, дальше крупнее.
enum Space {
    /// Волосок: между строками плотного блока на таймлайне.
    static let hairline: CGFloat = 1
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 10
    static let xl: CGFloat = 12
    static let xxl: CGFloat = 16
    static let section: CGFloat = 20
    static let page: CGFloat = 24
}

/// Размеры интерактивных элементов: поле, кнопка в группе и главное действие.
enum ControlMetrics {
    static let fieldHeight: CGFloat = 28
    static let chatPreviewHeight: CGFloat = 480
    static let groupItem: CGFloat = 32
    static let primaryAction: CGFloat = 36
}

/// Скругления. `lg` — панели (`Panel.radius`), `md` — кнопки и карточки
/// внутри панелей, `sm` — поля и плашки-прямоугольники, `xs` — мелочь
/// (полоски, ячейки сетки), `xl` — плавающие окошки поверх окна.
enum Radius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 9
    static let lg: CGFloat = 12
    static let xl: CGFloat = 16
}

/// Заливки поверх стекла и фона. Нейтральные — от цвета текста, поэтому
/// сами светлеют в тёмной теме.
enum Fill {
    /// Подложка поля ввода, неактивной области.
    static var faint: Color { Color.primary.opacity(SystemLook.contrast ? 0.08 : 0.035) }
    /// Плашка, кнопка в покое, строка-подсказка.
    static var subtle: Color { Color.primary.opacity(SystemLook.contrast ? 0.12 : 0.05) }
    /// То же под курсором.
    static var hover: Color { Color.primary.opacity(SystemLook.contrast ? 0.2 : 0.09) }
    /// Обводка кнопки и карточки.
    static var stroke: Color { Color.primary.opacity(SystemLook.contrast ? 0.4 : 0.085) }
    /// Заметная нейтральная заливка: занятое время, ручка, полоса.
    static var strong: Color { Color.primary.opacity(SystemLook.contrast ? 0.4 : 0.25) }
    /// Выбор письма должен отличаться от акцентной заливки непрочитанного.
    static let mailSelection = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    /// Подпись может лежать поверх адресатов или заголовка.
    static let hoverTitle = Color(nsColor: .windowBackgroundColor)

    /// Акцент: выбранная строка, слабая подсветка.
    static let accentFaint = Color.accentColor.opacity(0.08)
    /// Выбранная плашка, вкладка.
    static let accentSoft = Color.accentColor.opacity(0.16)
    /// Цель броска, нажатая вкладка.
    static let accent = Color.accentColor.opacity(0.22)
    /// Ручка под курсором, рамка выбранного, стекло под брошенным письмом.
    static let accentStrong = Color.accentColor.opacity(0.6)
}

/// Системные настройки «Универсального доступа», которые меняют вид.
/// Читаются при каждой перерисовке: включили — окно перерисуется при
/// следующем изменении, перезапуск не нужен. Стекло (`glassEffect`)
/// подстраивается само; это — для своих заливок и движения.
enum SystemLook {
    /// «Увеличить контраст»: нейтральные заливки и рамки заметнее.
    static var contrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    /// «Уменьшить движение»: без пружин и выездов — сразу на место.
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
}

/// Прозрачности, у которых есть смысл.
enum Alpha {
    /// Подложка цветной плашки под её же цветом текста: `tint.opacity(Alpha.tint)`.
    static let tint: Double = 0.16
    /// Подложка счётчика: заметнее, текст на ней — обычного цвета.
    static let badge: Double = 0.25
    /// Выключенная кнопка или плашка.
    static let disabled: Double = 0.45
    /// Разобранное: письмо в архиве, прошедшая встреча.
    static let done: Double = 0.5
    /// Карточка встречи или напоминания, которые ждут действия.
    static let cardStrong: Double = 0.28
    /// Карточка без решения: приглашение без ответа, отменённая встреча.
    static let cardFaint: Double = 0.08
    /// Цветная рамка поверх своей же заливки.
    static let edge: Double = 0.7
    /// Подложка блока-сообщения: предупреждение, «отменено», пересказ ИИ.
    static let wash: Double = 0.1
}

/// Шкала мелких шрифтов — там, где системных стилей не хватает (плотный
/// таймлайн, мини-календарь, плашки). Дробных размеров нет: 9.5 и 10.5
/// на одном экране выглядели как ошибка, а не как иерархия.
/// Всё, что можно, — системными стилями (`.caption`, `.callout`…).
enum AppFont: CGFloat {
    case micro = 9
    case tiny = 10
    case small = 11
    case label = 12
    case text = 13
    case body = 14
    case large = 16
    case heading = 18
    case title = 20
    /// Значок пустого состояния.
    case glyph = 26
    /// Крупный значок в пустой правой панели.
    case hero = 36
}

extension Font {
    static func app(_ size: AppFont, weight: Font.Weight = .regular) -> Font {
        .system(size: size.rawValue, weight: weight)
    }

    /// Текст чата: от размера, выбранного человеком (`ChatTextSize`), со сдвигом
    /// для второстепенного (подписи −2, плашки −3), но не мельче 10.
    static func chat(_ size: CGFloat, _ offset: CGFloat = 0, weight: Font.Weight = .regular) -> Font {
        .system(size: max(AppFont.small.rawValue, size + offset), weight: weight)
    }
}

/// Размер текста в чате с ассистентом — выбирает человек (кнопки в шапке
/// чата). По умолчанию 14 — на ступень крупнее обычных 13: ответы читают,
/// а не пробегают; 15 оказалось великовато.
enum ChatTextSize {
    static let steps: [CGFloat] = [12, 13, 14, 15, 16, 17, 18, 20, 22, 24]
    static let standard: CGFloat = 14

    static func step(_ size: CGFloat, by delta: Int) -> CGFloat {
        let index = steps.firstIndex { $0 >= size } ?? steps.count - 1
        return steps[min(max(index + delta, 0), steps.count - 1)]
    }
}

/// Размер текста интерфейса. Плотность списка писем остаётся отдельной настройкой.
enum InterfaceTextSize: String, CaseIterable {
    case standard, large
    var title: String {
        switch self {
        case .standard: String(localized: "Обычный")
        case .large: String(localized: "Крупный")
        }
    }
    var extra: CGFloat { self == .large ? 2 : 0 }
}

private struct InterfaceTextSizeKey: EnvironmentKey {
    static let defaultValue = InterfaceTextSize.standard
}

extension EnvironmentValues {
    var interfaceTextSize: InterfaceTextSize {
        get { self[InterfaceTextSizeKey.self] }
        set { self[InterfaceTextSizeKey.self] = newValue }
    }
}

struct InterfaceTypography: ViewModifier {
    @AppStorage("interfaceTextSize") private var size: InterfaceTextSize = .standard
    @Environment(\.dynamicTypeSize) private var systemSize
    func body(content: Content) -> some View {
        content
            .environment(\.interfaceTextSize, size)
            .dynamicTypeSize(size == .large ? max(systemSize, .xLarge) : systemSize)
            .font(size == .large ? .system(size: 15) : nil)
    }
}

/// Смысловые цвета. Равны системным — тёмная тема и «Увеличить контраст»
/// работают сами; в коде видно не «оранжевый», а «внимание».
extension Palette {
    private static func readable(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    static let secondaryText = readable(NSColor(srgbRed: 0.34, green: 0.37, blue: 0.40, alpha: 1),
                                        NSColor(srgbRed: 0.73, green: 0.75, blue: 0.77, alpha: 1))
    static let controlBorder = readable(NSColor(srgbRed: 0.46, green: 0.46, blue: 0.48, alpha: 1),
                                        NSColor(srgbRed: 0.61, green: 0.62, blue: 0.65, alpha: 1))
    static let successText = readable(NSColor(srgbRed: 0.08, green: 0.43, blue: 0.19, alpha: 1),
                                      NSColor(srgbRed: 0.52, green: 0.87, blue: 0.64, alpha: 1))
    static let warningText = readable(NSColor(srgbRed: 0.52, green: 0.25, blue: 0, alpha: 1),
                                      NSColor(srgbRed: 1, green: 0.72, blue: 0.43, alpha: 1))
    static let dangerText = readable(NSColor(srgbRed: 0.66, green: 0.12, blue: 0.18, alpha: 1),
                                     NSColor(srgbRed: 1, green: 0.59, blue: 0.61, alpha: 1))
    /// Сделано, свободно, получилось.
    static let success = Color.green
    /// Предупреждение, ждёт действия, отложено.
    static let warning = Color.orange
    /// Удалить, отменено, пересекается.
    static let danger = Color.red
    /// Справка, занятость в планировщике.
    static let info = Color.blue
    /// Линия «сейчас» и сегодняшний день.
    static let now = Color.red
    /// Напоминания — свой цвет рядом с письмами (акцент) и встречами.
    static let reminder = Color.orange
    /// Мягкое внимание: плашка «картинки не загружены».
    static let notice = Color.yellow
}

/// Движение. Наведение — `HoverMotion.animation` (пружина без отскока).
/// С «Уменьшить движение» — короткое растворение вместо выезда.
enum Motion {
    /// При наведении сначала даём пройти мимо кнопки. Меню открывается,
    /// когда кнопка начинает возвращаться к исходному размеру.
    static let createDwell: Duration = .milliseconds(320)
    static let pressDuration = 0.13
    static var pressedScale: CGFloat { SystemLook.reduceMotion ? 1 : 0.9 }
    static var press: Animation { .easeOut(duration: pressDuration) }
    static let buttonSpring = Spring(duration: 0.30, bounce: 0.22)
    static var release: Animation { SystemLook.reduceMotion ? quick : .spring(buttonSpring) }
    static var menuOpen: Animation {
        SystemLook.reduceMotion ? quick : .spring(response: 0.26, dampingFraction: 0.57)
    }

    static func menuTransition(anchor: UnitPoint) -> AnyTransition {
        guard !SystemLook.reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.22, anchor: anchor).combined(with: .opacity),
            removal: .scale(scale: 0.8, anchor: anchor).combined(with: .opacity))
    }

    /// Широкая строка внутри редактора раскрывается с меньшей амплитудой,
    /// чтобы буквы не пролетали через всё окно.
    static func disclosure(anchor: UnitPoint) -> AnyTransition {
        guard !SystemLook.reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.9, anchor: anchor).combined(with: .opacity).animation(menuOpen),
            removal: .opacity.animation(quick))
    }

    static var panelTransition: AnyTransition {
        SystemLook.reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)
    }
    /// Короткое: появление и исчезновение мелочи.
    static var quick: Animation { SystemLook.reduceMotion ? .linear(duration: 0.1) : .easeOut(duration: 0.15) }
    /// Перестановка блоков: выезд панели, раскрытие раздела.
    static var move: Animation { SystemLook.reduceMotion ? .linear(duration: 0.1) : .spring(duration: 0.35, bounce: 0) }
    /// Ползунок выбора переезжает к новой кнопке — с лёгким отскоком, как
    /// стеклянная линза в системных панелях.
    static var slide: Animation { SystemLook.reduceMotion ? .linear(duration: 0.1) : .spring(duration: 0.4, bounce: 0.2) }
    /// Ползунок за курсором, пока его тянут: почти без запаздывания.
    static var follow: Animation { SystemLook.reduceMotion ? .linear(duration: 0.05) : .interactiveSpring(response: 0.18, dampingFraction: 0.86) }
}
