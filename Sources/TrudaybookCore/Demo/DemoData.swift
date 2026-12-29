import Foundation

/// Тестовые почта и календарь: интерфейс проверяется без аккаунтов и доступов.
///
/// Всё строится детерминированно от даты: один и тот же день выглядит
/// одинаково при каждом запуске, а правки (архив, перенос) живут в памяти.
public enum Demo {
    /// В двух ответах меняется только последний фрагмент, чтобы проверить
    /// пропущенный вопрос и напоминание о забытом файле независимо от модели.
    public static func reviewDraft(for sample: String) -> String {
        let answers = "Сумма сметы — 120 000 рублей. На встрече будут Анна и Игорь."
        switch sample {
        case "incomplete", "offline": return answers + " Файл во вложении."
        case "ready": return answers + " Встретиться в 15:00 мне удобно."
        case "compound": return "Проект ведёт Анна."
        case "partial": return "Срок уточню утром."
        case "status", "status-offline", "apply": return "спасибо мы исправим ошибку за спринт"
        case "status-safe": return "Спасибо! Пока ориентируемся на конец спринта. Точного срока исправления ошибки ещё нет."
        case "unrelated": return "В новой кофейне подают отличный морковный пирог с корицей."
        case "long": return "На встрече будут Игорь и Анна."
        case "new": return "Добрый день! Сумма сметы — [уточнить]. Файл во вложении."
        case "clarity": return "Условия по ссылке ниже.\nВ случае возникновения вопросов напишите мне."
        case "chat": return "Спасибо, посмотрю прототип сегодня."
        default: return ""
        }
    }

    /// Один и тот же длинный отчёт в цитате и в самом письме. Вопрос в конце
    /// важен только во втором случае, хотя оба раза он за пределами 12 000 знаков.
    private static let reviewLog = (1...140).map {
        "Проверка №\($0). После обновления страницы все строки таблицы остались на месте, порядок записей сохранился."
    }.joined(separator: "\n")

    fileprivate static func reviewMessage(for sample: String) -> String {
        switch sample {
        case "status", "status-safe", "status-offline", "unrelated", "apply":
            return """
                После переноса встречи в календаре остаются две копии события. Ошибку удалось повторить.
                Точные сроки исправления пока назвать не можем. Ориентир — конец спринта.

                От: Отдел тестирования <qa@example.test>
                Отправлено: 14 марта 2025 г. 10:30
                Кому: Группа разработки <dev@example.test>
                Тема: Проверка таблицы

                \(reviewLog)

                Когда пройдёт следующая проверка таблицы?
                """
        case "long": return reviewLog + "\n\nКто будет на встрече?"
        case "chat": return "Я обновила прототип главной страницы. Макет готов к обсуждению."
        case "compound": return "Кто ведёт проект и когда будет готов макет?"
        case "partial": return "Когда будет готов макет?"
        default:
            return """
                Добрый день!

                Какова сумма сметы?
                Кто будет на встрече?
                Вам удобно встретиться в 15:00?
                """
        }
    }

    /// Цифры, ссылка и пометка должны пережить любую команду правки.
    public static func writingSample(for action: ModelPrompts.Rewrite?) -> String {
        if action == .compose { return "лена / в 14:30 не могу, встреча с клиентом / давай в 16:00?" }
        if action == .friendly { return "Саша, убери второй баннер из макета. Нужна новая версия до 15:00." }
        return "Коллеги добрый день! Хотел бы вам еще раз напомнить о том что нам нужно будет подготовить к встрече три вещи: смету, график работ и список рисков. Пришлите пожалуста материалы до 14:30 на review@example.test. Сумма пока [уточнить]. Ссылка на проект https://example.test/plan"
    }

    /// Меняем только число соседних строк. У первой темы всегда четыре
    /// письма, в списке уже есть фрагменты, обращения к серверу исключены.
    public static func sampleFolder(rows: Int, now: Date) -> [TimelineItem] {
        let snippet = String(repeating: "Материалы для обсуждения на встрече. ", count: 10)
        return (0..<(rows + 3)).map { i in
            let topic = max(0, i - 3)
            let id = "probe-\(i)@company.test"
            let info = MailInfo(accountID: "demo", from: Demo.people[topic % Demo.people.count],
                                to: [Demo.me], cc: Array(Demo.people.prefix(4)), messageID: id,
                                inReplyTo: i < 3 ? "probe-3@company.test" : nil,
                                snippet: snippet, isRead: true, hasAttachments: i.isMultiple(of: 3))
            return TimelineItem(id: "mail:demo:probe-\(i)", title: "Обсуждение проекта \(topic)",
                                time: now.addingTimeInterval(-Double(i) * 3600), detail: .mail(info))
        }
    }

    public static func captureSample(_ name: String) -> String {
        switch name {
        case "interval": return "Обсудить смету завтра с 14:30 до 15:15. Анна — anna@example.com"
        case "ambiguous": return "Созвон по проекту в пятницу в 12:00 или в понедельник в 15:00"
        case "reminder": return "Перезвонить Александру завтра в 11"
        case "mail": return "Напиши Ивану ivan@example.com по поводу договора"
        case "note": return "Заметка: Идеи для созвона завтра\n\n- Обсудить сроки\n- Сверить смету с Анной"
        case "link": return "Встреча по проекту завтра в 14:00\nhttps://meet.google.com/abc-defg-hij"
        case "long": return String(repeating: "Сводка за неделю. Поручение для отдела продаж.\n", count: 40)
        default: return ""
        }
    }

    public static let me = Person(name: String(localized: "Я"), address: "me@company.test")

    public static let people: [Person] = [
        Person(name: String(localized: "Ольга Смирнова"), address: "olga.smirnova@company.test"),
        Person(name: String(localized: "Андрей Козлов"), address: "a.kozlov@company.test"),
        Person(name: String(localized: "Марина Лебедева"), address: "marina@company.test"),
        Person(name: String(localized: "Дмитрий Орлов"), address: "orlov@partner.test"),
        Person(name: String(localized: "Екатерина Волкова"), address: "e.volkova@partner.test"),
        Person(name: String(localized: "Бухгалтерия"), address: "buh@company.test"),
        Person(name: "Jira", address: "jira@company.test"),
        Person(name: String(localized: "Служба поддержки"), address: "support@service.test"),
        Person(name: "GitHub", address: "noreply@github.test"),
        Person(name: String(localized: "Игорь Петров"), address: "petrov@company.test"),
    ]

    static let subjects: [String] = [
        String(localized: "Согласование бюджета на IV квартал"),
        String(localized: "Re: Макеты главной страницы"),
        String(localized: "Отчёт по продажам за неделю"),
        String(localized: "[JIRA] PRJ-1423 назначена на вас"),
        String(localized: "Счёт на оплату № 5817"),
        String(localized: "Встреча с подрядчиком — перенос"),
        String(localized: "Договор: правки юристов"),
        String(localized: "Вопрос по интеграции API"),
        String(localized: "Приглашение на конференцию «Цифровой офис»"),
        String(localized: "Итоги планёрки"),
        String(localized: "Доступ к тестовому стенду"),
        String(localized: "Обновление политики отпусков"),
        String(localized: "Новая версия приложения 2.4"),
        String(localized: "Презентация для совета директоров"),
        String(localized: "Re: Сроки по второму этапу"),
        String(localized: "Заявка на командировку"),
        String(localized: "Ваш запрос № 88213 решён"),
        String(localized: "[GitHub] Pull request #512: исправление экспорта"),
    ]

    static let weekdaySlots: [(Int, Int)] = [
        (7, 48), (8, 12), (8, 35), (9, 1), (9, 2), (9, 4), (9, 5), (9, 7), (9, 41), (10, 5),
        (10, 22), (10, 47), (11, 3), (11, 36), (12, 10), (12, 14), (12, 51), (13, 28), (14, 2),
        (14, 9), (14, 40), (15, 15), (15, 48), (16, 20), (16, 26), (16, 31), (17, 5), (17, 44),
        (18, 30), (19, 12), (21, 40),
    ]
    static let weekendSlots: [(Int, Int)] = [(9, 30), (11, 10), (14, 45), (18, 20), (20, 5)]

    static func dayKey(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    static func days(from: Date, to: Date, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var day = calendar.startOfDay(for: from)
        while day < to {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    static func at(_ day: Date, _ hour: Int, _ minute: Int, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }
}

/// Предсказуемый генератор случайных чисел: день выглядит одинаково всегда.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: Int) {
        state = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Почта

public actor DemoMailProvider: MailProvider {
    public nonisolated let displayName: String
    public nonisolated let ownAddresses: Set<String>

    /// Ящик в идентификаторах писем: `mail:<ящик>:…`.
    public nonisolated let accountID: String
    private let me: Person
    /// Второй тестовый ящик получает свои письма: треть слотов, сдвинутых
    /// на несколько минут, и другие темы. Нужен, чтобы проверять работу
    /// с несколькими ящиками без настоящих.
    private let variant: Int
    private let clock: @Sendable () -> Date
    private let calendar: Calendar
    private let prototypeDay: Int?
    private let reviewSample: String?
    // У тестовых писем номер не меняется. Перенос из чата сохраняет и
    // заголовок, чтобы, например, ответ из «Отправленных» нашёлся в «Проектах».
    private var moves: [String: (folder: String, item: TimelineItem?)] = [:]
    private var answered: Set<String> = []
    private var readFlags: [String: Bool] = [:]
    private var trashed: Set<String> = []
    /// «Черновики» тестового ящика — в памяти, до выхода.
    private var drafts: [String: (item: TimelineItem, mail: OutgoingMail)] = [:]
    private var draftCount = 0

    public init(clock: @escaping @Sendable () -> Date, calendar: Calendar = .current,
                accountID: String = "demo", me: Person = Demo.me, variant: Int = 0, reviewSample: String? = nil) {
        self.clock = clock
        self.calendar = calendar
        self.accountID = accountID
        self.me = me
        self.variant = variant
        self.reviewSample = reviewSample
        let now = clock()
        prototypeDay = variant == 0 && !calendar.isDateInWeekend(now) ? Demo.dayKey(now, calendar: calendar) : nil
        displayName = variant == 0 ? String(localized: "Тестовая почта") : (me.address ?? accountID)
        ownAddresses = Set([me.normalizedAddress].compactMap { $0 })
    }

    /// Ответ с телефона есть только у исходно отвеченного письма. Если добавить
    /// сюда отметку из send, на каждый настоящий ответ появится ещё и выдуманный.
    private func generated(from: Date, to: Date, now: Date) -> [TimelineItem] {
        let today = calendar.startOfDay(for: now)
        return Demo.days(from: from, to: to, calendar: calendar).flatMap { day in
            generate(day: day, today: today)
        }
        .filter { $0.time >= from && $0.time < to && $0.time <= now && !trashed.contains($0.id) }
    }

    public func messages(from: Date, to: Date) -> [TimelineItem] {
        let now = clock()
        let incoming = generated(from: from, to: to, now: now).map { item in
            guard case .mail(var info) = item.detail else { return item }
            var item = item
            if let read = readFlags[item.id] { info.isRead = read }
            info.isAnsweredOnServer = answered.contains(item.id) || (info.isAnsweredOnServer && item.time.addingTimeInterval(1800) <= now)
            // Ушедшее из Входящих остаётся на таймлайне, но не в самой папке.
            let oldAnswer = info.isAnsweredOnServer && item.time < now.addingTimeInterval(-7 * 86_400)
            info.mailboxID = moves[item.id]?.folder ?? (oldAnswer ? "Archive" : "INBOX")
            info.movedAway = info.mailboxID != "INBOX"
            item.detail = .mail(info)
            return item
        }
        let returned = moves.values.compactMap { move -> TimelineItem? in
            guard move.folder == "INBOX", let item = move.item, item.id.hasPrefix("mail:\(accountID):sent-"),
                  !trashed.contains(item.id), item.time >= from, item.time < to else { return nil }
            return located(item, in: move.folder)
        }
        return incoming + returned
    }

    public func setRead(_ read: Bool, itemID: String) { readFlags[itemID] = read }

    public func markAllRead(inFolder folderID: String) {
        for item in messages(inFolder: folderID, limit: .max) { readFlags[item.id] = true }
    }

    public func body(of itemID: String) -> MailBody {
        setRead(true, itemID: itemID)
        return peekBody(of: itemID)
    }

    public func cachedExcerpt(of itemID: String) async -> String? {
        guard MailItemID.account(of: itemID) == accountID, !trashed.contains(itemID) else { return nil }
        return String(demoBody(itemID).plainText.prefix(1024))
    }

    public func peekBody(of itemID: String) -> MailBody {
        demoBody(itemID)
    }

    private func demoBody(_ itemID: String) -> MailBody {
        if let draft = drafts.values.first(where: { $0.item.id == itemID })?.mail {
            return MailBody(html: draft.html, text: draft.text, attachments: draft.attachments)
        }
        if let message = sent[itemID] { return message.body }
        if let reviewSample, itemID.hasPrefix("mail:\(accountID):"), !itemID.hasPrefix("mail:\(accountID):sent-"),
           !itemID.hasSuffix("-invite"), !itemID.hasSuffix("-cancel") {
            return MailBody(text: Demo.reviewMessage(for: reviewSample))
        }
        if itemID == "mail:\(accountID):project-brief", let text = exampleText(for: itemID) {
            let html = """
                <p>\(text)</p>
                <p><strong>&#128680; \(String(localized: "План проекта на неделю"))</strong></p>
                <table border="1" cellpadding="6" style="border-collapse: collapse">
                <thead><tr><th>\(String(localized: "Задача"))</th><th>\(String(localized: "Срок"))</th><th>\(String(localized: "Статус"))</th></tr></thead>
                <tbody><tr><td>\(String(localized: "Календарь"))</td><td>\(String(localized: "Сегодня"))</td><td><em>\(String(localized: "В работе"))</em></td></tr></tbody>
                </table>
                <p><a href="https://example.test/plan">\(String(localized: "Подробнее"))</a></p>
                <div class="signature"><p>— \(Demo.people[0].display)</p></div>
                """
            return MailBody(html: html, text: text)
        }
        if let text = exampleText(for: itemID) { return MailBody(text: text) }
        if itemID.hasSuffix("-invite") { return invitationBody() }
        if itemID.hasSuffix("-cancel") { return cancellationBody() }
        let seed = itemID.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF_FFFF }
        var random = SeededGenerator(seed: seed)
        let paragraphs = [
            String(localized: "Добрый день!"),
            String(localized: "Высылаю материалы, о которых договаривались. Посмотрите, пожалуйста, до конца недели — нам важно успеть согласовать всё до планирования."),
            String(localized: "Если по срокам что-то не получается, напишите, перенесём. Основные вопросы собрал ниже."),
            String(localized: "1. Бюджет на подрядчиков.\n2. Сроки второго этапа.\n3. Кто отвечает за приёмку."),
            String(localized: "Спасибо!"),
        ]
        let text = paragraphs.joined(separator: "\n\n")
        // Содержимое — короткий текст: вложение можно сохранить и открыть.
        let sample = Data(String(localized: "Тестовое вложение Trudaybook\n").utf8)
        let attachments = Bool.random(using: &random)
            ? [MailBody.Attachment(name: String(localized: "Материалы.txt"), size: sample.count, mimeType: "text/plain", data: sample),
               MailBody.Attachment(name: String(localized: "Смета проекта.csv"), size: sample.count, mimeType: "text/csv", data: sample)]
            : []
        guard Int.random(in: 0..<3, using: &random) == 0 else {
            return MailBody(text: text, attachments: attachments)
        }
        // Часть писем — HTML с картинкой из сети: на них видно, что внешние
        // загрузки по умолчанию заблокированы. Вторая картинка — из самого
        // письма (так `MIME` вставляет `cid:`): её открывают щелчком.
        // Ссылка — как вставленная из Jira в тёмной теме: с тёмным фоном в
        // разметке (`MailBodyView.linkStyle` его снимает).
        let html = """
            <html><body style="font-family: -apple-system, Helvetica; font-size: 14px; color: #222;">
            <p><img src="https://images.example.test/banner.png" width="480" height="80" alt="Баннер рассылки"></p>
            \(paragraphs.map { "<p>\($0.replacingOccurrences(of: "\n", with: "<br>"))</p>" }.joined())
            <p><img src="data:image/png;base64,\(DemoCalendar.inlinePicture)" width="192" height="64" alt="Схема"></p>
            <p>Задача: <span style="background-color: rgb(29, 33, 37); color: rgb(87, 157, 255);"><a href="https://jira.example.test/browse/DEMO-42">https://jira.example.test/browse/DEMO-42</a></span></p>
            <p style="color:#888;font-size:12px">Это письмо отправлено автоматически. <a href="https://example.test/unsubscribe">Отписаться</a></p>
            </body></html>
            """
        return MailBody(html: html, text: text, attachments: attachments)
    }

    public func archive(_ itemID: String) {
        // У исходящего нет копии на таймлайне, из которой можно восстановить заголовок.
        let sentItem = itemID.hasPrefix("mail:\(accountID):sent-")
            ? messages(inFolder: "Sent", limit: .max).first { $0.id == itemID } : nil
        moves[itemID] = ("Archive", moves[itemID]?.item ?? sentItem)
    }

    public func moveMessage(_ item: TimelineItem, to folderID: String) async throws -> TimelineItem? {
        guard MailItemID.account(of: item.id) == accountID, item.mail?.accountID == accountID,
              !trashed.contains(item.id), !drafts.values.contains(where: { $0.item.id == item.id }),
              folderDefinitions.contains(where: { $0.id == folderID && $0.role != .drafts }) else {
            throw MoveError.unsupported
        }
        let moved = located(item, in: folderID)
        moves[item.id] = (folderID, moved)
        return moved
    }

    private func located(_ item: TimelineItem, in folderID: String) -> TimelineItem {
        guard case .mail(var info) = item.detail else { return item }
        info.mailboxID = folderID
        info.movedAway = false
        if let read = readFlags[item.id] { info.isRead = read }
        if answered.contains(item.id) { info.isAnsweredOnServer = true }
        var result = item
        result.detail = .mail(info)
        return result
    }

    public func trash(_ itemID: String) {
        trashed.insert(itemID)
    }

    /// В тестовом ящике письмо в архиве и во Входящих — под одним номером:
    /// вернуть — значит снять «в архиве» и «отвечено».
    public func moveToInbox(_ itemID: String, messageID: String?) {
        let item = moves[itemID]?.item ?? messages(inFolder: "Archive", limit: .max).first { $0.id == itemID }
        moves[itemID] = ("INBOX", item)
        answered.remove(itemID)
    }

    public func send(_ mail: OutgoingMail, replyingTo itemID: String?) {
        if let itemID { answered.insert(itemID) }
        let id = "mail:\(accountID):sent-\(sent.count)"
        let item = TimelineItem(
            id: id,
            title: mail.subject,
            time: clock(),
            detail: .mail(MailInfo(accountID: accountID, from: me, to: mail.to, cc: mail.cc,
                                   messageID: "\(id)@company.test", references: mail.references, inReplyTo: mail.inReplyTo,
                                   snippet: String(mail.text.prefix(120)), isRead: true, hasAttachments: !mail.attachments.isEmpty))
        )
        sent[id] = (item, MailBody(html: MessageBuilder.htmlDocument(of: mail), text: MessageBuilder.plainText(of: mail),
                                   attachments: mail.attachments + mail.inlineImages))
    }

    private var sent: [String: (item: TimelineItem, body: MailBody)] = [:]

    private func exampleText(for id: String) -> String? {
        if id == "mail:\(accountID):project-brief", let address = me.address {
            return String(localized: "@\(address), посмотри план перед встречей.")
        }
        if let day = prototypeDay {
            switch id {
            case "mail:\(accountID):\(day)-4":
                return String(localized: "Какой вариант оставим в прототипе — с меню сверху или слева?")
            case "mail:\(accountID):sent-\(day)-4":
                return String(localized: "Давай слева. Так названия разделов будут видны целиком.")
            case "mail:\(accountID):\(day)-8":
                return String(localized: "Готово! Обновила прототип. Покажу команде на встрече в 11:00.")
            default: break
            }
        }
        return id.hasPrefix("mail:\(accountID):sent-") ? String(localized: "Спасибо за материалы! Посмотрю до пятницы.") : nil
    }

    public func folders() -> [MailFolder] {
        folderDefinitions.map { folder in
            var folder = folder
            let items = messages(inFolder: folder.id, limit: .max)
            folder.counts = .init(unread: items.count { $0.mail?.isRead == false }, total: items.count)
            return folder
        }
    }

    private var folderDefinitions: [MailFolder] {
        [
            MailFolder(id: "INBOX", name: String(localized: "Входящие"), role: .inbox),
            MailFolder(id: "Sent", name: String(localized: "Отправленные"), role: .sent),
            MailFolder(id: "Drafts", name: String(localized: "Черновики"), role: .drafts),
            MailFolder(id: "Archive", name: String(localized: "Архив"), role: .archive),
            MailFolder(id: "Spam", name: String(localized: "Спам"), role: .junk),
            MailFolder(id: "Work/Projects", name: String(localized: "Проекты"), role: .other, path: String(localized: "Работа / Проекты")),
            // Несколько архивов, как бывает в Exchange: выбор в настройках.
            MailFolder(id: "Archive2025", name: String(localized: "Архив 2025"), role: .other),
            MailFolder(id: "Work/Archive", name: String(localized: "Архив"), role: .other, path: String(localized: "Работа / Архив")),
        ]
    }

    public func messages(inFolder folderID: String, limit: Int) -> [TimelineItem] {
        let now = clock()
        let since = now.addingTimeInterval(-7 * 86_400)
        let items: [TimelineItem]
        switch folderID {
        case "INBOX":
            items = messages(from: since, to: now.addingTimeInterval(60)).filter { $0.mail?.movedAway != true }
        case "Archive":
            // Ответы за текущую неделю уже есть во Входящих. Дубль с тем же
            // номером в архиве показал бы в чате две разные папки.
            items = messages(from: now.addingTimeInterval(-14 * 86_400), to: now.addingTimeInterval(60))
                .filter { $0.mail?.mailboxID == "Archive" }
        case "Sent":
            // Ответы на отвеченные письма — как будто их отправили с телефона.
            let week = generated(from: since, to: now, now: now)
            items = sent.values.map(\.item) + week.compactMap { original -> TimelineItem? in
                let time = original.time.addingTimeInterval(1800)
                guard time <= now, let info = original.mail, info.isAnsweredOnServer else { return nil }
                let id = original.id.replacingOccurrences(of: "mail:\(accountID):", with: "mail:\(accountID):sent-")
                return TimelineItem(
                    id: id,
                    title: ReplyBuilder.replySubject(original.title),
                    time: time,
                    detail: .mail(MailInfo(accountID: accountID, from: me, to: [info.from], messageID: "\(id)@company.test",
                                           references: info.references + [info.messageID].compactMap { $0 }, inReplyTo: info.messageID,
                                           snippet: exampleText(for: id) ?? "", isRead: true))
                )
            }
        case "Drafts":
            items = drafts.values.map(\.item)
        case "Work/Archive":
            let id = "mail:\(accountID):project-brief"
            items = [TimelineItem(id: id, title: String(localized: "План проекта на неделю"),
                                  time: calendar.startOfDay(for: now),
                                  detail: .mail(MailInfo(accountID: accountID, from: Demo.people[0], to: [me],
                                                         messageID: "\(id)@company.test", isRead: false)))]
        default:
            items = []
        }
        let moved = moves.values.compactMap { $0.folder == folderID ? $0.item : nil }
        let original = items.filter { moves[$0.id]?.item == nil }
        let result = (original + moved).filter { !trashed.contains($0.id) }
            .sorted { $0.time > $1.time }.prefix(limit)
        return result.map { located($0, in: folderID) }
    }

    public func localMessages() async -> [TimelineItem] {
        var result: [TimelineItem] = []
        var seen = Set<String>()
        for folder in folderDefinitions {
            guard !Task.isCancelled else { return [] }
            for item in messages(inFolder: folder.id, limit: 500) where item.mail?.movedAway != true {
                if seen.insert(item.id).inserted { result.append(item) }
            }
        }
        return result
    }

    public func search(_ text: String, inFolder folderID: String?, fullText: Bool) -> [TimelineItem] {
        let query = MailSearchQuery(text)
        guard !query.isEmpty else { return [] }
        let pool = (folderID.map { [$0] } ?? folderDefinitions.map(\.id))
            .flatMap { messages(inFolder: $0, limit: 500) }
        return pool.filter { item in
            query.matches(item)
                || (fullText && !query.serverText.isEmpty && query.matchesFields(item)
                    && (item.mail?.snippet.lowercased().contains(query.serverText.lowercased()) ?? false))
        }
    }

    public func refresh() {}

    /// Черновик тестового ящика: новая версия — новое письмо в папке,
    /// прежняя уходит, как на сервере.
    public func saveDraft(_ mail: OutgoingMail) -> String {
        if let old = mail.draftHandle { drafts[old] = nil }
        draftCount += 1
        let handle = "draft-\(draftCount)"
        var stored = mail
        stored.draftHandle = handle
        let item = TimelineItem(
            id: "mail:\(accountID):\(handle)", title: mail.subject, time: clock(),
            detail: .mail(MailInfo(accountID: accountID, from: me, to: mail.to, cc: mail.cc,
                                   references: mail.references, inReplyTo: mail.inReplyTo,
                                   snippet: String(mail.text.prefix(120)), isRead: true)))
        drafts[handle] = (item, stored)
        return handle
    }

    public func deleteDraft(_ handle: String) {
        drafts[handle] = nil
    }

    public func draftHandle(of itemID: String) -> String? {
        drafts.first { $0.value.item.id == itemID }?.key
    }

    /// Ответ на тестовое приглашение — никуда не уходит.
    public func respond(to itemID: String, invitation: Invitation, response: InvitationResponse, comment: String?) {}

    /// Приглашение на сегодня 15:30–16:30 — поверх тестовой встречи
    /// «1:1 с Андреем» (15:00–16:00): видно, как показывается занятость.
    private func invitationBody() -> MailBody {
        let today = calendar.startOfDay(for: clock())
        let start = today.addingTimeInterval(15.5 * 3600)
        let stamp = { (date: Date) -> String in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return formatter.string(from: date)
        }
        let ics = [
            "BEGIN:VCALENDAR", "METHOD:REQUEST", "BEGIN:VEVENT",
            "UID:demo-arch-committee", "SEQUENCE:0",
            "DTSTART:\(stamp(start))", "DTEND:\(stamp(start.addingTimeInterval(3600)))",
            String(localized: "SUMMARY:Архитектурный комитет"), String(localized: "LOCATION:Переговорная «Москва»"),
            "ORGANIZER;CN=\"\(Demo.people[1].name ?? "")\":mailto:\(Demo.people[1].address ?? "")",
            String(localized: "ATTENDEE;CN=\"Я\";PARTSTAT=NEEDS-ACTION:mailto:\(me.address ?? "")"),
            "END:VEVENT", "END:VCALENDAR",
        ].joined(separator: "\r\n")
        return MailBody(text: String(localized: "Коллеги, приглашаю обсудить архитектуру второго этапа.\n\nПовестка: хранилище, интеграции, сроки."),
                        calendar: ics)
    }

    /// Отмена сегодняшнего «Созвона с подрядчиком» (11:30) — видно, как
    /// отменённая встреча зачёркнута и как её убрать из календаря.
    private func cancellationBody() -> MailBody {
        let today = calendar.startOfDay(for: clock())
        let start = today.addingTimeInterval(11.5 * 3600)
        let stamp = { (date: Date) -> String in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return formatter.string(from: date)
        }
        let ics = [
            "BEGIN:VCALENDAR", "METHOD:CANCEL", "BEGIN:VEVENT",
            "UID:demo-vendor-call", "SEQUENCE:1", "STATUS:CANCELLED",
            "DTSTART:\(stamp(start))", "DTEND:\(stamp(start.addingTimeInterval(45 * 60)))",
            String(localized: "SUMMARY:Созвон с подрядчиком"),
            "ORGANIZER;CN=\"\(Demo.people[3].name ?? "")\":mailto:\(Demo.people[3].address ?? "")",
            "END:VEVENT", "END:VCALENDAR",
        ].joined(separator: "\r\n")
        return MailBody(text: String(localized: "Коллеги, созвон переносится на следующую неделю — эту встречу отменяю."),
                        calendar: ics)
    }

    public func setChangeHandler(_ handler: @escaping @Sendable () -> Void) {}

    private func generate(day: Date, today: Date) -> [TimelineItem] {
        let key = Demo.dayKey(day, calendar: calendar)
        var random = SeededGenerator(seed: key &+ variant &* 7_919)
        let weekend = calendar.isDateInWeekend(day)
        let allSlots = weekend ? Demo.weekendSlots : Demo.weekdaySlots
        let slots = variant == 0
            ? allSlots
            : allSlots.enumerated().filter { $0.offset % 3 == variant % 3 }.map { ($0.element.0, min(59, $0.element.1 + 11)) }
        let isToday = day == today

        // Сегодня в первом ящике — приглашение на встречу: видно карточку
        // с календарём дня и кнопками ответа.
        let invitation: [TimelineItem] = isToday && variant == 0 ? [TimelineItem(
            id: "mail:\(accountID):\(key)-invite",
            title: String(localized: "Приглашение: Архитектурный комитет"),
            time: Demo.at(day, 9, 12, calendar: calendar),
            detail: .mail(MailInfo(accountID: accountID, from: Demo.people[1], to: [me],
                                   messageID: "\(key)-invite@company.test",
                                   snippet: String(localized: "Приглашаю обсудить архитектуру второго этапа"),
                                   isRead: false, isInvitation: true))
        )] : []

        // И отмена сегодняшнего созвона с подрядчиком.
        let cancellation: [TimelineItem] = isToday && variant == 0 && !calendar.isDateInWeekend(day) ? [TimelineItem(
            id: "mail:\(accountID):\(key)-cancel",
            title: String(localized: "Отменено: Созвон с подрядчиком"),
            time: Demo.at(day, 9, 20, calendar: calendar),
            detail: .mail(MailInfo(accountID: accountID, from: Demo.people[3], to: [me],
                                   messageID: "\(key)-cancel@company.test",
                                   snippet: String(localized: "Созвон переносится на следующую неделю"),
                                   isRead: false, isInvitation: true))
        )] : []

        return invitation + cancellation + slots.enumerated().map { index, slot in
            let sender = Demo.people[Int.random(in: 0..<Demo.people.count, using: &random)]
            let subject = Demo.subjects[Int.random(in: 0..<Demo.subjects.count, using: &random)]
            // Старые письма в основном уже отвечены — с телефона или из другого
            // клиента, — сегодняшние почти все ждут.
            let answeredChance = isToday ? 0.1 : 0.8
            let answeredOnServer = Double.random(in: 0..<1, using: &random) < answeredChance
            // Каждое пятое — рассылка на многих: виден перенос имён в «Копии».
            let copies = index % 5 == 0
                ? Array(Demo.people.prefix(8))
                : Bool.random(using: &random) ? [Demo.people[Int.random(in: 0..<Demo.people.count, using: &random)]] : []
            let id = "mail:\(accountID):\(key)-\(index)"
            // Два обычных слота и ответ с телефона составляют одну переписку.
            // Случайные числа уже выбраны, остальные примеры не меняются.
            if key == prototypeDay, let text = exampleText(for: id) {
                let subject = String(localized: "Прототип главной страницы")
                let first = index == 4
                let chain = first ? [] : ["mail:\(accountID):\(key)-4@company.test", "mail:\(accountID):sent-\(key)-4@company.test"]
                return TimelineItem(
                    id: id, title: first ? subject : ReplyBuilder.replySubject(subject),
                    time: Demo.at(day, slot.0, slot.1, calendar: calendar),
                    detail: .mail(MailInfo(accountID: accountID, from: Demo.people[0], to: [me],
                                           messageID: "\(id)@company.test", references: chain, inReplyTo: chain.last,
                                           snippet: text, isRead: first, isAnsweredOnServer: first))
                )
            }
            return TimelineItem(
                id: id,
                title: subject,
                time: Demo.at(day, slot.0, slot.1, calendar: calendar),
                detail: .mail(MailInfo(
                    accountID: accountID,
                    from: sender,
                    // Иногда я только в копии — видно метку «Копия» в списке.
                    to: index % 6 == 3 ? [Demo.people[(index + 1) % Demo.people.count]] : [me],
                    cc: (index % 6 == 3 ? [me] : []) + copies.filter { $0 != sender },
                    messageID: "\(id)@company.test",
                    snippet: String(localized: "Добрый день! Высылаю материалы, о которых договаривались…"),
                    isRead: !isToday || index % 3 == 0,
                    isAnsweredOnServer: answeredOnServer,
                    hasAttachments: index % 4 == 1,
                    // Отправитель отметил важность — в списке значок высокого приоритета.
                    senderPriority: index % 5 == 2 ? .high : nil,
                    // Метки по правилу: у поддержки — заголовки рассылки,
                    // Jira — робот.
                    isBulk: sender.address == "support@service.test",
                    isAutomatic: sender.address == "jira@company.test"
                ))
            )
        }
    }
}

// MARK: - Календарь

@MainActor
public final class DemoCalendar: CalendarProvider {
    public var accessProblem: String? { nil }
    public var onChange: (() -> Void)?
    public var hiddenCalendarIDs: Set<String> = []

    public func calendars() -> [CalendarSourceInfo] {
        [
            CalendarSourceInfo(id: String(localized: "demo-cal-Работа"), title: String(localized: "Работа"), color: Self.work, kind: .events,
                               group: String(localized: "Exchange напрямую · me@company.test"), supportsAttendees: true,
                               groupSymbol: "building.2.crop.circle"),
            CalendarSourceInfo(id: String(localized: "demo-cal-Личное"), title: String(localized: "Личное"), color: Self.personal, kind: .events, group: "iCloud",
                               groupSymbol: "icloud"),
            CalendarSourceInfo(id: String(localized: "demo-cal-Дни рождения"), title: String(localized: "Дни рождения"), color: Self.personal, kind: .events,
                               group: String(localized: "Дни рождения из Контактов"), isWritable: false, groupSymbol: "gift"),
            CalendarSourceInfo(id: String(localized: "demo-list-Работа"), title: String(localized: "Работа"), color: Self.tasks, kind: .reminders, group: "iCloud",
                               groupSymbol: "icloud"),
            CalendarSourceInfo(id: String(localized: "demo-list-Личное"), title: String(localized: "Личное"), color: RGB(0.55, 0.36, 0.96), kind: .reminders,
                               group: "iCloud", groupSymbol: "icloud"),
        ]
    }

    private func isVisible(_ item: TimelineItem) -> Bool {
        switch item.detail {
        case .event(let info): return !hiddenCalendarIDs.contains("demo-cal-\(info.calendarTitle)")
        case .reminder(let info): return !hiddenCalendarIDs.contains("demo-list-\(info.listTitle)")
        case .mail: return true
        }
    }

    private let clock: () -> Date
    private let calendar: Calendar
    private var moved: [String: Date] = [:]
    private var completed: Set<String> = []
    /// Напоминания, брошенные в шапку дня, — на весь тот день.
    private var allDay: [String: Date] = [:]
    /// Правки в памяти: встреча дня (`имя-день`) и серия (`имя`).
    private var overrides: [String: EventDraft] = [:]
    private var seriesOverrides: [String: EventDraft] = [:]
    private var deleted: Set<String> = []
    /// Мой ответ на встречу, данный в этом запуске.
    private var responses: [String: Attendee.Response] = [:]
    /// Серия удалена начиная с этого дня.
    private var deletedSeries: [String: Date] = [:]
    private var created: [(id: Int, draft: EventDraft)] = []
    private var createdReminders: [(id: Int, draft: ReminderDraft)] = []
    public var creationCounts: (events: Int, reminders: Int) { (created.count, createdReminders.count) }

    nonisolated static let work = RGB(0.23, 0.48, 0.95)
    nonisolated static let personal = RGB(0.24, 0.68, 0.42)
    nonisolated static let tasks = RGB(0.96, 0.58, 0.16)

    public init(clock: @escaping () -> Date, calendar: Calendar = .current) {
        self.clock = clock
        self.calendar = calendar
    }

    public func requestAccess() async {}

    public func items(from: Date, to: Date) async -> [TimelineItem] {
        // Берём с запасом по неделе в обе стороны: перенесённая встреча
        // могла приехать из другого дня.
        let start = from.addingTimeInterval(-7 * 86_400)
        let end = to.addingTimeInterval(7 * 86_400)
        return Demo.days(from: start, to: end, calendar: calendar)
            .flatMap(generate(day:))
            // Многодневное — и в днях после первого, как в EventKit.
            .filter { $0.overlaps(from: from, to: to) && isVisible($0) }
    }

    public func overdueReminders(before date: Date) async -> [TimelineItem] {
        await items(from: date.addingTimeInterval(-30 * 86_400), to: date)
            .filter { $0.kind == .reminder && $0.reminder?.isCompleted == false }
    }

    /// Описание «Обзора квартального плана» с оформлением и картинкой из сети —
    /// чтобы в тестовом режиме было видно плашку «Картинки не загружены».
    /// Повестка длинная — длиннее панели: на ней видно, что описание
    /// листается вместе с панелью.
    public func richDescription(of item: TimelineItem) async throws -> MailBody? {
        guard Self.baseKey(of: item.id)?.hasPrefix("review-") == true else { return nil }
        let sections = ["Итоги III квартала", "Цели на IV квартал", "Риски по срокам", "Бюджет", "Найм", "Разное"]
        let agenda = sections.enumerated().map { index, title in
            "<p><b>\(index + 1). \(title)</b></p><ul><li>докладчик — руководитель направления</li><li>10 минут на доклад, 5 на вопросы</li><li>решение фиксируем в протоколе</li></ul>"
        }.joined()
        return MailBody(html: """
            <html><body style="font: 13px -apple-system, sans-serif">
            <p><b>Повестка</b></p>
            \(agenda)
            <p><img src="data:image/png;base64,\(Self.inlinePicture)" width="192" height="64" alt="Схема"></p>
            <p><img src="https://example.com/q3-chart.png" width="320" height="160" alt="График выручки"></p>
            </body></html>
            """)
    }

    /// Картинка 96×32 — полоски на синем, в тело письма и описание встречи.
    nonisolated static let inlinePicture = "iVBORw0KGgoAAAANSUhEUgAAAGAAAAAgCAIAAABiouoDAAABOUlEQVR42u3XN1qCURSEYZYjKIIiKIIiKK4Jc845ophzzi5CMCAYEAwIBgQD7kDn/v3tLCzmPF851dsdVYbrSFSBvOpKr7rKhzTVPk3NMcqsPRHVnWbVKzWcaRuRX9vkz24+F7WggK41oGsLIn17UN9xgXI6L0VdV7ndSj3Xhl4UMvSF8vpvRAMobBwMG4ciyDQcMY3covzRO5H7vmBMafzB7EFR80S0cPJRNIVilumYZSaOrLNx69wTKpp/Fi28FC8qLb3allHCtpIoWX0TraGkfT1p30ghx2bKsfWOSrc/RDufZbtKe1/OfZR2HqTLD79VBCIQgQhEIAIRiEAEItCfAP1ITgYk28uAZHsZkGwvA5LtCUQgAhGIQAQiEIEIRCACEeg/A/FZJRCBCEQgAhGIQAQiEIEA9AtJb1I7bUPaJAAAAABJRU5ErkJggg=="

    public func move(_ item: TimelineItem, to start: Date) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        moved[key] = start
        allDay[key] = nil
        onChange?()
    }

    public func setAllDay(_ item: TimelineItem, on day: Date) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        moved[key] = nil
        allDay[key] = calendar.startOfDay(for: day)
        onChange?()
    }

    public func setCompleted(_ item: TimelineItem, _ done: Bool) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        if done { completed.insert(key) } else { completed.remove(key) }
        onChange?()
    }

    // MARK: - Создание и правка (в памяти)

    public func owns(itemID: String) -> Bool {
        itemID.hasPrefix("event:demo-") || itemID.hasPrefix("reminder:demo-")
    }

    public func owns(calendarID: String) -> Bool {
        calendarID.hasPrefix("demo-")
    }

    public func draft(for item: TimelineItem) async throws -> EventDraft {
        guard let info = item.event else { throw CalendarError.notFound }
        let name = Self.seriesName(of: item.id)
        if let key = Self.baseKey(of: item.id), key.hasPrefix("new-"), let number = Int(key.dropFirst(4).split(separator: "-").first ?? ""),
           let found = created.first(where: { $0.id == number }) {
            var draft = found.draft
            draft.start = item.time
            draft.end = item.end ?? item.time
            return draft
        }
        return EventDraft(
            title: item.title, start: item.time, end: item.end ?? item.time, isAllDay: item.isAllDay,
            location: info.location ?? "", notes: info.notes ?? "", calendarID: "demo-cal-\(info.calendarTitle)",
            attendees: info.attendees.filter { !$0.isMe }.map(\.person),
            recurrence: info.isRecurring ? (name == "standup" ? .weekdaysOnly : RecurrenceRule(frequency: .weekly)) : nil,
            isRecurringSeries: info.isRecurring
        )
    }

    public func create(_ draft: EventDraft) async throws {
        created.append((created.count + 1, draft))
        onChange?()
    }

    public func update(_ item: TimelineItem, to draft: EventDraft, scope: RecurrenceScope) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        if key.hasPrefix("new-"), let number = Int(key.dropFirst(4).split(separator: "-").first ?? ""),
           let index = created.firstIndex(where: { $0.id == number }) {
            created[index].draft = draft
        } else if scope == .thisEvent || item.event?.isRecurring != true {
            overrides[key] = draft
        } else {
            seriesOverrides[Self.seriesName(of: item.id)] = draft
        }
        onChange?()
    }

    public func delete(_ item: TimelineItem, scope: RecurrenceScope) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        if key.hasPrefix("new-"), let number = Int(key.dropFirst(4).split(separator: "-").first ?? "") {
            created.removeAll { $0.id == number }
        } else if scope == .thisEvent || item.event?.isRecurring != true {
            deleted.insert(key)
        } else {
            deletedSeries[Self.seriesName(of: item.id)] = scope == .all ? .distantPast : calendar.startOfDay(for: item.time)
        }
        onChange?()
    }

    public func decline(_ item: TimelineItem) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        deleted.insert(key)
        onChange?()
    }

    /// Пересылка в тестовом календаре — как у Exchange, но никуда не уходит.
    public func forward(_ item: TimelineItem, to people: [Person], comment: String?) async throws {
        guard Self.baseKey(of: item.id) != nil else { throw CalendarError.notFound }
    }

    /// Как Exchange: отказ убирает встречу, предложение времени — «под вопросом».
    public func respond(_ item: TimelineItem, response: InvitationResponse, comment: String?, proposed: DateInterval?) async throws {
        guard let key = Self.baseKey(of: item.id) else { throw CalendarError.notFound }
        switch response {
        case .decline where proposed == nil: deleted.insert(key)
        case .accept: responses[key] = .accepted
        case .tentative, .decline: responses[key] = .tentative
        }
        onChange?()
    }

    public func createReminder(_ draft: ReminderDraft) async throws {
        createdReminders.append((createdReminders.count + 1, draft))
        onChange?()
    }

    /// `event:demo-standup-20260923@…` → `standup`.
    static func seriesName(of id: String) -> String {
        guard let key = baseKey(of: id) else { return "" }
        return key.split(separator: "-").first.map(String.init) ?? key
    }

    static func baseKey(of id: String) -> String? {
        if id.hasPrefix("event:demo-"), let at = id.lastIndex(of: "@") {
            return String(id[id.index(id.startIndex, offsetBy: "event:demo-".count)..<at])
        }
        if id.hasPrefix("reminder:demo-") {
            return String(id.dropFirst("reminder:demo-".count))
        }
        return nil
    }

    /// Выпадает ли созданная встреча на этот день — с учётом повтора.
    private func occurs(_ draft: EventDraft, on day: Date) -> Bool {
        let first = calendar.startOfDay(for: draft.start)
        guard day >= first else { return false }
        guard let rule = draft.recurrence else { return day == first }
        if case .until(let last) = rule.end, day > last { return false }
        let days = calendar.dateComponents([.day], from: first, to: day).day ?? 0
        switch rule.frequency {
        case .daily: return days % rule.interval == 0
        case .weekly:
            let weekdays = rule.weekdays.isEmpty ? [calendar.component(.weekday, from: first)] : rule.weekdays
            return weekdays.contains(calendar.component(.weekday, from: day)) && (days / 7) % rule.interval == 0
        case .monthly: return calendar.component(.day, from: day) == calendar.component(.day, from: first)
        case .yearly:
            return calendar.dateComponents([.month, .day], from: day) == calendar.dateComponents([.month, .day], from: first)
        }
    }

    private func generate(day: Date) -> [TimelineItem] {
        let key = Demo.dayKey(day, calendar: calendar)
        let today = calendar.startOfDay(for: clock())
        let weekday = calendar.component(.weekday, from: day)
        let people = Demo.people
        var result: [TimelineItem] = []

        func event(_ name: String, _ hour: Int, _ minute: Int, minutes: Int, title: String,
                   calendarTitle: String = String(localized: "Работа"), color: RGB = DemoCalendar.work,
                   organizer: Person? = Demo.me, attendees: [Person] = [], link: String? = nil,
                   notes: String? = nil, recurring: Bool = false, myResponse: Attendee.Response = .accepted) {
            let baseKey = "\(name)-\(key)"
            if deleted.contains(baseKey) { return }
            if let cut = deletedSeries[name], day >= cut { return }
            let edit = overrides[baseKey] ?? seriesOverrides[name]
            var title = title
            var minutes = minutes
            var start = moved[baseKey] ?? Demo.at(day, hour, minute, calendar: calendar)
            if let edit {
                title = edit.title
                let parts = calendar.dateComponents([.hour, .minute], from: edit.start)
                start = moved[baseKey] ?? Demo.at(day, parts.hour ?? hour, parts.minute ?? minute, calendar: calendar)
                minutes = Int(edit.duration / 60)
            }
            // Встречу сделали событием на весь день — она уходит в полосу над шкалой.
            let whole = edit?.isAllDay == true
            if whole {
                start = day
                minutes = 24 * 60
            }
            let mine = organizer == nil || organizer == Demo.me || attendees.isEmpty
            let guests = attendees.map { Attendee(person: $0, response: .accepted) }
                + (attendees.isEmpty ? [] : [Attendee(person: Demo.me, response: responses[baseKey] ?? myResponse, isMe: true)])
            result.append(TimelineItem(
                id: "event:demo-\(baseKey)@\(Int(start.timeIntervalSince1970))",
                title: title,
                time: start,
                end: start.addingTimeInterval(Double(minutes) * 60),
                isAllDay: whole,
                color: color,
                detail: .event(EventInfo(
                    calendarTitle: calendarTitle,
                    location: link == nil ? nil : String(localized: "Онлайн"),
                    notes: notes,
                    link: link.flatMap(URL.init(string:)).flatMap { MeetingLink.extract(url: $0, location: nil, notes: nil) },
                    organizer: attendees.isEmpty ? nil : organizer,
                    attendees: guests,
                    canReschedule: mine,
                    isRecurring: recurring,
                    recurrenceSummary: recurring ? RecurrenceRule.weekdaysOnly.summary(start: start) : nil,
                    calendarID: "demo-cal-\(calendarTitle)",
                    canEdit: mine
                ))
            ))
        }

        // Созданные в этом запуске: в свой день и, если повторяются, в дни повтора.
        for (number, draft) in created where occurs(draft, on: day) {
            let parts = calendar.dateComponents([.hour, .minute], from: draft.start)
            let start = draft.isAllDay ? day : Demo.at(day, parts.hour ?? 9, parts.minute ?? 0, calendar: calendar)
            let calendarTitle = draft.calendarID.map { String($0.dropFirst("demo-cal-".count)) } ?? String(localized: "Работа")
            result.append(TimelineItem(
                id: "event:demo-new-\(number)-\(key)@\(Int(start.timeIntervalSince1970))",
                title: draft.title.isEmpty ? String(localized: "Новая встреча") : draft.title,
                time: start,
                end: start.addingTimeInterval(draft.duration),
                isAllDay: draft.isAllDay,
                color: calendarTitle == String(localized: "Личное") ? Self.personal : Self.work,
                detail: .event(EventInfo(
                    calendarTitle: calendarTitle,
                    location: draft.location.isEmpty ? nil : draft.location,
                    notes: draft.notes.isEmpty ? nil : draft.notes,
                    link: MeetingLink.extract(url: nil, location: draft.location, notes: draft.notes),
                    organizer: draft.attendees.isEmpty ? nil : Demo.me,
                    attendees: draft.attendees.map { Attendee(person: $0, response: .pending) }
                        + (draft.attendees.isEmpty ? [] : [Attendee(person: Demo.me, response: .accepted, isMe: true)]),
                    isRecurring: draft.recurrence != nil,
                    recurrenceSummary: draft.recurrence?.summary(start: draft.start),
                    calendarID: draft.calendarID
                ))
            ))
        }
        for (number, draft) in createdReminders {
            guard let due = draft.due, calendar.isDate(due, inSameDayAs: day) else { continue }
            let list = draft.listID.flatMap { id in calendars().first { $0.id == id && $0.kind == .reminders } }
            result.append(TimelineItem(
                id: "reminder:demo-new\(number)-\(key)",
                title: draft.title.isEmpty ? String(localized: "Напоминание") : draft.title,
                time: draft.hasTime ? due : day,
                isAllDay: !draft.hasTime,
                color: list?.color ?? Self.tasks,
                detail: .reminder(ReminderInfo(listTitle: list?.title ?? String(localized: "Работа"), notes: draft.notes, hasTime: draft.hasTime))
            ))
        }

        func reminder(_ name: String, _ hour: Int?, title: String, list: String = String(localized: "Работа"),
                      doneIfPast: Bool = true) {
            let baseKey = "\(name)-\(key)"
            if deleted.contains(baseKey) { return }
            // Брошенное в шапку другого дня переезжает туда — как в EventKit.
            let whole = allDay[baseKey] != nil || (hour == nil && moved[baseKey] == nil)
            let due = allDay[baseKey] ?? (whole ? day : moved[baseKey] ?? Demo.at(day, hour ?? 0, 0, calendar: calendar))
            let isDone = completed.contains(baseKey) || (doneIfPast && day < today)
            result.append(TimelineItem(
                id: "reminder:demo-\(baseKey)",
                title: title,
                time: due,
                isAllDay: whole,
                color: Self.tasks,
                detail: .reminder(ReminderInfo(
                    listTitle: list,
                    isCompleted: isDone,
                    hasTime: !whole
                ))
            ))
        }

        let isWeekend = calendar.isDateInWeekend(day)
        if !isWeekend {
            event("standup", 9, 30, minutes: 15, title: String(localized: "Планёрка"),
                  attendees: Array(people[0...2]) + [people[9]],
                  link: "https://telemost.yandex.ru/j/12345678901234",
                  notes: String(localized: "Ежедневная планёрка команды. Каждый — две минуты: что сделал, что мешает."),
                  recurring: true)
            event("review", 11, 0, minutes: 60, title: String(localized: "Обзор квартального плана"),
                  organizer: people[0], attendees: [people[0], people[1], people[2]],
                  link: "https://company.zoom.us/j/9988776655",
                  notes: String(localized: "Повестка:\n— итоги III квартала\n— цели на IV квартал\n— риски по срокам"),
                  myResponse: .pending)
            event("vendor", 11, 30, minutes: 45, title: String(localized: "Созвон с подрядчиком"),
                  attendees: [people[3], people[4]],
                  link: "https://teams.microsoft.com/l/meetup-join/19%3ameeting",
                  notes: String(localized: "Обсудить сроки второго этапа и приёмку."))
            event("lunch", 13, 0, minutes: 60, title: String(localized: "Обед"), calendarTitle: String(localized: "Личное"), color: Self.personal,
                  organizer: nil)
            if weekday == 2 || weekday == 4 || weekday == 6 {
                event("oneonone", 15, 0, minutes: 60, title: String(localized: "1:1 с Андреем"), attendees: [people[1]])
            }
            event("design", 17, 30, minutes: 30, title: String(localized: "Ревью дизайна"),
                  organizer: people[2], attendees: [people[2], people[9]],
                  link: "https://meet.google.com/abc-defg-hij", myResponse: .tentative)

            reminder("report", 12, title: String(localized: "Отправить отчёт в бухгалтерию"))
            reminder("vitamins", 8, title: String(localized: "Выпить витамины"), list: String(localized: "Личное"))
        }
        if weekday == 4 {
            // Событие на весь день — у него нет места на шкале, оно в полосе над ней.
            result.append(TimelineItem(
                id: "event:demo-birthday-\(key)@\(Int(day.timeIntervalSince1970))",
                title: String(localized: "День рождения Марины"),
                time: day,
                end: calendar.date(byAdding: .day, value: 1, to: day),
                isAllDay: true,
                color: Self.personal,
                detail: .event(EventInfo(calendarTitle: String(localized: "Дни рождения"), canReschedule: false, canEdit: false, canDecline: false))
            ))
        }
        if let start = calendar.date(byAdding: .day, value: 2, to: today), day == start {
            // Отпуск на 8 дней — в полосе «на весь день» каждого своего дня.
            result.append(TimelineItem(
                id: "event:demo-vacation-\(key)@\(Int(day.timeIntervalSince1970))",
                title: String(localized: "Отпуск"),
                time: day,
                end: calendar.date(byAdding: .day, value: 8, to: day),
                isAllDay: true,
                color: Self.personal,
                detail: .event(EventInfo(calendarTitle: String(localized: "Личное"), canReschedule: false, canEdit: false,
                                         canDecline: false, uid: "demo-vacation"))
            ))
        }
        if day == today {
            reminder("bank", 15, title: String(localized: "Позвонить в банк"), list: String(localized: "Личное"))
            reminder("groceries", nil, title: String(localized: "Купить продукты"), list: String(localized: "Личное"))
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), day == yesterday {
            reminder("internet", 18, title: String(localized: "Оплатить счёт за интернет"), list: String(localized: "Личное"), doneIfPast: false)
        }
        if let earlier = calendar.date(byAdding: .day, value: -3, to: today), day == earlier {
            reminder("pass", 10, title: String(localized: "Продлить пропуск в офис"), doneIfPast: false)
        }
        return result
    }
}

// MARK: - Планирование

/// Выдуманная занятость коллег и адресная книга из тестовых людей —
/// чтобы планировщик можно было проверить без Exchange.
public final class DemoScheduling: SchedulingService {
    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func availability(of addresses: [String], from: Date, to: Date) async throws -> [String: PersonAvailability] {
        var result: [String: PersonAvailability] = [:]
        for address in addresses {
            if !address.hasSuffix("company.test"), !address.hasSuffix("partner.test") {
                result[address] = PersonAvailability(problem: String(localized: "не найден в адресной книге компании"))
                continue
            }
            var busy: [BusyInterval] = []
            for day in Demo.days(from: from, to: to, calendar: calendar) where !calendar.isDateInWeekend(day) {
                let seed = address.unicodeScalars.reduce(Demo.dayKey(day, calendar: calendar)) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
                var random = SeededGenerator(seed: seed)
                var hour = 9.0 + Double(Int.random(in: 0...3, using: &random)) * 0.5
                while hour < 18 {
                    let length = [0.5, 1, 1, 1.5, 2][Int.random(in: 0..<5, using: &random)]
                    let kind: BusyInterval.Kind = Int.random(in: 0..<6, using: &random) == 0 ? .tentative : .busy
                    let start = day.addingTimeInterval(hour * 3600)
                    busy.append(BusyInterval(start: start, end: start.addingTimeInterval(length * 3600), kind: kind,
                                             subject: Demo.subjects[Int.random(in: 0..<Demo.subjects.count, using: &random)]))
                    hour += length + [0.5, 1, 1.5, 2.5][Int.random(in: 0..<4, using: &random)]
                }
            }
            result[address] = PersonAvailability(busy: busy, workday: 9 * 60...18 * 60)
        }
        return result
    }

    public func searchDirectory(_ text: String) async throws -> [Person] {
        let needle = text.lowercased()
        return Demo.people.filter {
            ($0.name ?? "").lowercased().contains(needle) || ($0.address ?? "").lowercased().contains(needle)
        }
    }
}

extension Demo {
    /// Выдуманная погода на три недели вокруг `now` — для тестового режима
    /// и снимков. Одна и та же при каждом запуске: день решает всё.
    /// Письмо из карточки ассистента — для снимка окна письма (`--compose-window`).
    public static let assistantLetter = (
        to: [Person(name: "Дмитрий Орлов", address: "orlov@partner.test")],
        subject: "Бюджет",
        text: "Дмитрий, добрый день!\nБюджет посмотрю завтра."
    )

    /// Кто звонит в тестовом режиме (`--incoming-call`).
    public static let phoneCaller = (number: "+79161234567", name: "Ольга Смирнова")

    /// Номера и журнал звонков тестового телефона — от «сейчас».
    public static func phoneBook(now: Date) -> PhoneBook {
        let contacts = [
            PhoneContact(number: "+79161234567", name: "Ольга Смирнова", favorite: true),
            PhoneContact(number: "205", name: "Дмитрий Орлов", favorite: true),
            PhoneContact(number: "230", name: "Бухгалтерия"),
            PhoneContact(number: "+74951112233", name: "Подрядчик — офис"),
            PhoneContact(number: "240", name: "Склад"),
        ]
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let calls = [
            CallRecord(number: "205", direction: .incoming, outcome: .missed, start: ago(18)),
            CallRecord(number: "+79161234567", direction: .outgoing, outcome: .answered, start: ago(52), duration: 312),
            CallRecord(number: "+79035550101", name: "Курьер", direction: .incoming, outcome: .answered, start: ago(95), duration: 47),
            CallRecord(number: "230", direction: .outgoing, outcome: .busy, start: ago(140)),
            CallRecord(number: "+74951112233", direction: .incoming, outcome: .declined, start: ago(60 * 20)),
            CallRecord(number: "240", direction: .outgoing, outcome: .answered, start: ago(60 * 26), duration: 128),
        ]
        return PhoneBook(contacts: contacts, calls: calls)
    }

    public static func weather(around now: Date, calendar: Calendar) -> WeekWeather {
        let today = calendar.startOfDay(for: now)
        let codes = [0, 2, 3, 61, 80, 1, 3, 45, 0, 63, 2, 3, 71, 1]
        var days: [WeekWeather.Day] = []
        var hours: [WeekWeather.Hour] = []
        for offset in -10...10 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let key = dayKey(day, calendar: calendar)
            let code = codes[abs(key) % codes.count]
            let base = 9 + Double(abs(key) % 7)
            let rainy = [51, 61, 63, 80].contains(code)
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            days.append(WeekWeather.Day(date: String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0),
                                        code: code, max: base + 6, min: base - 2, precipitation: rainy ? 70 : 10))
            for hour in 0..<24 {
                guard let time = calendar.date(byAdding: .hour, value: hour, to: day) else { continue }
                // Теплее всего к трём часам дня.
                let warmth = cos(Double(hour - 15) / 24 * 2 * .pi)
                let wet = rainy && (11...17).contains(hour)
                hours.append(WeekWeather.Hour(time: time, temperature: base + 2 + 4 * warmth,
                                              code: wet ? code : (hour < 7 || hour > 20 ? 0 : min(code, 3)),
                                              precipitation: wet ? 60 + hour : 5))
            }
        }
        return WeekWeather(updated: now, place: String(localized: "Москва"), days: days, hours: hours)
    }
}

extension Demo {
    /// Заметки рабочих дней вокруг `now` — для проверки итогов недели и
    /// месяца. Как пишет человек: протоколы встреч, решения, дела.
    public static func dayNotes(around now: Date, calendar: Calendar) -> [String: String] {
        let texts = [
            """
            Обзор квартального плана
            Протокол:
            • Бюджет на рекламу режем на 10%, деньги — в поддержку
            • Ольга готовит новый прогноз к пятнице
            ☑ Отправить Андрею цифры по продажам
            """,
            """
            Созвон с партнёром (Дмитрий Орлов)
            Протокол:
            • Договор продлеваем на год, скидка 5%
            • Юристы смотрят правки до среды
            ☐ Напомнить про счёт за сентябрь
            """,
            """
            Ревью дизайна
            Протокол:
            • Новый экран входа принят, тёмную тему доделать
            • Марина собирает отзывы пользователей
            Мысль: вынести настройки уведомлений в отдельный раздел
            """,
            """
            Весь день — отчёт для правления
            • Отчёт отправлен
            • Вопрос о найме двух разработчиков — перенесли на следующую неделю
            """,
            """
            Планёрка
            Протокол:
            • Релиз 2.4 — в понедельник
            • Андрей в отпуске с 5 по 12 октября
            ☐ Согласовать замену на время отпуска
            """,
        ]
        let today = calendar.startOfDay(for: now)
        var notes: [String: String] = [:]
        for offset in -30...0 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  !calendar.isDateInWeekend(day) else { continue }
            let key = dayKey(day, calendar: calendar)
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            notes[String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)] =
                texts[abs(key) % texts.count]
        }
        return notes
    }
}

extension Demo {
    /// Сводка для виджетов — для предпросмотра без приложения и для галереи
    /// виджетов, пока Trudaybook ещё ни разу её не записал.
    public static func widgetSnapshot(now: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        let day = calendar.startOfDay(for: now)
        // От «сейчас», а не от часов дня: в галерее вечером пример не должен
        // быть пустым. Первая встреча — через 45 минут с ближайшей четверти.
        let base = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 900).rounded(.up) * 900)
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            base.addingTimeInterval(Double(hour * 60 + minute) * 60 - 11 * 3600 + 45 * 60)
        }
        return WidgetSnapshot(
            updated: now,
            events: [
                .init(id: "demo-e0", title: String(localized: "День рождения Марины"), start: day, end: day.addingTimeInterval(86_400),
                      isAllDay: true, location: nil, color: "#34C759"),
                .init(id: "demo-e1", title: String(localized: "Обзор квартального плана"), start: at(11), end: at(12),
                      isAllDay: false, location: String(localized: "Переговорная 3"), color: "#3B82F6"),
                .init(id: "demo-e2", title: String(localized: "Созвон с подрядчиком"), start: at(13, 30), end: at(14, 15),
                      isAllDay: false, location: nil, color: "#3B82F6"),
                .init(id: "demo-e3", title: String(localized: "1:1 с Андреем"), start: at(15), end: at(16),
                      isAllDay: false, location: nil, color: "#AF52DE"),
                .init(id: "demo-e4", title: String(localized: "Ревью дизайна"), start: at(17, 30), end: at(18),
                      isAllDay: false, location: String(localized: "Онлайн"), color: "#FF9500"),
            ],
            reminders: [
                .init(id: "demo-r1", title: String(localized: "Отправить отчёт в бухгалтерию"), due: at(12), done: false),
                .init(id: "demo-r2", title: String(localized: "Позвонить в банк"), due: at(15), done: false),
                .init(id: "demo-r3", title: String(localized: "Купить продукты"), due: nil, done: false),
            ],
            unresolved: 12, important: 3,
            letters: [
                .init(id: "demo-m1", from: String(localized: "Ольга Смирнова"), subject: String(localized: "Согласование бюджета на IV квартал"),
                      time: at(9, 4), important: true),
                .init(id: "demo-m2", from: String(localized: "Андрей Козлов"), subject: String(localized: "Re: Макеты главной страницы"),
                      time: at(9, 2), important: true),
                .init(id: "demo-m3", from: String(localized: "Игорь Петров"), subject: String(localized: "Вопрос по интеграции API"),
                      time: at(9, 1), important: false),
            ],
            weather: .init(code: 2, temperature: 14, max: 17, min: 9))
    }
}
