import AppKit
import SwiftUI

/// Общие поверхности приложения. В основном окне используется единый фон,
/// отдельные окна получают нейтральную поверхность без тени. На цветном
/// фоне сохраняется читаемая подложка. Капсулы управления остаются лёгкими.
struct GlassPanelBackground: View {
    var cornerRadius: CGFloat = Panel.radius
    /// Заливка на цветном фоне.
    var fallback: Color = Color(nsColor: .controlBackgroundColor)
    @Environment(\.auroraTheme) private var aurora

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(aurora ? fallback.opacity(0.82) : Color(nsColor: .windowBackgroundColor))
    }
}

/// Кнопка внутри полосы управления: только подсветка под курсором
/// и, когда на неё тащат письмо, цвет акцента.
struct GlassButtonSurface: ViewModifier {
    var hovered: Bool
    var targeted = false

    func body(content: Content) -> some View {
        content
            .background(Capsule().fill(targeted ? Fill.accent : hovered ? Fill.hover : .clear))
            .overlay {
                if targeted { Capsule().strokeBorder(Color.accentColor, lineWidth: 2) }
            }
    }
}

/// Высота стеклянных капсул панели действий — у всех одна.
enum GlassBar {
    static let height: CGFloat = 40
    static let inset: CGFloat = Space.xs
    static let itemHeight: CGFloat = ControlMetrics.groupItem
    static func inset(for height: CGFloat) -> CGFloat { height < Self.height ? Space.xxs : inset }
}

extension View {
    /// Прозрачность меняется у материала, значки и надписи остаются чёткими.
    @ViewBuilder
    func controlGlass<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        if #available(macOS 26, *), !SystemLook.reduceTransparency {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            background {
                if let tint {
                    shape.fill(tint)
                } else {
                    if SystemLook.reduceTransparency {
                        shape.fill(Color(nsColor: .windowBackgroundColor))
                    } else {
                        shape.fill(.regularMaterial)
                    }
                    shape.strokeBorder(Fill.stroke)
                }
            }
        }
    }

    /// Соседние капсулы используют один образец фона, зазоры между ними остаются.
    @ViewBuilder
    func controlGlassGroup() -> some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: Space.xxs) { self }
        } else {
            self
        }
    }

    /// Надпись на стеклянной капсуле — как строка состояния почты в панели действий.
    @ViewBuilder
    func glassCapsule() -> some View {
        padding(.horizontal, Space.xl).frame(height: GlassBar.height)
            .controlGlass(in: Capsule())
    }

    /// Ряд связанных кнопок на одной стеклянной капсуле — как группа
    /// в панели инструментов macOS 26. Кнопки внутри — `GlassButtonSurface`.
    @ViewBuilder
    func glassBar(height: CGFloat = GlassBar.height) -> some View {
        let inset = GlassBar.inset(for: height)
        padding(.horizontal, inset).frame(height: height)
            .controlGlass(in: Capsule())
    }
}

/// Поверхность полей внутри стеклянных карточек. Одно стекло служит фоном
/// всей формы, поэтому ввод получает лёгкую заливку и обводку.
struct GlassFieldSurface: ViewModifier {
    var multiline = false
    var whitePaper = false
    @ViewState private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: multiline ? Radius.lg : Radius.md, style: .continuous)
        content
            .background(shape.fill(whitePaper ? Color.white : hovered && isEnabled ? Fill.subtle : Fill.faint))
            .overlay {
                shape.strokeBorder(whitePaper ? Color.black.opacity(Alpha.tint) : multiline ? Fill.stroke : Palette.controlBorder)
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
    }
}

/// Одинаковый поиск в списках: значок, поле, быстрый сброс и системный фокус.
struct ListSearchField: View {
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    var prompt: LocalizedStringKey = "Поиск"
    var submit: () -> Void = {}

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondaryText)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused(focus)
                .onSubmit(submit)
            if !text.isEmpty {
                Button {
                    text = ""
                    focus.wrappedValue = true
                } label: { Image(systemName: "xmark.circle.fill") }
                    .labelHelp(String(localized: "Очистить поиск"))
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .frame(minHeight: ControlMetrics.fieldHeight)
        .glassFieldSurface()
    }
}

/// Системный редактор сохраняет фокус, выделение, ввод с клавиатуры и пароли.
struct GlassTextFieldStyle: TextFieldStyle {
    var multiline = false

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .frame(minHeight: ControlMetrics.fieldHeight)
            .glassFieldSurface(multiline: multiline)
    }
}

/// Отметка с той же мягкой акцентной заливкой, что у выбранного режима.
struct GlassCheckmark: View {
    let selected: Bool
    var mixed = false
    var size: CGFloat = Space.xxl
    var tint: Color = .accentColor
    var unselectedTint: Color?

    var body: some View {
        let active = selected || mixed
        let shape = RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
        shape
            .fill(active ? tint.opacity(Alpha.tint) : Fill.subtle)
            .overlay(shape.strokeBorder(active ? tint : unselectedTint ?? Palette.controlBorder))
            .overlay {
                if active {
                    Image(systemName: mixed ? "minus" : "checkmark")
                        .font(.system(size: size * 0.65, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct GlassCheckboxStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.labelsVisibility) private var labelsVisibility

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.sm) {
            Button { configuration.isOn = configuration.isMixed || !configuration.isOn } label: {
                GlassCheckmark(selected: configuration.isOn, mixed: configuration.isMixed)
                    .frame(minWidth: ControlMetrics.fieldHeight, minHeight: ControlMetrics.fieldHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(configuration).toggleStyle(.checkbox)
            }
            if labelsVisibility != .hidden {
                configuration.label
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isEnabled { configuration.isOn = configuration.isMixed || !configuration.isOn }
                    }
            }
        }
        .opacity(isEnabled ? 1 : Alpha.disabled)
    }
}

/// Переключатель остаётся узнаваемым: подложка и бегунок в форме капсулы.
struct GlassSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.labelsVisibility) private var labelsVisibility

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn = configuration.isMixed || !configuration.isOn } label: {
            HStack(spacing: Space.md) {
                if labelsVisibility != .hidden { configuration.label }
                Capsule()
                    .fill(configuration.isOn ? Fill.accentSoft : Fill.subtle)
                    .overlay(Capsule().strokeBorder(configuration.isOn ? Fill.accentStrong : Fill.stroke))
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
                            .frame(width: Space.xxl, height: Space.xxl)
                            .padding(Space.xxs)
                    }
                    .frame(width: Space.page + Space.xl, height: Space.section)
                    .animation(Motion.slide, value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : Alpha.disabled)
        .accessibilityRepresentation {
            Toggle(configuration).toggleStyle(.switch)
        }
    }
}

extension View {
    /// Общая поверхность для составных поисковых полей и редакторов текста.
    func glassFieldSurface(multiline: Bool = false, whitePaper: Bool = false) -> some View {
        modifier(GlassFieldSurface(multiline: multiline, whitePaper: whitePaper))
    }

    /// Меню выбора значения в форме использует тот же вид, что и поле ввода.
    func glassMenuField() -> some View {
        menuStyle(.borderlessButton)
            .buttonStyle(.borderless)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, Space.xxs)
            .frame(minHeight: ControlMetrics.fieldHeight)
            .glassFieldSurface()
    }

    /// Стили наследуются во всех SwiftUI-окнах, в том числе в дочерних листах.
    /// Выпадающие списки используют системное меню с цветными значками,
    /// группами, поиском по клавиатуре и нативным видом выбранного пункта.
    func glassControls() -> some View {
        modifier(InterfaceTypography())
            .buttonBorderShape(.capsule)
            .textFieldStyle(GlassTextFieldStyle())
            .pickerStyle(.menu)
            .menuStyle(.button)
    }
}

/// Выпадающий список использует системный Picker, поэтому длинные списки,
/// секции, цветные значки и выбор с клавиатуры остаются частью меню macOS.
struct GlassPicker<Selection: Hashable, Content: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Selection
    @ViewBuilder let content: () -> Content
    @Environment(\.labelsVisibility) private var labelsVisibility

    init(_ title: LocalizedStringKey, selection: Binding<Selection>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self._selection = selection
        self.content = content
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            if labelsVisibility != .hidden && title != "" { Text(title) }
            Picker(title, selection: $selection, content: content)
                .labelsHidden()
                .pickerStyle(.menu)
                .glassMenuField()
        }
    }
}

/// Дата и время редактируются нативным NSDatePicker. Собственная подложка
/// нужна, чтобы убрать непрозрачную рамку системного поля на стекле.
struct GlassDatePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: Date
    let minimum: Date?
    let displayedComponents: DatePickerComponents
    let stepper: Bool
    @Environment(\.labelsVisibility) private var labelsVisibility

    init(_ title: LocalizedStringKey, selection: Binding<Date>, in range: PartialRangeFrom<Date>? = nil,
         displayedComponents: DatePickerComponents = [.date, .hourAndMinute], stepper: Bool = true) {
        self.title = title
        self._selection = selection
        self.minimum = range?.lowerBound
        self.displayedComponents = displayedComponents
        self.stepper = stepper
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            if labelsVisibility != .hidden && title != "" { Text(title) }
            NativeDateField(selection: $selection, minimum: minimum, components: displayedComponents, stepper: stepper)
                .fixedSize()
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.xxs)
                .frame(minHeight: ControlMetrics.fieldHeight)
                .glassFieldSurface()
                .accessibilityLabel(accessibleTitle)
        }
    }

    private var accessibleTitle: Text {
        if title != "" { return Text(title) }
        if displayedComponents == .date { return Text("Дата") }
        if displayedComponents == .hourAndMinute { return Text("Время") }
        return Text("Дата и время")
    }
}

private struct NativeDateField: NSViewRepresentable {
    @Binding var selection: Date
    let minimum: Date?
    let components: DatePickerComponents
    let stepper: Bool
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    final class Coordinator: NSObject {
        var selection: Binding<Date>
        init(selection: Binding<Date>) { self.selection = selection }

        @objc func changed(_ picker: NSDatePicker) {
            selection.wrappedValue = picker.dateValue
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerMode = .single
        picker.isBordered = false
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.backgroundColor = .clear
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.isContinuous = true
        configure(picker)
        picker.dateValue = selection
        picker.sizeToFit()
        return picker
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView picker: NSDatePicker, context: Context) -> CGSize? {
        let size = picker.fittingSize
        return CGSize(width: ceil(size.width) + Space.xxs, height: ceil(size.height) + Space.xxs)
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.selection = $selection
        configure(picker)
        if picker.dateValue != selection { picker.dateValue = selection }
    }

    private func configure(_ picker: NSDatePicker) {
        var elements: NSDatePicker.ElementFlags = []
        if components.contains(.date) { elements.insert(.yearMonthDay) }
        if components.contains(.hourAndMinute) { elements.insert(.hourMinute) }
        if picker.datePickerElements != elements { picker.datePickerElements = elements }
        let style: NSDatePicker.Style = stepper ? .textFieldAndStepper : .textField
        if picker.datePickerStyle != style { picker.datePickerStyle = style }
        if picker.locale != locale { picker.locale = locale }
        if picker.calendar != calendar { picker.calendar = calendar }
        if picker.timeZone != timeZone { picker.timeZone = timeZone }
        if picker.minDate != minimum { picker.minDate = minimum }
        if picker.isEnabled != isEnabled { picker.isEnabled = isEnabled }
        let size: NSControl.ControlSize
        switch controlSize {
        case .mini: size = .mini
        case .small: size = .small
        case .large, .extraLarge: size = .large
        default: size = .regular
        }
        if picker.controlSize != size { picker.controlSize = size }
        let calendarOverlay = components.contains(.date)
        if picker.presentsCalendarOverlay != calendarOverlay { picker.presentsCalendarOverlay = calendarOverlay }
        if picker.isBordered { picker.isBordered = false }
        if picker.isBezeled { picker.isBezeled = false }
        if picker.drawsBackground { picker.drawsBackground = false }
    }
}
