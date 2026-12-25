import AppKit
import Testing
@testable import TrudaybookCore

@Suite("Проверка письма перед отправкой")
struct MailChecksTests {
    @Test("Мелкий текст в подписи не мешает чтению самого письма")
    func smallPrint() {
        let body = "Макет готов. Посмотрите, пожалуйста, до пятницы."
        let text = NSMutableAttributedString(string: body + "\n\nПодпись с длинной служебной информацией")
        let range = NSRange(location: 0, length: body.utf16.count)
        text.addAttribute(.font, value: NSFont.systemFont(ofSize: 9), range: NSRange(location: 0, length: text.length))
        #expect(MailChecks.smallPrint(in: text, range: range) == .smallPrint(range))
        text.addAttribute(.font, value: NSFont.systemFont(ofSize: 13), range: range)
        #expect(MailChecks.smallPrint(in: text, range: range) == nil)
    }

    private func issues(_ body: String, attachments: Bool = false, labels: [String] = []) -> [MailChecks.Issue] {
        MailChecks.issues(body: body, subject: "План", hasRecipients: true, hasAttachments: attachments, linkLabels: labels)
    }

    @Test("Сначала отсутствующие поля, в цитате не ищем проблем отправителя")
    func emptyDraft() {
        let result = MailChecks.issues(body: "  \r\n > Отчёт во вложении. [уточнить]", subject: " \u{a0}\t",
                                      hasRecipients: false, hasAttachments: false, linkLabels: [])
        #expect(result == [.missingRecipients, .missingSubject, .emptyBody])
        #expect(issues("Да.\n> Прикрепляю отчёт.") == [])
    }

    @Test("Вложение обещано сейчас, напоминание одно даже при повторах")
    func attachments() {
        for body in ["Смета во вложении.", "Прикладываю договор.", "В прикреплённом файле отчёт.",
                     "Прикрепляю счёт. Договор прилагается.", "Приложила файл, проверьте его завтра.",
                     "For your review, please find attached the proposal.", "I’ve attached a PDF.",
                     "The estimate is attached.", "请查收附件。", "已附上合同。"] {
            #expect(issues(body) == [.missingAttachment])
            #expect(issues(body, attachments: true).isEmpty)
        }
        #expect(issues("Во вложении смета. Ссылка https://example.org.") == [.missingAttachment])
    }

    @Test("Отрицание, будущая отправка, просьба и ссылка вместо вложения")
    func noAttachmentNeeded() {
        for body in ["Я не прикрепляю файл.", "Файла во вложении нет.", "Прикреплю договор позже.",
                     "Пришлите документ во вложении?", "В вашем письме во вложении был другой отчёт.",
                     "Приложили усилия.", "В приложении есть поиск.", "Отправляю файл по ссылке.",
                     "Прикрепляю ссылку на отчёт.", "Договор во вложении будет завтра.", "Не отправляю файл.",
                     "Отправляю файл завтра.", "Смету во вложении пришлю.",
                     "I can't see the attached file.", "I haven't attached anything.", "I will attach it later.",
                     "Please attach the report.", "Please see your attachment.", "No files are attached.",
                     "请稍后查看附件。", "未附上文件。", "附件是链接。"] {
            #expect(issues(body).isEmpty)
        }
        #expect(issues("Направляю файл «План проекта».", labels: ["План проекта"]).isEmpty)
    }

    @Test("Оставляем ровно тот текст, который виден в письме")
    func placeholders() {
        #expect(issues("📌 Сумма [Уточнить  срок], [дата], [дата]. Имя {{name}}.") ==
                [.placeholder("[Уточнить  срок]"), .placeholder("[дата]"), .placeholder("{{name}}")])
        #expect(issues("[your decision] [deadline] [amount] [to confirm]") ==
                [.placeholder("[your decision]"), .placeholder("[deadline]"), .placeholder("[amount]"), .placeholder("[to confirm]")])
        #expect(issues("收件人【请填写姓名】，日期[待确认]。") == [.placeholder("【请填写姓名】"), .placeholder("[待确认]")])
        #expect(issues("[x] Исправлены [QA-123], [TODO-543] и [42]. См. [ссылка](https://example.org)").isEmpty)
    }

    @Test("Только подписи настоящих ссылок, без повторов и потери регистра")
    func links() {
        #expect(issues("Нажмите здесь. Click here! 点击此处", labels: ["здесь", "здесь", "Click here", "点击此处"]) ==
                [.vagueLink("здесь"), .vagueLink("Click here"), .vagueLink("点击此处")])
        #expect(issues("Здесь новая версия. Скачать план", labels: ["Скачать план", "here"]).isEmpty)
    }

    @Test("Ссылка обещана, адреса в письме нет")
    func missingLink() {
        #expect(issues("План по  ссылке ниже. Вот ссылка:") == [.missingLink("по  ссылке ниже")])
        #expect(issues("Вот ссылка на встречу.\nКонтакт team@example.org") == [.missingLink("Вот ссылка")])
        #expect(issues("Here’s the link to the form.") == [.missingLink("Here’s the link")])
        #expect(issues("请查看以下链接。") == [.missingLink("以下链接")])
        #expect(issues("Вот ссылка на план", labels: ["план"]).isEmpty)
        for text in ["Вот ссылка:\nhttps://example.org/plan", "The link below:\nexample.org/plan",
                     "链接如下：www.example.org", "Пришлите ссылку.", "Добавьте текст по ссылке ниже.",
                     "Не переходите по ссылке ниже.", "Please send the link below.", "请提供以下链接。",
                     "Ссылку пришлю завтра.", "Вот ссылка?", "Спасибо.\n> Вот ссылка"] {
            #expect(issues(text).isEmpty)
        }
    }

    @Test("Варианты попроще сохраняют регистр и не требуют изменения соседних слов")
    func simpler() {
        #expect(issues("В случае  возникновения вопросов позвоните. Просим осуществить оплату до мая.") ==
                [.simpler("В случае  возникновения вопросов", "Если появятся вопросы"),
                 .simpler("осуществить оплату", "оплатить")])
        #expect(issues("In the event that it rains, call. In the event that it snows, call.") ==
                [.simpler("In the event that", "If")])
        #expect(issues("如有任何疑问，请联系我。请进行确认。") == [.simpler("如有任何疑问", "如有疑问"), .simpler("请进行确认", "请确认")])
        #expect(issues("Прошу осуществить оплату счёта. «В случае возникновения вопросов» было в письме.").isEmpty)
        #expect(issues("Необходимо осуществить оплату за доставку.").isEmpty)
        #expect(issues("Осуществить оплату.\nAt the present time.\n请进行确认。").count == 2)
    }

    @Test("Длинный фрагмент можно найти в исходнике, замечания не перекрываются")
    func readability() {
        let long = String(repeating: "Одно  слово ", count: 21) + "в конце."
        #expect(issues("Да. \(long) Всё.") == [.longSentence(long)])
        let chinese = String(repeating: "文字", count: 45) + "。"
        #expect(issues(chinese) == [.longSentence(chinese)])
        let paragraph = long + String(repeating: " Ещё одно предложение.", count: 25)
        #expect(issues(paragraph) == [.longParagraph(paragraph)])
        #expect(issues(String(repeating: "Это одна короткая строка.\n", count: 60)).isEmpty)
        #expect(issues("См. https://example.org/" + String(repeating: "docs/", count: 120)).isEmpty)
    }
}
