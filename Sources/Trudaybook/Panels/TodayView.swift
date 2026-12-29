import SwiftUI
import TrudaybookCore

/// Главная — очередь действий из штатных разделов. Подробности и редакторы
/// открываются здесь же, а очередь возвращается после закрытия панели.
struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService
    @ViewState private var expandedGroups: Set<TodayQueue.Group> = []
    private static let columnWidth: CGFloat = 850

    private struct AgendaKey: Equatable {
        let day: Date
        let revision: Int
    }

    var body: some View {
        // Размер окна меняет только число видимых дел, сама очередь та же.
        let entries = model.todayQueue(phone: phone)
        VStack(spacing: MainView.gap) {
            HStack(spacing: Space.lg) {
                HomeScreenSwitcher()
                Spacer(minLength: Space.xs)
                MailStatus().glassCapsule()
                CreateButton().tourSpot(.create)
            }
            .controlGlassGroup()
            .padding(.leading, MainView.barLeading + Space.sm)
            .padding(.trailing, Space.sm)
            .frame(height: MainView.barHeight)
            .background(Color.clear.windowDragArea())
            .zIndex(2)
            GeometryReader { area in
                let compact = area.size.width < 1020
                let panelOpen = model.assistantOpen || model.phoneOpen || model.dayCalendarOpen || model.inspectorHasContent
                let queueVisible = !compact || !panelOpen
                let panelWidth = compact ? area.size.width : max(420, area.size.width * 0.48)
                let leftWidth = compact || !panelOpen ? area.size.width : area.size.width - panelWidth - MainView.gap
                ZStack(alignment: .trailing) {
                    VStack(spacing: 0) {
                        queue(entries, limit: area.size.height < 720 ? 3 : 4)
                            .disabled(model.draft != nil)
                        if queueVisible, model.draft == nil, !model.options.tour {
                            TodayGuideView(hasPhone: phone.account.isComplete)
                                .id(model.calendar.startOfDay(for: model.now))
                                .frame(maxWidth: Self.columnWidth)
                        }
                    }
                    .frame(width: leftWidth)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(queueVisible ? 1 : 0)
                    .allowsHitTesting(queueVisible)
                    .accessibilityHidden(!queueVisible)
                    if panelOpen {
                        detail.frame(width: panelWidth)
                            .frame(maxHeight: .infinity)
                            .background(Panel())
                            .tourSpot(.inspector)
                    }
                }
            }
        }
        .padding(MainView.gap)
        .task(id: AgendaKey(day: model.calendar.startOfDay(for: model.now), revision: model.calendarRevision)) {
            await model.loadTodayAgenda()
        }
    }

    private func queue(_ entries: [TodayQueue.Entry], limit: Int) -> some View {
        let calendarReady = model.todayAgendaDate.map { model.calendar.isDate($0, inSameDayAs: model.now) } ?? false
        let loading = !calendarReady || model.isAwaitingFirstMail || model.checkingCancellations || model.todayHistoryLoading
        let incomplete = loading || model.accessProblem != nil || model.mailStatus?.error != nil || model.todayHistoryError
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                HStack {
                    Text(Format.dayTitle(model.now)).font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.sm)
                    Button {
                        model.showDayCalendarToday()
                        model.assistantOpen = false
                        model.phoneOpen = false
                        model.dayCalendarOpen = true
                    } label: { Label("Календарь дня", systemImage: "calendar") }
                }
                if let problem = model.accessProblem { InlineNotice(problem) }
                if model.mailStatus?.error != nil || model.todayHistoryError {
                    HStack {
                        InlineNotice(String(localized: "Почта обновилась не полностью"))
                        Spacer(minLength: Space.xs)
                        Button("Обновить") { model.refreshMail() }
                    }
                }
                if !model.recoverableDrafts.isEmpty {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text("Черновики требуют внимания").font(.headline)
                        ForEach(model.recoverableDrafts) { record in
                            HStack {
                                Image(systemName: "doc.badge.clock").foregroundStyle(Palette.warningText)
                                Text(record.mail.subject.isEmpty ? String(localized: "Письмо без темы") : record.mail.subject).lineLimit(2)
                                Spacer()
                                Button("Восстановить") { model.recoverDraft(record) }
                            }.padding(.vertical, Space.xs)
                        }
                    }
                }
                if entries.isEmpty {
                    EmptyState(symbol: incomplete ? "clock" : "checkmark.circle",
                               text: loading ? String(localized: "Проверяем дела…") : incomplete ? String(localized: "Данные пока неполные") : String(localized: "На сегодня нет дел, требующих внимания"),
                               tint: incomplete ? .secondary : Palette.success,
                               loading: loading, large: true)
                        .frame(minHeight: 180)
                } else {
                    ForEach(TodayQueue.Group.allCases, id: \.self) { group in
                        let rows = entries.filter { $0.group == group }
                        if !rows.isEmpty { groupView(group, entries: rows, limit: limit) }
                    }
                    if loading {
                        HStack(spacing: Space.sm) { ProgressView().controlSize(.small); Text("Проверяем дела…").font(.callout).foregroundStyle(Palette.secondaryText) }
                    }
                }
            }
            .padding(Space.page)
            .frame(maxWidth: Self.columnWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .tourSpot(.widgets)
        }
    }

    private func groupView(_ group: TodayQueue.Group, entries: [TodayQueue.Entry], limit: Int) -> some View {
        let expanded = expandedGroups.contains(group)
        let shown = expanded ? entries : Array(entries.prefix(limit))
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(groupTitle(group)).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(shown) { entry in
                    actionRow(entry)
                    if entry.id != shown.last?.id { Divider().padding(.leading, Space.page + Space.lg) }
                }
                if entries.count > limit {
                    Button {
                        if expanded { expandedGroups.remove(group) } else { expandedGroups.insert(group) }
                    } label: { Text(expanded ? String(localized: "Свернуть") : String(localized: "Показать ещё \(entries.count - limit)")) }
                        .buttonStyle(.link)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Space.lg)
                }
            }
            .padding(.horizontal, Space.lg)
            .background(RoundedRectangle(cornerRadius: Radius.lg).fill(Fill.faint))
        }
    }

    private func groupTitle(_ group: TodayQueue.Group) -> String {
        switch group {
        case .now: String(localized: "Сейчас")
        case .scheduled: String(localized: "По времени")
        case .flexible: String(localized: "Требует внимания")
        }
    }

    private func actionRow(_ entry: TodayQueue.Entry) -> some View {
        HStack(spacing: Space.md) {
            Image(systemName: symbol(entry))
                .font(.title3)
                .foregroundStyle(tint(entry))
                .frame(width: Space.page)
                .accessibilityHidden(true)
            Button { open(entry) } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title(entry)).font(.body.weight(.medium)).lineLimit(2)
                    Text(detail(entry)).font(.callout).foregroundStyle(Palette.secondaryText)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardFocusRing()
            .accessibilityLabel(Text(title(entry)))
            .accessibilityValue(Text(detail(entry)))
            .contextMenu {
                if let item = entry.item { ItemContextMenu(item: item) }
            }
            actions(entry)
        }
        .padding(.vertical, Space.md)
        .overlay(alignment: .leading) {
            if model.selectedID == entry.item?.id && entry.item != nil {
                Capsule().fill(Color.accentColor).frame(width: 3).offset(x: -Space.sm)
                    .padding(.vertical, Space.sm).allowsHitTesting(false)
            }
        }
    }

    private func title(_ entry: TodayQueue.Entry) -> String {
        if let item = entry.item { return item.title }
        if let call = entry.call { return phone.book.displayName(for: call.number, fallback: call.name) }
        return ""
    }

    private func detail(_ entry: TodayQueue.Entry) -> String {
        let date = Format.relative(entry.date, now: model.now)
        switch entry.reason {
        case .imminentMeeting:
            if entry.date <= model.now { return String(localized: "Встреча уже началась") }
            return date + " · " + String(localized: "Через \(max(1, Int(ceil(entry.date.timeIntervalSince(model.now) / 60)))) мин.")
        case .nextMeeting:
            return date + " · " + String(localized: "Через \(max(1, Int(ceil(entry.date.timeIntervalSince(model.now) / 60)))) мин.")
        case .overdueReminder: return String(localized: "Просрочено") + " · " + (entry.item?.isAllDay == true || entry.item?.reminder?.hasTime == false ? Format.shortDayTitle(entry.date) : date)
        case .scheduledReminder: return date + " · " + String(localized: "Напоминание")
        case .allDayReminder: return String(localized: "Сегодня · без времени")
        case .returnedMail: return String(localized: "Срок отложения наступил") + " · " + date
        case .pinnedMail: return String(localized: "Добавлено вами") + " · " + (entry.item?.subtitle ?? "")
        case .markedMail: return String(localized: "Отмечено вами как важное") + " · " + (entry.item?.subtitle ?? "")
        case .invitation:
            let minutes = Int(ceil(entry.date.timeIntervalSince(model.now) / 60))
            let countdown = minutes > 0 && minutes <= 60 ? " · " + String(localized: "Через \(minutes) мин.") : ""
            return String(localized: "Ожидает ответа") + " · " + date + countdown
        case .missedCall: return String(localized: "Пропущенный звонок") + " · " + date + (entry.call.map { " · " + $0.number } ?? "")
        }
    }

    private func symbol(_ entry: TodayQueue.Entry) -> String {
        switch entry.reason {
        case .imminentMeeting, .nextMeeting: entry.item?.event?.link == nil ? "calendar" : "video"
        case .overdueReminder, .scheduledReminder, .allDayReminder: "bell"
        case .returnedMail: "clock.arrow.circlepath"
        case .pinnedMail, .markedMail: "envelope.badge"
        case .invitation: "questionmark.circle"
        case .missedCall: "phone.arrow.down.left"
        }
    }

    private func tint(_ entry: TodayQueue.Entry) -> Color {
        switch entry.reason {
        case .overdueReminder, .missedCall: Palette.dangerText
        case .imminentMeeting, .invitation: Palette.warningText
        default: .accentColor
        }
    }

    private func open(_ entry: TodayQueue.Entry) {
        if let item = entry.item {
            model.assistantOpen = false
            model.phoneOpen = false
            model.dayCalendarOpen = false
            model.selectedID = item.id
        } else if let call = entry.call {
            model.show(.phone, restore: false)
            phone.dialed = call.number
        }
    }

    @ViewBuilder private func actions(_ entry: TodayQueue.Entry) -> some View {
        if let item = entry.item {
            switch item.kind {
            case .reminder:
                Button { model.toggleReminder(item) } label: { Label("Выполнить", systemImage: "checkmark") }
                    .disabled(model.busyReminders.contains(item.id))
            case .event:
                if entry.reason != .invitation, let link = item.event?.link {
                    Button {
                        if model.options.demo { open(entry) } else { MeetingOpener.open(link) }
                    } label: { Label("Подключиться", systemImage: "video") }
                        .modifier(MeetingJoinStyle(imminent: entry.reason == .imminentMeeting))
                } else {
                    Button(entry.reason == .invitation ? String(localized: "Ответить") : String(localized: "Открыть")) { open(entry) }
                }
            case .mail:
                Button(entry.reason == .invitation ? String(localized: "Ответить") : String(localized: "Открыть")) { open(entry) }
                if entry.reason != .invitation {
                    Button { model.markDone(item.id) } label: { Image(systemName: "checkmark.circle") }
                        .buttonStyle(.borderless).labelHelp(String(localized: "Разобрано"))
                }
            }
        } else if let call = entry.call {
            Button("Перезвонить") {
                phone.dialed = call.number
                model.assistantOpen = false
                model.dayCalendarOpen = false
                model.phoneOpen = true
                phone.dial(call.number)
            }
            .disabled(!phone.isRegistered || phone.inCall)
            Button { phone.markCallbackHandled(call) } label: { Image(systemName: "checkmark.circle") }
                .buttonStyle(.borderless).labelHelp(String(localized: "Разобрано"))
        }
    }

    private var detail: some View {
        VStack(spacing: Space.xs) {
            if model.draft == nil {
                Button {
                    if model.assistantOpen { model.assistantOpen = false }
                    else if model.phoneOpen { model.phoneOpen = false }
                    else if model.dayCalendarOpen { model.dayCalendarOpen = false }
                    else { model.showDayOverview() }
                } label: { Label("К делам сегодня", systemImage: "chevron.left") }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.top, .horizontal], Space.sm)
            }
            if model.assistantOpen { AssistantChatView(session: model.assistant, ai: model.ai) }
            else if model.phoneOpen { PhonePanel(phone: phone) }
            else if model.dayCalendarOpen { DayCalendarPanel() }
            else { InspectorView() }
        }
        .clipShape(RoundedRectangle(cornerRadius: Panel.radius))
    }
}

private struct MeetingJoinStyle: ViewModifier {
    let imminent: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if imminent { content.buttonStyle(.borderedProminent) }
        else { content.buttonStyle(.bordered) }
    }
}
