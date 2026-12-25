import SwiftUI
import TrudaybookCore

/// Подсказки живут над полем письма. Длинный список прокручивается отдельно,
/// чтобы вопрос и текст ответа можно было видеть одновременно.
struct MailReviewPanel: View {
    let report: MailReviewReport
    let progress: String?
    let editor: RichTextController
    let check: () -> Void
    let handle: (MailChecks.Issue) -> Void
    let close: () -> Void
    @ViewState private var showAnswered = false
    @ViewState private var showReason = false
    @ViewState private var height = ControlMetrics.groupItem

    private var answered: [MailReviewReport.Point] { report.points.filter { $0.match.coverage == .answered } }
    private var uncertain: [MailReviewReport.Point] { report.points.filter { $0.match.coverage != .answered } }
    private var clear: Bool {
        report.issues.isEmpty && uncertain.isEmpty && report.notice == nil && report.deadline == nil
            && report.suggestion == nil && report.assessment?.phrase == nil
            && report.assessment?.topic != .unrelated && report.assessment?.topic != .unsure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.md) {
                if let progress {
                    ProgressView().controlSize(.small)
                    Text(progress)
                } else if report.stale {
                    Text("Письмо изменилось").foregroundStyle(Palette.secondaryText)
                    Button("Проверить снова", action: check).buttonStyle(.link)
                } else {
                    if clear && report.assessment?.topic == .related {
                        Label("Ответ по теме", systemImage: "checkmark.circle")
                            .foregroundStyle(Palette.successText)
                    } else if clear {
                        Label("Замечаний нет", systemImage: "checkmark.circle")
                            .foregroundStyle(Palette.successText)
                    } else {
                        Label("Перед отправкой", systemImage: "checklist")
                    }
                    if !answered.isEmpty {
                        Button { showAnswered.toggle() } label: {
                            HStack(spacing: Space.xs) {
                                Text("Ответы найдены · \(answered.count) из \(report.points.count)")
                                Image(systemName: showAnswered ? "chevron.up" : "chevron.down")
                            }
                        }
                        .buttonStyle(.link)
                    }
                }
                Spacer(minLength: Space.xs)
                Button(action: close) {
                    Image(systemName: progress == nil ? "xmark" : "stop.circle")
                        .frame(width: Space.section, height: Space.section)
                }
                .buttonStyle(ToolbarPressStyle())
                .labelHelp(progress == nil ? String(localized: "Закрыть") : String(localized: "Остановить"))
            }
            .font(.callout.weight(.medium))

            if !report.stale && (!clear || (showAnswered && !answered.isEmpty) || (report.checkedSource && report.points.isEmpty)) {
                ScrollView {
                    details
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .frame(height: min(height, ControlMetrics.groupItem * 4))
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .background(Fill.faint, in: RoundedRectangle(cornerRadius: Radius.md))
        .padding(.top, Space.sm)
        .onChange(of: report.stale) {
            showAnswered = false
            showReason = false
        }
    }

    private var details: some View {
        let openPoints = uncertain
        let found = answered
        return VStack(alignment: .leading, spacing: Space.md) {
            if let deadline = report.deadline {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Image(systemName: "clock").foregroundStyle(Palette.warningText)
                    Text("В письме срок предварительный. Вы готовы его подтвердить?")
                    Spacer(minLength: 0)
                    Button(showReason ? String(localized: "Скрыть") : String(localized: "Сравнить")) {
                        showReason.toggle()
                    }
                    .buttonStyle(.link)
                }
                if showReason {
                    Text("В письме «\(deadline.source)»").textSelection(.enabled)
                    Text("В ответе «\(deadline.promise)»").textSelection(.enabled)
                }
            }
            if let assessment = report.assessment, assessment.topic == .unrelated {
                Label("Похоже, ответ о другом. Проверьте, на то ли письмо отвечаете.", systemImage: "arrowshape.turn.up.left")
                    .foregroundStyle(Palette.warningText)
            }
            ForEach(openPoints.indices, id: \.self) { index in pointRow(openPoints[index]) }
            if let suggestion = report.suggestion {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Image(systemName: "pencil").foregroundStyle(Palette.secondaryText)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(suggestion.tentative ? String(localized: "Если срок пока примерный") : String(localized: "С заглавными буквами и знаками препинания"))
                            .foregroundStyle(Palette.secondaryText)
                        Text(verbatim: suggestion.text).textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                    if let target = suggestion.target(in: editor) {
                        Button("Применить") {
                            if editor.replace(target, with: suggestion.text) { editor.focus() }
                        }
                        .buttonStyle(.link)
                        .fixedSize()
                    }
                }
            }
            ForEach(report.issues.indices, id: \.self) { index in
                issueRow(report.issues[index])
            }
            if let assessment = report.assessment {
                if let quote = assessment.phrase, let advice = assessment.hint,
                   report.deadline == nil, assessment.topic != .unrelated, report.issues.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text("«\(quote)»  \(advice)")
                        Spacer(minLength: 0)
                        Button("Выделить") { select(quote) }.buttonStyle(.link)
                    }
                }
                if assessment.topic == .related {
                    Text(clear ? String(localized: "Прямых вопросов и просьб не нашлось.")
                               : String(localized: "Ответ по теме. Прямых вопросов и просьб не нашлось."))
                        .foregroundStyle(Palette.secondaryText)
                } else if assessment.topic == .unsure {
                    Text("Не удалось понять, как ответ связан с письмом. Проверьте, ясно ли, о чём речь.")
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            if report.excerpted {
                Text("Вопросы искали во всём письме. Для оценки темы использованы выдержки.")
                    .foregroundStyle(Palette.secondaryText)
            }
            if let notice = report.notice {
                Text(notice).foregroundStyle(Palette.secondaryText)
            }
            if showAnswered {
                ForEach(found.indices, id: \.self) { index in pointRow(found[index]) }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pointRow(_ point: MailReviewReport.Point) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            switch point.match.coverage {
            case .missing:
                Text("Без ответа").foregroundStyle(Palette.warningText)
            case .partial:
                Text("Ответ неполный").foregroundStyle(Palette.warningText)
            case .unknown:
                Text("Сверьте").foregroundStyle(Palette.secondaryText)
            case .answered:
                Image(systemName: "checkmark").foregroundStyle(Palette.successText)
                    .accessibilityLabel("Ответ найден")
            }
            Text("«\(point.question)»").textSelection(.enabled)
            if let quote = point.match.quote {
                Spacer(minLength: 0)
                Button("Показать ответ") { select(quote) }
                    .buttonStyle(.link)
                    .help(quote)
            }
        }
    }

    private func issueRow(_ issue: MailChecks.Issue) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: issue.symbol).foregroundStyle(Palette.warningText).accessibilityHidden(true)
            Text(issue.explanation)
            Spacer(minLength: 0)
            Button(issue.actionTitle) {
                switch issue {
                case .placeholder(let text), .longSentence(let text), .longParagraph(let text),
                     .missingLink(let text), .simpler(let text, _):
                    select(text)
                case .vagueLink(let label):
                    select(label, link: true)
                case .smallPrint(let range):
                    select(range)
                default: handle(issue)
                }
            }
            .buttonStyle(.link)
            .fixedSize()
        }
    }

    private func select(_ text: String, link: Bool = false) {
        guard let view = editor.textView, let storage = view.textStorage else { return }
        let string = storage.string.replacingOccurrences(of: "\u{fffc}", with: " ") as NSString
        var range = string.range(of: text)
        if link {
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, span, stop in
                guard value != nil, string.substring(with: span).trimmingCharacters(in: .whitespacesAndNewlines) == text else { return }
                range = span
                stop.pointee = true
            }
        }
        select(range)
    }

    private func select(_ range: NSRange) {
        guard let view = editor.textView, range.location != NSNotFound,
              NSMaxRange(range) <= view.string.utf16.count else { return }
        editor.focus()
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
    }
}

private extension MailChecks.Issue {
    var explanation: String {
        switch self {
        case .missingRecipients: String(localized: "Укажите адрес получателя и проверьте копии.")
        case .missingSubject: String(localized: "Добавьте тему, чтобы письмо было легче найти.")
        case .emptyBody: String(localized: "В письме пока нет текста.")
        case .missingAttachment: String(localized: "Вы упомянули вложение, но файла нет.")
        case .smallPrint: String(localized: "Часть письма набрана мелким шрифтом. Увеличьте его для удобства чтения.")
        case .missingLink: String(localized: "В письме упомянута ссылка. Проверьте, что вы её вставили.")
        case .simpler(let text, let suggestion): String(localized: "Вместо «\(text)» можно написать «\(suggestion)».")
        case .placeholder(let text): String(localized: "Замените пометку «\(text)».")
        case .longSentence: String(localized: "Попробуйте разделить длинное предложение на два.")
        case .longParagraph: String(localized: "Разбейте длинный абзац. Начните каждую мысль с новой строки.")
        case .vagueLink(let label): String(localized: "Вместо «\(label)» напишите, куда ведёт ссылка.")
        }
    }

    var actionTitle: String {
        switch self {
        case .missingRecipients: String(localized: "Кому")
        case .missingSubject: String(localized: "Указать тему")
        case .emptyBody: String(localized: "Написать")
        case .missingAttachment: String(localized: "Прикрепить")
        default: String(localized: "Выделить")
        }
    }

    var symbol: String {
        switch self {
        case .missingRecipients: "person"
        case .missingSubject, .smallPrint: "textformat"
        case .emptyBody: "square.and.pencil"
        case .missingAttachment: "paperclip"
        case .placeholder: "square.dashed"
        case .longSentence, .longParagraph, .simpler: "text.alignleft"
        case .vagueLink, .missingLink: "link"
        }
    }
}

private extension MailAdvice.Assessment {
    var hint: String? {
        switch concern {
        case .none: nil
        case .vagueTask: String(localized: "Назовите задачу, чтобы было понятно, о чём речь.")
        case .vagueTime: String(localized: "Уточните дату или время, если они уже известны.")
        case .unclearRequest: String(localized: "Уточните, что именно нужно сделать получателю.")
        case .harsh: String(localized: "Это может прозвучать как упрёк. Опишите, что произошло и что нужно исправить.")
        case .filler: String(localized: "Попробуйте убрать этот оборот и сразу перейти к делу.")
        }
    }
}
