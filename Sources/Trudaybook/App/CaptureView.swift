import SwiftUI
import TrudaybookCore
import TrudaybookMail

struct CaptureView: View {
    @ObservedObject var session: CaptureSession
    @ObservedObject var model: AppModel
    @FocusState private var inputFocused: Bool
    @ViewState private var expanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if session.replacement != nil {
                    if session.replacement?.text.isEmpty == true {
                        Text("Выделение не получено. Открыть пустое поле?").font(.headline)
                    } else {
                        Text("Заменить текущее выделение?").font(.headline)
                    }
                    Text("Правки в этой панели будут потеряны.")
                    HStack {
                        Spacer()
                        Button("Заменить", role: .destructive) { session.replace(true) }
                        Button("Продолжить правку") { session.replace(false) }
                            .keyboardShortcut(.cancelAction)
                    }
                } else if let draft = Binding($session.draft), let suggestion = session.suggestion {
                    header(suggestion)
                    CaptureFields(draft: draft, suggestion: suggestion, session: session, model: model)
                } else if session.parsing {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 140)
                } else {
                    manualInput
                }
            }
            .disabled(session.saving)
            .padding(.horizontal, Space.section)
            .padding(.vertical, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                CaptureCoordinator.shared?.fit(height, session: session)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .modifier(QuickPanelSurface())
        .onChange(of: model.calendarSources) { _, _ in session.fillMissingTargets() }
        .onChange(of: model.accounts.map(\.id)) { _, _ in session.fillMissingTargets() }
        .onChange(of: session.source) { _, _ in expanded = false }
    }

    private var manualInput: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Label("Вставьте или введите текст", systemImage: "text.viewfinder").font(.headline)
            if session.external, let sources = CaptureSources.current {
                CaptureInputHint(sources: sources)
            }
            TextEditor(text: $session.source)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(Space.sm)
                .frame(height: 126)
                .glassFieldSurface(multiline: true)
                .focused($inputFocused)
                .accessibilityLabel("Исходный текст")
                .onAppear { inputFocused = true }
            if let error = session.error { InlineNotice(error) }
            HStack {
                Button("Настроить захват текста…") {
                    if session.source.isEmpty { CaptureCoordinator.shared?.cancel() }
                    SettingsWindow.show(model: model, tab: .capture)
                }
                .buttonStyle(.borderless)
                Spacer()
                CaptureCancelButton()
                Button("Разобрать текст") { session.start(text: session.source, mailID: nil) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!session.hasSource)
            }
        }
    }

    private func header(_ suggestion: CaptureSuggestion) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Label(session.fromSearch ? String(localized: "Из строки поиска") : String(localized: "Из выделенного текста"),
                      systemImage: session.fromSearch ? "magnifyingglass" : "text.viewfinder")
                    .font(.app(.text, weight: .medium))
                Spacer()
                if session.source.count > 72 || session.source.contains(where: \.isNewline) {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .labelHelp(expanded ? String(localized: "Свернуть текст") : String(localized: "Показать весь текст"))
                }
            }
            .foregroundStyle(Palette.secondaryText)
            if expanded {
                ScrollView {
                    Text(verbatim: session.source)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }.frame(height: 145)
            } else {
                Text(highlighted(suggestion)).lineLimit(3).font(.app(.body))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func highlighted(_ suggestion: CaptureSuggestion) -> AttributedString {
        let leading = session.source.prefix(while: \.isWhitespace)
        let offset = leading.utf16.count
        let snippet = String(session.source[leading.endIndex...].prefix(350))
        var result = AttributedString(snippet)
        let visible = NSRange(location: offset, length: snippet.utf16.count)
        for range in suggestion.dateRanges + suggestion.addressRanges + suggestion.linkRanges where NSLocationInRange(range.location, visible) {
            let local = NSRange(location: range.location - offset, length: range.length)
            if let match = Range(local, in: snippet), let span = Range(match, in: result) {
                result[span].backgroundColor = Fill.accentSoft
            }
        }
        return result
    }
}

private struct CaptureInputHint: View {
    @ObservedObject var sources: CaptureSources

    var body: some View {
        if !sources.readSelection {
            SettingsHint(String(localized: "Чтение выделения выключено. Включите его в настройках захвата или вставьте текст с помощью ⌘V."))
        } else if !sources.accessGranted, let app = sources.accessTarget {
            SettingsHint(String(localized: "Проверьте доступ к «\(app)» в настройках захвата или вставьте текст с помощью ⌘V."))
        } else if !sources.accessGranted {
            SettingsHint(String(localized: "Для чтения выделения разрешите универсальный доступ в настройках захвата. Пока можно вставить текст с помощью ⌘V."))
        } else {
            SettingsHint(String(localized: "Программа не передала выделение. Нажмите Esc, наведите указатель на выделенный текст и повторите \(sources.shortcut.combo.display). Можно также выбрать «Службы → Создать в Trudaybook…» в меню программы или вставить текст сюда с помощью ⌘V."))
        }
    }
}

struct QuickPanelSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
        if #available(macOS 26, *), !SystemLook.reduceTransparency {
            content.glassEffect(.regular, in: shape)
                .background(shape.fill(Color(nsColor: .windowBackgroundColor).opacity(Alpha.edge)))
        } else {
            content.background(GlassPanelBackground(cornerRadius: Radius.xl))
        }
    }
}

private struct CaptureCancelButton: View {
    var body: some View {
        Button("Отмена") { CaptureCoordinator.shared?.cancel() }.keyboardShortcut(.cancelAction)
    }
}

private struct CaptureFields: View {
    @Binding var draft: CaptureDraft
    let suggestion: CaptureSuggestion
    @ObservedObject var session: CaptureSession
    @ObservedObject var model: AppModel

    private var needsChoice: Bool {
        draft.kind == .event ? draft.meetingNeedsChoice : draft.kind == .reminder && draft.reminderNeedsChoice
    }

    private var hasLink: Bool {
        draft.kind == .event && AppModel.hasCaptureLink(draft.preparedMeeting(source: session.source))
    }

    private var title: String {
        switch draft.kind {
        case .reminder: String(localized: "Создать напоминание")
        case .event: hasLink || !draft.meeting.attendees.isEmpty
            ? String(localized: "Открыть редактор") : String(localized: "Создать встречу")
        case .mail: String(localized: "Открыть письмо")
        case .note: String(localized: "Создать заметку")
        }
    }

    private var titleHint: String {
        switch draft.kind {
        case .mail: String(localized: "Тема")
        case .note: String(localized: "Имя файла")
        case .reminder, .event: String(localized: "Название")
        }
    }

    private var invalid: Bool {
        if session.writing || session.proposal != nil || needsChoice { return true }
        if draft.kind == .mail { return model.accounts.isEmpty && !model.options.demo }
        if draft.kind == .note {
            return MarkdownNotes.safeTitle(draft.noteTitle) == nil
                || draft.noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if draft.kind == .reminder { return model.reminderLists.isEmpty }
        return model.eventCalendars.isEmpty || draft.meeting.end <= draft.meeting.start
            || (hasLink && draft.linkConsent != model.autoJoinMeetings)
    }

    var body: some View {
        CapsulePicker("Что создать", selection: $draft.kind, values: CaptureKind.allCases) { choice in
            Group {
                switch choice {
                case .reminder: Label("Напоминание", systemImage: "bell")
                case .event: Label("Встреча", systemImage: "calendar")
                case .mail: Label("Письмо", systemImage: "envelope")
                case .note: Label("Заметка", systemImage: "note.text")
                }
            }.frame(maxWidth: .infinity)
        }
        .focusable()
        .onMoveCommand { direction in
            if direction == .left || direction == .right {
                CaptureCoordinator.shared?.moveKind(by: direction == .left ? -1 : 1)
            }
        }
        .onChange(of: draft.kind) { _, _ in session.stop(); session.error = nil }
        TextField(titleHint, text: $draft.title)
            .textFieldStyle(.plain)
            .font(.app(.title, weight: .semibold))
            .onSubmit { if !invalid { session.confirm() } }
        Divider()
        if draft.kind == .reminder || draft.kind == .event { dateChoices }
        switch draft.kind {
        case .reminder: reminderFields
        case .event: meetingFields
        case .mail: mailFields
        case .note: noteFields
        }
        if let message = session.error {
            InlineNotice(message, tint: Palette.dangerText)
        }
        if let writing = session.proposal { proposedText(writing) }
        footer
    }

    @ViewBuilder private var dateChoices: some View {
        if needsChoice {
            if suggestion.needsDateChoice {
                InlineNotice(String(localized: "Уточните дату или выберите свой срок."))
                CollapsingFlow(expanded: true, spacing: Space.sm, lineSpacing: Space.sm) {
                    ForEach(Array(suggestion.dates.prefix(8)), id: \.self) { date in
                        Button(dateTitle(date)) {
                            draft.select(date, calendar: model.calendar)
                        }
                    }
                }
            } else if draft.kind == .event {
                InlineNotice(String(localized: "Выберите или подтвердите время встречи."))
            }
        }
    }

    private func dateTitle(_ date: CaptureDate) -> String {
        let formatter = date.hasTime ? AppLanguage.formatter(ru: "d MMM, HH:mm", template: "dMMMjm")
            : AppLanguage.formatter(ru: "d MMM", template: "dMMM")
        var label = formatter.string(from: date.start)
        if let end = date.end { label += " – " + AppLanguage.formatter(ru: "HH:mm", template: "jm").string(from: end) }
        return label
    }

    private func row<Content: View>(_ label: LocalizedStringKey, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: Space.md) {
            Text(label).foregroundStyle(Palette.secondaryText).frame(width: 92, alignment: .leading)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var reminderFields: some View {
        row("Срок") {
            if draft.reminder.due != nil {
                GlassDatePicker("Срок", selection: Binding(
                    get: { draft.reminder.due ?? session.now },
                    set: { draft.reminder.due = $0; draft.reminderNeedsChoice = false }
                ), displayedComponents: draft.reminder.hasTime ? [.date, .hourAndMinute] : .date).labelsHidden()
                Toggle("Время", isOn: Binding(get: { draft.reminder.hasTime }, set: {
                    draft.setReminderTime($0, now: session.now, calendar: model.calendar)
                }))
            } else { Text("Без срока") }
            Menu {
                Button("Сегодня, без времени") {
                    draft.select(CaptureDate(start: model.calendar.startOfDay(for: session.now), hasTime: false), calendar: model.calendar)
                }
                ForEach(RescheduleOptions.later(from: session.now, calendar: model.calendar)) { option in
                    Button(option.title) { draft.select(CaptureDate(start: option.date, hasTime: true), calendar: model.calendar) }
                }
                Button("Без срока") {
                    draft.reminder.due = nil
                    draft.reminder.hasTime = false
                    draft.reminderNeedsChoice = false
                }
            } label: { Image(systemName: "clock.arrow.circlepath") }
            .menuIndicator(.hidden)
            .fixedSize()
            .labelHelp(String(localized: "Быстрые сроки"))
        }
        if draft.reminder.due == nil {
            InlineNotice(String(localized: "Без срока напоминание не появится на таймлайне."))
        }
        if draft.reminderNeedsChoice {
            Button("Подтвердить срок") { draft.reminderNeedsChoice = false }
        }
        row("Список") { calendarPicker(model.reminderLists, selection: $draft.reminder.listID) }
        Toggle(session.fromSearch ? String(localized: "Добавить запрос в заметки")
               : String(localized: "Добавить выделение в заметки"), isOn: $draft.includeReminderText)
        if session.mailID != nil { Toggle("Добавить ссылку на письмо", isOn: $draft.includeMailLink) }
    }

    @ViewBuilder private var meetingFields: some View {
        row("Начало") {
            GlassDatePicker("Начало", selection: Binding(get: { draft.meeting.start }, set: {
                draft.moveMeeting(to: $0)
            })).labelsHidden()
            if draft.meetingNeedsChoice {
                Button("Подтвердить") { draft.meetingNeedsChoice = false }
            }
        }
        row("Конец") {
            GlassDatePicker("Конец", selection: $draft.meeting.end).labelsHidden()
            if draft.meeting.duration > 0 {
                Text("\(Int(draft.meeting.duration / 60)) мин").foregroundStyle(Palette.secondaryText)
            }
        }
        if draft.meeting.end <= draft.meeting.start {
            InlineNotice(String(localized: "Встреча должна закончиться позже, чем начнётся."))
        }
        row("Календарь") {
            calendarPicker(model.eventCalendars, selection: $draft.meeting.calendarID)
            if !hasLink && draft.meeting.attendees.isEmpty {
                Button { session.confirm(openEditor: true) } label: { Image(systemName: "ellipsis.circle") }
                    .buttonStyle(.borderless)
                    .labelHelp(String(localized: "Открыть редактор встречи для добавления участников, места или повтора"))
                    .disabled(invalid)
            }
        }
        if !suggestion.addresses.isEmpty { row("Участники") { people } }
        if !draft.meeting.attendees.isEmpty {
            InlineNotice(String(localized: "При открытии редактора Exchange может запросить занятость участников."),
                         symbol: "info.circle", tint: Palette.secondaryText)
        }
        if !suggestion.links.isEmpty {
            row("Ссылка") {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(suggestion.links.prefix(8), id: \.self) { link in
                        let selected = draft.meeting.location == link.absoluteString
                        Button {
                            draft.linkConsent = nil
                            draft.meeting.location = selected ? "" : link.absoluteString
                        } label: {
                            Label(link.absoluteString, systemImage: selected ? "checkmark.circle.fill" : "plus.circle")
                                .lineLimit(1).truncationMode(.tail)
                        }
                        .buttonStyle(.borderless)
                        .help(link.absoluteString)
                    }
                }
            }
        }
        Toggle(session.fromSearch ? String(localized: "Добавить запрос в описание")
               : String(localized: "Добавить выделение в описание"), isOn: $draft.includeMeetingText)
            .onChange(of: draft.includeMeetingText) { _, _ in draft.linkConsent = nil }
        if draft.includeMeetingText && !draft.meeting.attendees.isEmpty {
            Text("Приглашённые увидят выделенный текст.").font(.callout).foregroundStyle(Palette.secondaryText)
        }
        if hasLink {
            if draft.includeMeetingText {
                let links = CaptureLinkConsent.links(in: draft.preparedMeeting(source: session.source))
                Text(verbatim: links.joined(separator: "\n"))
                    .textSelection(.enabled).font(.callout).foregroundStyle(Palette.secondaryText)
            }
            Toggle(isOn: Binding(get: { draft.linkConsent == model.autoJoinMeetings }, set: {
                draft.linkConsent = $0 ? model.autoJoinMeetings : nil
            })) {
                if model.autoJoinMeetings {
                    Text("Добавить ссылку. Автоподключение включено.")
                } else {
                    Text("Добавить ссылку. Автоподключение выключено.")
                }
            }
        }
    }

    @ViewBuilder private func calendarPicker(_ sources: [CalendarSourceInfo], selection: Binding<String?>) -> some View {
        if sources.isEmpty {
            InlineNotice(String(localized: "Нет доступных календарей или списков для записи."))
        } else {
            GlassPicker("", selection: selection) {
                if !sources.contains(where: { $0.id == selection.wrappedValue }) {
                    Text("Выберите заново").tag(selection.wrappedValue)
                }
                ForEach(sources) { source in
                    Text(verbatim: source.group.isEmpty ? source.title : source.group + " · " + source.title)
                        .tag(Optional(source.id))
                }
            }
        }
    }

    @ViewBuilder private var mailFields: some View {
        row("От кого") {
            if model.accounts.isEmpty {
                if model.options.demo { Text(verbatim: Demo.me.address ?? "") }
                else { InlineNotice(String(localized: "Сначала подключите почтовый ящик.")) }
            } else {
                GlassPicker("От кого", selection: $draft.mail.accountID) {
                    if !model.accounts.contains(where: { $0.id == draft.mail.accountID }) {
                        Text("Выберите заново").tag(draft.mail.accountID)
                    }
                    ForEach(model.accounts) { box in
                        Text(verbatim: box.email).tag(Optional(box.id))
                    }
                }.labelsHidden()
            }
        }
        if !suggestion.addresses.isEmpty { row("Кому") { people } }
        TextEditor(text: $draft.mail.text).font(.body)
            .scrollContentBackground(.hidden)
            .frame(height: 100).padding(Space.sm)
            .glassFieldSurface(multiline: true)
            .accessibilityLabel("Текст письма")
        Text("После правок в окне письма черновик может сохраниться в ящике.")
            .font(.callout).foregroundStyle(Palette.secondaryText)
    }

    @ViewBuilder private var noteFields: some View {
        TextEditor(text: $draft.noteText)
            .font(.body)
            .scrollContentBackground(.hidden)
            .frame(height: 115).padding(Space.sm)
            .glassFieldSurface(multiline: true)
            .accessibilityLabel("Текст заметки")
        if let root = model.notesFolder {
            let folder = session.noteFolder.isEmpty ? root : root.appendingPathComponent(session.noteFolder)
            Label(folder.lastPathComponent, systemImage: "folder")
                .font(.callout).foregroundStyle(Palette.secondaryText)
                .lineLimit(1).truncationMode(.middle).help(folder.path)
        }
        if model.quickNavigationProblem == nil {
            Toggle("Открыть после создания", isOn: $draft.openNote)
        } else {
            Text("Заметка сохранится без перехода в другой раздел.")
                .font(.callout).foregroundStyle(Palette.secondaryText)
        }
    }

    private var people: some View {
        CollapsingFlow(expanded: true, spacing: Space.sm, lineSpacing: Space.sm) {
            ForEach(suggestion.addresses.prefix(30), id: \.self) { address in
                let selected = draft.people.contains { $0.address == address }
                Button {
                    if selected { draft.people.removeAll { $0.address == address } }
                    else { draft.people.append(Person(name: nil, address: address)) }
                } label: {
                    Label(address, systemImage: selected ? "checkmark.circle.fill" : "plus.circle")
                        .lineLimit(1)
                        .padding(.horizontal, Space.md).padding(.vertical, Space.xs)
                        .background(Capsule().fill(selected ? Fill.accent : Fill.accentFaint))
                }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                .help(address)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func proposedText(_ writing: CaptureWriting) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(verbatim: writing.title).font(.headline)
            if let body = writing.body {
                ScrollView { Text(verbatim: body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 110)
            }
            if !session.canApply {
                InlineNotice(String(localized: "Текст изменился. Запросите новый вариант."))
            }
            HStack {
                Button("Применить") { session.apply() }.disabled(!session.canApply)
                Button("Отклонить") { session.stop() }
            }
        }
        .padding(Space.xl).background(RoundedRectangle(cornerRadius: Radius.md).fill(Fill.accentFaint))
    }

    private var footer: some View {
        HStack(spacing: Space.md) {
            if session.writing {
                ProgressView().controlSize(.small)
                Button("Остановить") { session.stop() }
            } else if session.proposal == nil {
                Button { session.formulate() } label: { Label("Сформулировать", systemImage: "sparkles") }
                    .buttonStyle(.borderless)
                    .help("Сформулировать локально с помощью Ollama")
            }
            Spacer()
            if session.saving { ProgressView().controlSize(.small) }
            CaptureCancelButton()
            Button(title) { session.confirm() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(invalid)
        }
    }
}
