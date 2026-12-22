import SwiftUI
import TrudaybookCore

/// Неделя: дни колонками, часы сверху вниз. Что на
/// календаре — выбирается над ним: встречи и напоминания или письма.
/// У дня в шапке — погода и счётчик неразобранных писем.
struct WeekView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var pinchBase: Double?
    /// Час, при котором сутки ровно во всю высоту: мельче сетка кончилась бы
    /// раньше окна.
    @ViewState private var horizontalOffset: CGFloat = 0

    static let hoursWidth: CGFloat = 44
    static let inset: CGFloat = 8

    /// Час по вертикали — как у дня: масштаб общий и подбирается под высоту
    /// сетки (`AppModel.fitTimeline`), видно «Видно на шкале дня» часов.
    /// Раньше неделя брала треть масштаба и с запуска показывала почти сутки —
    /// мелко.
    private var hourHeight: Double { VerticalTimelineView.hourHeight(model.hourWidth) }

    var body: some View {
        let days = model.weekDays
        GeometryReader { geometry in
            let columnWidth = max((geometry.size.width - Self.hoursWidth - Self.inset * 2) / CGFloat(max(days.count, 1)), 150)
            let needed = Self.hoursWidth + Self.inset * 2 + columnWidth * CGFloat(days.count)
            VStack(spacing: 0) {
                WeekToolbar().padding(.horizontal, Self.inset + 4).padding(.top, Space.md)
                if needed > geometry.size.width + 1 {
                    ScrollViewReader { reader in
                        HStack(spacing: Space.xs) {
                            Button {
                                let index = max(0, Int(horizontalOffset / columnWidth) - 1)
                                if index == 0 { withAnimation(Motion.quick) { reader.scrollTo("weekStart", anchor: .leading) } }
                                else if days.indices.contains(index) { withAnimation(Motion.quick) { reader.scrollTo(days[index], anchor: .leading) } }
                            } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                            .disabled(horizontalOffset < 1)
                            .labelHelp(String(localized: "Показать предыдущие дни"))
                            Spacer()
                            Text("Прокрутите неделю вбок").font(.caption).foregroundStyle(Palette.secondaryText)
                            Spacer()
                            Button {
                                let index = min(days.count - 1, Int(horizontalOffset / columnWidth) + 1)
                                if days.indices.contains(index) { withAnimation(Motion.quick) { reader.scrollTo(days[index], anchor: .leading) } }
                            } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                            .disabled(horizontalOffset >= needed - geometry.size.width - 2)
                            .labelHelp(String(localized: "Показать следующие дни"))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, Space.lg)
                        ScrollView(.horizontal) {
                            weekContent(days: days, columnWidth: columnWidth).frame(width: needed)
                        }
                        .scrollIndicators(.visible)
                        .defaultScrollAnchor(.leading)
                        .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentOffset.x + $0.contentInsets.leading) } action: { _, offset in horizontalOffset = offset }
                        .clipped()
                    }
                } else {
                    weekContent(days: days, columnWidth: columnWidth).modifier(DaySwipe())
                        .onAppear { horizontalOffset = 0 }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .background(Panel())
        .clipped()
    }

    private func weekContent(days: [Date], columnWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: Self.inset + Self.hoursWidth, height: 1).id("weekStart")
                ForEach(days, id: \.self) { day in
                    WeekDayHeader(day: day).frame(width: columnWidth)
                        .modifier(AllDayDropTarget(day: day, occupied: true))
                        .id(day)
                }
            }
            .overlay(alignment: .leading) {
                if horizontalOffset > 0 {
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: Self.hoursWidth + Self.inset)
                        .offset(x: horizontalOffset)
                        .allowsHitTesting(false)
                }
            }
            .padding(.top, Space.sm)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            grid(days: days, columnWidth: columnWidth)
        }
    }

    private func grid(days: [Date], columnWidth: CGFloat) -> some View {
        let height = CGFloat(hourHeight * 24)
        let width = Self.hoursWidth + columnWidth * CGFloat(days.count)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    WeekHourGrid(hourHeight: hourHeight, width: width, columns: days.count, columnWidth: columnWidth)
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        Group {
                            switch model.weekMode {
                            case .events:
                                WeekDayColumn(day: day, hourHeight: hourHeight, width: columnWidth - 4)
                            case .mail:
                                DayMailColumn(items: model.mailItems(on: day),
                                              scale: TimelineScale(dayStart: day, hourWidth: hourHeight),
                                              width: columnWidth - 4)
                            }
                        }
                        .frame(width: columnWidth - 4, height: height, alignment: .topLeading)
                        .offset(x: Self.hoursWidth + CGFloat(index) * columnWidth + 2)
                    }
                    if let index = days.firstIndex(where: { model.calendar.isDate($0, inSameDayAs: model.now) }) {
                        let scale = TimelineScale(dayStart: days[index], hourWidth: hourHeight)
                        Rectangle()
                            .fill(Palette.now)
                            .frame(width: columnWidth, height: 2)
                            .offset(x: Self.hoursWidth + CGFloat(index) * columnWidth, y: CGFloat(scale.x(for: model.now)) - 1)
                            .allowsHitTesting(false)
                    }
                    if horizontalOffset > 0 {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour))
                                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                                    .frame(width: Self.hoursWidth, height: CGFloat(hourHeight), alignment: .topLeading)
                            }
                        }
                        .background(Color(nsColor: .windowBackgroundColor))
                        .offset(x: horizontalOffset)
                        .allowsHitTesting(false)
                    }
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { hour in
                            Color.clear.frame(width: 1, height: CGFloat(hourHeight)).id("whour-\(hour)")
                        }
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .padding(.vertical, Space.md)
                .padding(.horizontal, Self.inset)
            }
            .onGeometryChange(for: CGFloat.self) { ($0.size.height / 8).rounded() * 8 } action: { visible in
                model.updateTimelineViewport(height: Double(visible - Space.md * 2))
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let base = pinchBase ?? model.hourWidth
                        pinchBase = base
                        model.setHourWidth(base * value.magnification)
                    }
                    .onEnded { _ in pinchBase = nil }
            )
            .task(id: ScrollTarget(day: days.first, request: model.nowScrollRequest)) {
                try? await Task.sleep(for: .milliseconds(80))
                // С начала рабочего дня; вечером — так, чтобы «сейчас» было видно.
                let nowHour = model.calendar.component(.hour, from: model.now)
                let start = model.workHours.lowerBound
                let hour = model.showsToday ? max(min(start, nowHour - 1), nowHour - 5, 0) : start
                proxy.scrollTo("whour-\(hour)", anchor: .top)
            }
        }
    }
}

/// Шапка дня: день недели и число (сегодня — кружком), события на весь
/// день и счётчик неразобранных писем. Щелчок выбирает день, двойной —
/// открывает его целиком.
private struct WeekDayHeader: View {
    @EnvironmentObject private var model: AppModel
    let day: Date
    var trailingInset: CGFloat = 0
    @ViewState private var showsMail = false

    private static let weekday: DateFormatter = {
        AppLanguage.formatter(ru: "EE", template: "EE")
    }()

    var body: some View {
        let calendar = model.calendar
        let today = calendar.isDate(day, inSameDayAs: model.now)
        let selected = calendar.isDate(day, inSameDayAs: model.day)
        let mail = model.unresolvedMail(on: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        // Многодневное — в шапке каждого своего дня, а не только первого.
        let allDay = model.weekItems.filter { $0.isAllDayBand && $0.overlaps(from: day, to: dayEnd) }

        VStack(alignment: .leading, spacing: Space.xxs) {
            // Узкой колонке — по шагу: без температуры, счётчик писем
            // потеснее, без дня недели. Погода у даты уходит последней.
            ViewThatFits(in: .horizontal) {
                row(today: today, weekday: true, weather: .full, mail: mail, tightMail: false)
                row(today: today, weekday: true, weather: .full, mail: mail, tightMail: true)
                row(today: today, weekday: true, weather: .symbol, mail: mail, tightMail: true)
                row(today: today, weekday: false, weather: .symbol, mail: mail, tightMail: true)
                row(today: today, weekday: false, weather: .none, mail: mail, tightMail: true)
            }
            .popover(isPresented: $showsMail, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text("Не разобрано · \(Format.dayTitle(day))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.secondaryText)
                                .padding(.horizontal, Space.md)
                                .padding(.bottom, Space.xs)
                            ScrollView {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    ForEach(mail) { item in
                                        ItemRow(item: item) { showsMail = false }
                                    }
                                }
                            }
                            .frame(maxHeight: 420)
                        }
                        .padding(Space.md)
                        .frame(width: 380)
            }
            // На весь день — не больше двух строк, остальное числом.
            ForEach(allDay.prefix(2)) { item in
                HStack(spacing: Space.xs) {
                    if item.kind == .reminder {
                        ReminderCheckbox(item: item, size: 10)
                    }
                    Text(item.title).lineLimit(1)
                }
                .font(.app(.small, weight: .medium))
                .padding(.horizontal, Space.xs)
                .padding(.vertical, Space.hairline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.xs).fill(item.swiftUIColor.opacity(Alpha.tint)))
                .opacity(model.status(of: item).isDone ? 0.5 : 1)
                .timelineItem(item, model: model)
            }
            if allDay.count > 2 {
                Text("ещё \(allDay.count - 2)").font(.app(.small)).foregroundStyle(Palette.secondaryText)
            }
        }
        .padding(.leading, Space.xs)
        .padding(.trailing, Space.xs + trailingInset)
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.sm).fill(selected ? Fill.accentSoft : .clear))
        .padding(.horizontal, Space.xxs)
        .padding(.bottom, Space.xs)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.openDay(day) }
        .onTapGesture { model.show(day: day) }
        .actsAsRow(String(localized: "Показать день")) { model.show(day: day) }
        .help("\(Format.dayTitle(day)) — двойной щелчок откроет день целиком")
    }

    private func row(today: Bool, weekday: Bool, weather: WeatherChip.Style, mail: [TimelineItem],
                     tightMail: Bool) -> some View {
        let calendar = model.calendar
        return HStack(spacing: Space.xs) {
            if weekday {
                Text(Self.weekday.string(from: day).capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(calendar.isDateInWeekend(day) ? .secondary : .primary)
                    .fixedSize()
            }
            Text("\(calendar.component(.day, from: day))")
                .font(.callout.weight(today ? .bold : .medium).monospacedDigit())
                .foregroundStyle(today ? Color.white : .primary)
                .padding(.horizontal, today ? 6 : 0)
                .background(Capsule().fill(today ? Palette.now : .clear))
                .fixedSize()
            if weather != .none { WeatherChip(day: day, style: weather) }
            Spacer(minLength: 2)
            if !mail.isEmpty {
                Button { showsMail = true } label: {
                    Tag(text: "\(mail.count)", symbol: "envelope", tint: Palette.warning, style: .badge,
                        size: tightMail ? .compact : .regular)
                }
                .buttonStyle(.plain)
                .help("Неразобранных писем: \(mail.count) — показать")
            }
        }
    }
}

/// Колонка дня: встречи и напоминания по вертикальной шкале.
private struct WeekDayColumn: View {
    @EnvironmentObject private var model: AppModel
    let day: Date
    let hourHeight: Double
    let width: CGFloat

    var body: some View {
        let calendar = model.calendar
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        let items = model.weekItems.filter { $0.overlaps(from: day, to: dayEnd) }
        DayEventColumn(items: items, scale: TimelineScale(dayStart: day, hourWidth: hourHeight), width: width)
    }
}

/// Линии часов и границы дней; нерабочие часы и выходные — чуть темнее.
private struct WeekHourGrid: View {
    @EnvironmentObject private var model: AppModel
    let hourHeight: Double
    let width: CGFloat
    let columns: Int
    let columnWidth: CGFloat

    var body: some View {
        let days = model.weekDays
        let work = model.workHours
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                let hour = CGFloat(hourHeight)
                let left = WeekView.hoursWidth
                let shade = Fill.faint
                let start = CGFloat(work.lowerBound), end = CGFloat(work.upperBound)
                context.fill(Path(CGRect(x: left, y: 0, width: size.width - left, height: hour * start)), with: .color(shade))
                context.fill(Path(CGRect(x: left, y: hour * end, width: size.width - left, height: size.height - hour * end)),
                             with: .color(shade))
                for (index, day) in days.enumerated() where model.calendar.isDateInWeekend(day) {
                    context.fill(Path(CGRect(x: left + CGFloat(index) * columnWidth, y: 0, width: columnWidth, height: size.height)),
                                 with: .color(shade))
                }
                for index in 0...24 {
                    var path = Path()
                    path.move(to: CGPoint(x: left - 4, y: CGFloat(index) * hour))
                    path.addLine(to: CGPoint(x: size.width, y: CGFloat(index) * hour))
                    context.stroke(path, with: .color(Fill.hover), lineWidth: 1)
                }
                for index in 0...columns {
                    var path = Path()
                    let x = left + CGFloat(index) * columnWidth
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(Fill.hover), lineWidth: 1)
                }
            }
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize()
                    .offset(x: 2, y: CGFloat(Double(hour) * hourHeight) - 7)
            }
        }
        .frame(width: width, height: CGFloat(hourHeight * 24), alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Над календарём недели: что показывать и сколько дней.
private struct WeekToolbar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: Space.lg) {
            CapsulePicker("", selection: $model.weekMode, values: AppModel.WeekMode.allCases) { mode in
                Label(mode.title, systemImage: mode.symbol)
            }
            .fixedSize()
            .help("Что показывать на календаре недели")
            Spacer()
            CapsulePicker("", selection: $model.workWeekOnly, values: [true, false]) { value in
                switch value {
                case true: Text("5 дней")
                case false: Text("7 дней")
                }
            }
            .fixedSize()
            .help("Рабочая неделя или полная")
        }
        .controlSize(.small)
    }
}

/// Погода дня значком и температурой — рядом с датой.
struct WeatherChip: View {
    @EnvironmentObject private var model: AppModel
    let day: Date
    /// Дневной вид — максимум и минимум; шапка недели — максимум или
    /// один значок, смотря сколько места.
    enum Style { case wide, full, symbol, none }
    var style: Style = .wide

    var body: some View {
        if let weather = model.weather(on: day), style != .none {
            HStack(spacing: Space.xxs) {
                WeatherSymbol(code: weather.code)
                if style == .wide {
                    Text("\(WeekWeather.degrees(weather.max)) / \(WeekWeather.degrees(weather.min))").monospacedDigit()
                } else if style == .full {
                    Text(WeekWeather.degrees(weather.max)).monospacedDigit()
                }
            }
            .font(.app(style == .wide ? .text : .label, weight: .medium))
            .foregroundStyle(Palette.secondaryText)
            .fixedSize()
            .help(Self.help(weather, place: model.weekWeather?.place))
        }
    }

    static func help(_ weather: WeekWeather.Day, place: String?) -> String {
        var text = "\(WeekWeather.title(weather.code)), \(WeekWeather.degrees(weather.max)) / \(WeekWeather.degrees(weather.min))"
        if weather.precipitation >= 20 { text += " · " + String(localized: "осадки \(weather.precipitation)%") }
        if let place, !place.isEmpty { text += "\n" + place }
        return text + "\n" + String(localized: "Прогноз — от Trunook")
    }
}

/// Погода по часам колонкой: значок и температура, синева — вероятность
/// осадков. Колонка справа у дня; у недели и месяца погода — по дням, в шапке.
struct HourlyWeatherColumn: View {
    @EnvironmentObject private var model: AppModel
    let day: Date
    let hourHeight: Double
    let width: CGFloat

    var body: some View {
        let hours = model.weatherHours(on: day)
        let scale = TimelineScale(dayStart: day, hourWidth: hourHeight)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(hours, id: \.time) { hour in
                let hourOfDay = model.calendar.component(.hour, from: hour.time)
                let night = hourOfDay < 7 || hourOfDay >= 21
                HStack(spacing: Space.xs) {
                    WeatherSymbol(code: hour.code, night: night)
                    Text(WeekWeather.degrees(hour.temperature)).monospacedDigit()
                    Spacer(minLength: 0)
                    if hour.precipitation >= 30, width > 90 {
                        Text("\(hour.precipitation)%")
                            .font(.app(.small).monospacedDigit())
                            .foregroundStyle(Palette.info)
                    }
                }
                .font(.system(size: min(11, max(8, CGFloat(hourHeight) * 0.4)), weight: .medium))
                .padding(.horizontal, Space.xs)
                .frame(width: width, height: CGFloat(hourHeight) - 1, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.xs)
                    .fill(Palette.info.opacity(Double(hour.precipitation) / 100 * 0.35)))
                .offset(y: CGFloat(scale.x(for: hour.time)))
                .help("\(Format.time(hour.time)) · \(WeekWeather.title(hour.code)), \(WeekWeather.degrees(hour.temperature))"
                      + (hour.precipitation >= 20 ? " · " + String(localized: "осадки \(hour.precipitation)%") : ""))
            }
            if hours.isEmpty {
                Text("Нет прогноза")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: width)
                    .offset(y: CGFloat(hourHeight) * 9)
            }
        }
    }
}

/// Значок погоды своим цветом. Цветная отрисовка SF Symbols красит облако
/// белым, и на светлом фоне пасмурный день выглядел пустым.
struct WeatherSymbol: View {
    let code: Int
    var night = false

    var body: some View {
        Image(systemName: WeekWeather.symbol(code, night: night))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Self.color(code, night: night))
    }

    static func color(_ code: Int, night: Bool) -> Color {
        switch code {
        case 0, 1, 2: return night ? .indigo : .orange
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82: return .blue
        case 71, 73, 75, 77, 85, 86: return .cyan
        case 95, 96, 99: return .purple
        default: return .gray
        }
    }
}

