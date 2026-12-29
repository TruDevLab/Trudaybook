import AppKit
import TrudaybookCore

/// В отчёте остаются только фрагменты, к которым можно вернуться в редакторе.
/// Отсутствие оценки и отсутствие ответа — разные состояния.
struct MailReviewReport {
    struct Point {
        let question: String
        let match: MailReview.Match
    }

    var issues: [MailChecks.Issue]
    var points: [Point] = []
    var notice: String?
    var deadline: DraftReview.Deadline?
    var assessment: MailAdvice.Assessment?
    var excerpted = false
    var suggestion: Suggestion?

    struct Suggestion {
        let original: String
        let text: String
        let tentative: Bool

        /// В начале могут быть пустые строки. Нужен только проверенный
        /// фрагмент, без подписи, встроенных изображений и адресов ссылок.
        @MainActor
        func target(in editor: RichTextController) -> RichTextController.RewriteTarget? {
            guard let view = editor.textView else { return nil }
            let string = view.string as NSString
            let range = string.range(of: original, options: .literal)
            guard range.location != NSNotFound,
                  string.substring(to: range.location).allSatisfy(\.isWhitespace) else { return nil }
            return editor.rewriteTarget(in: range)
        }
    }

    var checkedSource = false
    var stale = false

    func logProbe(unchanged: Bool) {
        func count(_ value: MailReview.Coverage) -> Int { points.filter { $0.match.coverage == value }.count }
        DebugLog.write("проба смысла письма: срок \(deadline != nil), правка \(suggestion != nil), по теме \(assessment?.topic == .related), другая тема \(assessment?.topic == .unrelated)")
        DebugLog.write("проба проверки письма: замечаний \(issues.count), отвечено \(count(.answered)), частично \(count(.partial)), пропущено \(count(.missing)), без оценки \(count(.unknown)), текст сохранён \(unchanged)")
    }
}

@MainActor
struct MailReviewRequest {
    let preliminary: MailReviewReport
    private let draft: String
    private let signatureChanged: Bool
    private let originalTitle: String?
    private let quote: String?
    private let replyID: String?

    init(text: NSAttributedString, signature: String?, subject: String, hasRecipients: Bool,
         attachments: [MailBody.Attachment], item: TimelineItem?, replyID: String?, quote: OutgoingMail.Quote?,
         model: AppModel) {
        let string = text.string
        let suffix = "\n\n" + (signature ?? "")
        signatureChanged = signature?.isEmpty == false && !string.hasSuffix(suffix)
        let range = MailModel.writingRange(in: string, signature: signature)
            ?? NSRange(location: 0, length: signatureChanged ? text.length : 0)
        var labels: [String] = []
        text.enumerateAttribute(.link, in: range) { value, span, _ in
            if value != nil { labels.append((string as NSString).substring(with: span)) }
        }
        let body = (string as NSString).substring(with: range).replacingOccurrences(of: "\u{fffc}", with: " ")
        draft = body.trimmingCharacters(in: .whitespacesAndNewlines)
        var issues = MailChecks.issues(body: body, subject: subject, hasRecipients: hasRecipients,
                                      hasAttachments: attachments.contains { $0.data != nil }, linkLabels: labels)
        if let small = MailChecks.smallPrint(in: text, range: range) { issues.append(small) }
        preliminary = MailReviewReport(issues: issues)
        // Пересылка тоже содержит цитату. Сверяем только с адресованным нам
        // письмом, даже если выделение списка за время набора сменилось.
        let letter = replyID.flatMap { id in item?.id == id ? item : model.item(id) }
        let mine = letter?.mail.map { model.isMine($0.from) } ?? false
        self.replyID = mine ? nil : replyID
        originalTitle = mine ? nil : letter?.title
        self.quote = quote?.text
    }

    // У больших писем разбор всех строк не должен задерживать набор ответа.
    nonisolated private static func read(_ letter: String, subject: String?, draft: String) async
        -> (source: String, questions: [String], deadline: DraftReview.Deadline?) {
        let source = MailReview.latestMessage(letter)
        let questions = MailReview.questions(inLatest: source, subject: subject)
        return (source, questions, DraftReview.unconfirmedDeadline(source: source, draft: draft))
    }

    func evaluate(model: AppModel, update: (MailReviewReport) -> Void) async -> MailReviewReport {
        let generation = model.ai.generation
        var report = preliminary
        var source = ""
        let ownText = signatureChanged ? "" : MailReview.latestMessage(draft)
        if let replyID {
            let letter: String?
            if let quote, !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                letter = quote
            } else {
                letter = await model.letterText(replyID)
            }
            guard !Task.isCancelled else { return report }
            if let letter {
                let context = await Self.read(letter, subject: originalTitle, draft: ownText)
                guard !Task.isCancelled else { return report }
                source = context.source
                report.deadline = context.deadline
                report.checkedSource = true
                // Сначала читаем всю последнюю реплику. Лимит модели не должен
                // скрывать вопросы в конце и срабатывать на старую переписку.
                report.points = context.questions.map {
                    .init(question: $0, match: .init(coverage: draft.isEmpty ? .missing : .unknown))
                }
            } else {
                report.notice = String(localized: "Исходное письмо не открылось. Сверьте ответ вручную.")
            }
        }
        guard !signatureChanged else {
            report.notice = String(localized: "Граница подписи неясна. Сверьте ответы вручную.")
            return report
        }
        guard !draft.isEmpty else { return report }
        if ownText == draft {
            let polished = DraftReview.polished(draft)
            let tentative = report.deadline == nil ? nil : MailAdvice.tentative(polished ?? draft)
            if let suggestion = tentative ?? polished {
                report.suggestion = .init(original: draft, text: suggestion, tentative: tentative != nil)
            }
        }
        if report.points.isEmpty, replyID != nil, source.isEmpty {
            if report.notice == nil { report.notice = String(localized: "В исходном письме нет текста для сравнения.") }
            return report
        }
        guard !ownText.isEmpty else { return report }
        guard model.aiEnabled, model.ai.problem == nil, model.ai.generation == generation else {
            if report.points.isEmpty {
                report.notice = String(localized: "Текст и оформление проверены без ИИ.")
            } else {
                report.notice = model.aiEnabled ? String(localized: "ИИ недоступен. Сверьте ответы вручную.")
                                                : String(localized: "ИИ выключен. Сверьте ответы вручную.")
            }
            return report
        }
        guard ownText.utf16.count <= MailModel.maxReplyText else {
            report.notice = String(localized: "Черновик слишком длинный для модели. Сверьте ответы вручную.")
            return report
        }
        guard !Task.isCancelled else { return report }
        // Базовые замечания уже полезны, даже пока модель поднимается.
        var local = report
        local.points = []
        local.checkedSource = false
        update(local)
        if report.points.isEmpty {
            let result = await model.ai.chat(MailAdvice.prompt(source: source, draft: ownText, compareTopics: model.ai.clarifyReview),
                                             purpose: "проверка смысла письма", temperature: 0,
                                             format: MailAdvice.format(reply: !source.isEmpty))
            guard case .success(let raw) = result, !Task.isCancelled,
                  let assessment = MailAdvice.assessment(raw, source: source, draft: ownText) else {
                report.notice = String(localized: "Не удалось оценить смысл письма. Доступны только местные подсказки.")
                return report
            }
            report.assessment = assessment
            report.excerpted = source.count > MailAdvice.maxSource
            return report
        }
        let batch = MailReview.batch(report.points.map(\.question))
        guard !batch.isEmpty else { return report }
        let result = await model.ai.chat(MailReview.prompt(questions: batch, draft: ownText, clarifyDeferral: model.ai.clarifyReview),
                                         purpose: "проверка письма", temperature: 0,
                                         format: MailReview.format(count: batch.count))
        guard case .success(let raw) = result, !Task.isCancelled else {
            report.notice = String(localized: "Модель не ответила. Сверьте ответы вручную.")
            return report
        }
        let matches = MailReview.matches(raw, questions: batch, draft: ownText)
        for (index, match) in matches.prefix(batch.count).enumerated() {
            report.points[index] = .init(question: batch[index], match: match)
        }
        return report
    }
}
