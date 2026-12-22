import SwiftUI
import TrudaybookCore

extension WorkspaceWidget {
    var title: String {
        switch self {
        case .counters: String(localized: "Фильтры")
        case .meeting: String(localized: "Ближайшая встреча")
        case .timeline: String(localized: "Таймлайн дня")
        case .reminders: String(localized: "Напоминания")
        case .mail: String(localized: "Список писем")
        case .calls: String(localized: "Пропущенные звонки")
        case .note: String(localized: "Заметка дня")
        }
    }
    var symbol: String {
        switch self {
        case .counters: "square.grid.2x2"
        case .meeting: "calendar.badge.clock"
        case .timeline: "calendar.day.timeline.left"
        case .reminders: "bell"
        case .mail: "envelope"
        case .calls: "phone.arrow.down.left"
        case .note: "note.text"
        }
    }
}

/// Галерея использует условные данные, чтобы выбор вида не зависел от почты и календаря.
struct WorkspaceWidgetGallery: View {
    let available: [WorkspaceWidget]
    let add: (WorkspaceWidget) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selection: WorkspaceWidget?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("Добавить виджет").font(.title2.weight(.semibold))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), spacing: Space.xl)], spacing: Space.xl) {
                    ForEach(available + WorkspaceWidget.allCases.filter { !available.contains($0) }) { widget in
                        Button { selection = widget } label: {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                WorkspaceWidgetPreview(widget: widget).frame(height: 126)
                                HStack {
                                    Text(widget.title).font(.headline).lineLimit(1)
                                    Spacer(minLength: 0)
                                    if !available.contains(widget) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.secondaryText) }
                                }
                            }
                            .padding(Space.lg)
                            .background(RoundedRectangle(cornerRadius: Radius.lg).fill(Fill.faint))
                            .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(selection == widget ? Color.accentColor : Fill.stroke, lineWidth: selection == widget ? 2 : 1))
                        }.buttonStyle(.plain)
                            .keyboardFocusRing()
                            .disabled(!available.contains(widget))
                            .accessibilityAddTraits(selection == widget ? .isSelected : [])
                    }
                }.padding(Space.xs)
            }
            HStack {
                Spacer()
                Button("Отмена") { dismiss() }
                Button("Добавить виджет") { if let selection { add(selection) } }
                    .buttonStyle(.borderedProminent).disabled(selection == nil)
            }
        }
        .padding(Space.page)
        .frame(width: 700, height: 540)
        .glassControls()
    }
}

struct WorkspaceWidgetPreview: View {
    let widget: WorkspaceWidget

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label(widget.title, systemImage: widget.symbol).font(.caption.weight(.semibold)).lineLimit(1)
            switch widget {
            case .counters:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: Space.xs) {
                    ForEach(0..<6) { index in
                        HStack {
                            Image(systemName: ["envelope", "person", "flag", "arrowshape.turn.up.left", "clock", "phone"][index]).foregroundStyle(Color.accentColor)
                            Spacer(minLength: 0)
                            Text("\([8, 12, 3, 5, 0, 2][index])").monospacedDigit()
                        }.font(.caption.weight(.medium)).padding(Space.xs).background(Fill.subtle, in: RoundedRectangle(cornerRadius: Radius.sm))
                    }
                }
            case .timeline:
                ForEach(0..<3) { hour in
                    HStack {
                        Text("\(10 + hour):00").font(.caption2).foregroundStyle(Palette.secondaryText)
                        RoundedRectangle(cornerRadius: Radius.xs).fill(hour == 1 ? Fill.faint : Fill.accentSoft).frame(height: 17)
                    }
                }
            case .meeting:
                Text("Согласование встречи").font(.callout.weight(.semibold)).lineLimit(2)
                Text(verbatim: "11:00–12:00").font(.caption).foregroundStyle(Palette.secondaryText)
                Label("Подключиться", systemImage: "video").font(.caption).frame(maxWidth: .infinity).padding(Space.xs).background(Fill.accentSoft, in: Capsule())
            case .reminders:
                previewRow(symbol: "circle", title: String(localized: "Подготовить отчёт"), detail: "11:00")
                previewRow(symbol: "circle", title: String(localized: "Позвонить"), detail: "15:00")
                previewRow(symbol: "checkmark.circle", title: String(localized: "Проверить почту"), detail: "09:00")
            case .mail:
                previewRow(symbol: "envelope", title: String(localized: "Согласование встречи"), detail: "09:41")
                previewRow(symbol: "envelope", title: String(localized: "Отчёт за неделю"), detail: "09:20")
                previewRow(symbol: "envelope", title: String(localized: "План работ"), detail: "08:54")
            case .calls:
                previewRow(symbol: "phone.arrow.down.left", title: String(localized: "Рабочий номер"), detail: "09:57")
                previewRow(symbol: "phone.arrow.down.left", title: String(localized: "Коллега"), detail: "08:23")
            case .note:
                Text("План на день").font(.caption.weight(.semibold))
                previewRow(symbol: "circle", title: String(localized: "Подготовить отчёт"), detail: "")
                previewRow(symbol: "circle", title: String(localized: "Проверить почту"), detail: "")
            }
            Spacer(minLength: 0)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.lg).fill(Fill.faint))
        .accessibilityHidden(true)
    }

    private func previewRow(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol).foregroundStyle(Color.accentColor)
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
            Text(detail).foregroundStyle(Palette.secondaryText).fixedSize()
        }.font(.caption2).padding(.vertical, Space.xs)
    }

}
