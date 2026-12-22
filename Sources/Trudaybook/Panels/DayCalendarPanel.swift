import SwiftUI
import TrudaybookCore

/// Правая панель «Календарь дня»: встречи и напоминания дня на шкале часов —
/// видна из любого раздела, чтобы день был под рукой и на вкладке почты.
/// День свой (`dayCalendarDay`), листается стрелками шапки, «Сегодня»
/// возвращает на текущий. Шкала — общие с таймлайном сетка, колонка встреч
/// и линия «сейчас»: удержание на пустом месте и броски работают и здесь,
/// на день панели.
struct DayCalendarPanel: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var items: [TimelineItem] = []
    @ViewState private var scrollRequest = 0
    var embedded = false

    /// Ключ перезагрузки: сменился день или данные календаря.
    private struct LoadKey: Equatable {
        let day: Date
        let revision: Int
    }

    private var isToday: Bool { model.calendar.isDate(model.dayCalendarDay, inSameDayAs: model.now) }

    var body: some View {
        VStack(spacing: 0) {
            header
            allDayRow
            Divider()
            GeometryReader { geometry in
                let usual = VerticalTimelineView.hourHeight(model.hourWidth)
                let hourHeight = embedded ? max(36, min(usual, Double(geometry.size.height) / 3)) : usual
                let scale = TimelineScale(dayStart: model.dayCalendarDay, hourWidth: hourHeight)
                content(scale, width: geometry.size.width)
            }
        }
        .task(id: LoadKey(day: model.dayCalendarDay, revision: model.calendarRevision)) {
            let loaded = await model.dayCalendarItems(on: model.dayCalendarDay)
            guard !Task.isCancelled else { return }
            items = loaded
            model.registerDayCalendarItems(loaded)
        }
    }

    /// Стрелки дней и дата; «Сегодня» — только когда ушли с него, закрытие.
    private var header: some View {
        HStack(spacing: Space.sm) {
            Button { model.shiftDayCalendar(-1) } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .labelHelp(String(localized: "Предыдущий день"))
            Button { model.shiftDayCalendar(1) } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .labelHelp(String(localized: "Следующий день"))
            Text(Format.dayTitle(model.dayCalendarDay))
                .font(.app(.body, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: Space.sm)
            if embedded || !isToday {
                Button { if !isToday { model.showDayCalendarToday() }; scrollRequest += 1 } label: {
                    Group {
                        if isToday {
                            Text("Сейчас")
                        } else {
                            Text("Сегодня")
                        }
                    }
                        .font(.app(.label, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, Space.sm)
                        .frame(height: 24)
                        .background(Capsule().fill(Fill.accentFaint))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .labelHelp(isToday ? String(localized: "Сейчас") : String(localized: "Вернуться на сегодняшний день"))
            }
            if !embedded {
            Button { withAnimation(Motion.move) { model.dayCalendarOpen = false } } label: {
                Image(systemName: "xmark")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .labelHelp(String(localized: "Закрыть календарь дня"))
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    /// Полоса событий на весь день — как над таймлайном: сюда же бросают,
    /// чтобы сделать встречу на весь день панели.
    private var allDayRow: some View {
        let whole = items.filter(\.isAllDayBand).sorted { $0.title < $1.title }
        return HStack(spacing: Space.sm) {
            ForEach(whole) { item in
                AllDayChip(item: item)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: VerticalTimelineView.allDayHeight)
        .clipped()
        .contentShape(Rectangle())
        .modifier(AllDayDropTarget(day: model.dayCalendarDay, occupied: !whole.isEmpty))
        .padding(.leading, VerticalTimelineView.inset + VerticalTimelineView.hoursWidth)
        .padding(.bottom, Space.xs)
    }

    /// Шкала часов и встречи — общие виды таймлайна, колонка одна: писем
    /// в панели нет. Масштаб общий с таймлайном (`hourWidth`).
    private func content(_ scale: TimelineScale, width: CGFloat) -> some View {
        let height = CGFloat(scale.totalWidth)
        let eventX = VerticalTimelineView.hoursWidth + VerticalTimelineView.columnGap
        let eventWidth = max(width - VerticalTimelineView.inset * 2 - eventX - VerticalTimelineView.columnGap, 90)
        let day = model.dayCalendarDay
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    VerticalHourGrid(scale: scale, width: width - VerticalTimelineView.inset * 2)
                    DayEventColumn(items: items, scale: scale, width: eventWidth)
                        .frame(width: eventWidth, height: height, alignment: .topLeading)
                        .offset(x: eventX)
                    if isToday {
                        VerticalNowLine(y: scale.x(for: model.now), time: model.now,
                                        from: eventX - VerticalTimelineView.columnGap, to: width - VerticalTimelineView.inset * 2)
                    }
                    // Якоря для прокрутки к нужному часу.
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { hour in
                            Color.clear.frame(width: 1, height: CGFloat(scale.hourWidth)).id("dchour-\(hour)")
                        }
                    }
                }
                .frame(width: width - VerticalTimelineView.inset * 2, height: height, alignment: .topLeading)
                .padding(.vertical, Space.xl)
                .padding(.horizontal, VerticalTimelineView.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // У сегодняшнего дня — к часу «сейчас», у остальных — к началу
            // рабочего дня: туда и смотрят в первую очередь.
            .onChange(of: scrollRequest) {
                let hour = model.calendar.component(.hour, from: model.now)
                withAnimation(Motion.quick) { proxy.scrollTo("dchour-\(hour)", anchor: .top) }
            }
            .task(id: day) {
                try? await Task.sleep(for: .milliseconds(80))
                let hour = isToday ? max(model.calendar.component(.hour, from: model.now) - (embedded ? 0 : 1), 0) : model.workHours.lowerBound
                proxy.scrollTo("dchour-\(hour)", anchor: .top)
            }
        }
    }
}
