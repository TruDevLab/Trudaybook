import SwiftUI
import TrudaybookCore

struct ConversationRecipientEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var draft: ConversationDraft
    @ViewState private var warning: String?
    @ViewState private var suggestions: [Person] = []
    @ViewState private var highlighted = 0

    private var people: ConversationRecipients { draft.recipients }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Text("Получатели ответа").font(.headline)
                Spacer()
                Button("Сбросить") {
                    draft.resetRecipients()
                    warning = nil
                }
                .disabled(!draft.recipientsChanged)
                Button("Готово") {
                    if draft.recipientQuery.isEmpty || add(Person.parseList(draft.recipientQuery)) { dismiss() }
                }
                .buttonStyle(.borderedProminent)
            }
            addField
            if let warning {
                InlineNotice(warning).font(.callout)
            } else if people.to.isEmpty {
                InlineNotice(String(localized: "Укажите получателя в поле «Кому»")).font(.callout)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.md) {
                        if !suggestions.isEmpty {
                            SuggestionList(people: suggestions, highlighted: highlighted) { add([$0]) }
                                .lineLimit(1)
                                .id("suggestions")
                        }
                        section(people.to, copy: false)
                        if !people.cc.isEmpty {
                            section(people.cc, copy: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, Space.md)
                }
                .scrollIndicators(.visible)
                .scrollIndicatorsFlash(onAppear: true)
                .onChange(of: suggestions) { _, value in
                    if !value.isEmpty { proxy.scrollTo("suggestions", anchor: .top) }
                }
                .onChange(of: people) { old, new in
                    warning = nil
                    if new.to.count > old.to.count, let person = new.to.last { proxy.scrollTo(person) }
                    if new.cc.count > old.cc.count, let person = new.cc.last { proxy.scrollTo(person) }
                }
            }
            // Не подгоняем окно под идеальную высоту списка. Иначе при
            // десятках адресов macOS обрежет окно вместе с областью прокрутки.
            .frame(height: suggestions.isEmpty ? min(260, 64 + CGFloat(people.to.count + people.cc.count) * 48) : 260)
        }
        .padding(Space.xxl)
        .frame(width: 390)
    }

    private var addField: some View {
        HStack(spacing: Space.sm) {
            GlassPicker("Добавить получателя", selection: $draft.addingCopy) {
                Text("Кому").tag(false)
                Text("Копия").tag(true)
            }
            .labelsHidden()
            .fixedSize()
            TextField("имя или адрес", text: $draft.recipientInput)
                .textFieldStyle(GlassTextFieldStyle())
                .onSubmit {
                    // Явно набранный адрес не заменяем похожей подсказкой.
                    if !draft.recipientQuery.contains("@"), suggestions.indices.contains(highlighted) {
                        add([suggestions[highlighted]])
                    } else {
                        add(Person.parseList(draft.recipientQuery))
                    }
                }
                .suggestionKeys(count: suggestions.count, highlighted: $highlighted) { suggestions = [] }
                .onChange(of: draft.recipientQuery) { _, _ in
                    warning = nil
                    suggestions = []
                    highlighted = 0
                }
                .task(id: draft.recipientQuery) { await lookup() }
            Button { add(Person.parseList(draft.recipientQuery)) } label: {
                Image(systemName: "plus.circle.fill").font(.app(.heading))
            }
            .buttonStyle(.borderless)
            .labelHelp(String(localized: "Добавить получателя"))
            .disabled(draft.recipientQuery.isEmpty)
        }
    }

    private func section(_ recipients: [Person], copy: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Text(copy ? String(localized: "Копия при отправке всем") : String(localized: "Кому"))
                Text(verbatim: "\(recipients.count)").foregroundStyle(Palette.secondaryText)
            }
            .font(.app(.label, weight: .semibold))
            ForEach(recipients, id: \.self) { person in
                HStack(spacing: Space.md) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(verbatim: person.display)
                        if let address = person.address, address != person.display {
                            Text(verbatim: address).font(.callout).foregroundStyle(Palette.secondaryText)
                        }
                        if !ConversationRecipients.isValid(person) {
                            InlineNotice(String(localized: "Укажите корректный адрес электронной почты")).font(.callout)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { draft.recipients.move(person) } label: {
                        Image(systemName: copy ? "arrow.up.circle" : "arrow.down.circle")
                    }
                    .labelHelp(copy ? String(localized: "Переместить в «Кому»") : String(localized: "Переместить в копию"))
                    Button { draft.recipients.remove(person) } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.secondaryText)
                    }
                    .labelHelp(String(localized: "Убрать"))
                }
                .buttonStyle(.borderless)
                .accessibilityElement(children: .contain)
            }
        }
    }

    @discardableResult
    private func add(_ people: [Person]) -> Bool {
        switch draft.recipients.add(people, copy: draft.addingCopy) {
        case .added:
            draft.recipientInput = ""
            return true
        case .duplicate:
            warning = String(localized: "Этот адрес уже есть в списке")
        case .invalid:
            warning = String(localized: "Укажите корректный адрес электронной почты")
        }
        return false
    }

    private func lookup() async {
        let query = draft.recipientQuery
        guard query.count >= 2, !query.contains(","), !query.contains(";") else { return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let found = await model.suggestions(for: query)
        guard !Task.isCancelled, draft.recipientQuery == query else { return }
        let selected = Set((people.to + people.cc).compactMap(\.normalizedAddress))
        suggestions = found.filter { person in
            guard let address = person.normalizedAddress else { return false }
            return !selected.contains(address) && ConversationRecipients.isValid(person)
        }
    }
}
