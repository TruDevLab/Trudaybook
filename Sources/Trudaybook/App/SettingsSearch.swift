import Foundation
import TrudaybookCore

/// При выборе карточки прокручиваем к её локализованному заголовку
/// (SettingsCard.id). В результатах нет недоступных настроек ящика.
struct SettingsResult: Identifiable {
    typealias Tab = SettingsWindow.Tab
    let tab: Tab
    let card: String?
    var title: String { card ?? tab.title }
    var id: String { tab.rawValue + "/" + (card ?? "") }

    static func find(_ text: String, hasAccounts: Bool, currentShortcut: CaptureShortcut?) -> [Self] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var results: [(rank: Int, result: Self)] = []
        func add(_ tab: Tab, _ card: String?, _ aliases: String = "") {
            let item = SettingsResult(tab: tab, card: card)
            let title = item.title
            let labels = title + " " + aliases
            let full = labels + " " + tab.title
            guard words.allSatisfy({ full.localizedStandardContains($0) }),
                  words.contains(where: { labels.localizedStandardContains($0) }) else { return }
            let rank = title.localizedCaseInsensitiveCompare(query) == .orderedSame ? 0
                : title.localizedStandardContains(query) ? 1 : 2
            results.append((rank, item))
        }

        let shortcuts = (CaptureShortcut.presets + [currentShortcut ?? .standard])
            .map { $0.combo.display }.joined(separator: " ")
        for tab in Tab.allCases { add(tab, nil) }
        add(.general, String(localized: "Главный экран"), String(localized: "сегодня дашборд старт таймлайн дня")
            + " " + String(localized: "совет дня советы подсказки"))
        add(.general, String(localized: "Язык"), String(localized: "язык приложения русский английский китайский"))
        add(.general, String(localized: "Обучение"), String(localized: "помощь начать знакомство пример"))
        add(.general, String(localized: "Сочетания клавиш"), String(localized: "команды быстрый поиск найти создать ⌘O"))
        add(.capture, String(localized: "Сочетание клавиш"), String(localized: "горячие клавиши сочетания клавиш клавиатура комбинация выделение") + " " + shortcuts)
        add(.capture, String(localized: "Текст из других программ"), String(localized: "универсальный доступ обход защиты системы и приложений разрешения конфиденциальность службы выделение"))
        add(.capture, String(localized: "Проверка захвата"), String(localized: "выделить пример проверить текст"))
        add(.appearance, String(localized: "Размер интерфейса"), String(localized: "шрифт масштаб текст"))
        add(.appearance, String(localized: "Фон приложения"), String(localized: "тема сияние небо сезон анимация"))
        add(.appearance, String(localized: "Виджеты на рабочем столе"))
        add(.appearance, String(localized: "Кнопки панели"), String(localized: "панель инструментов"))
        add(.updates, String(localized: "Версия и проверка обновлений"))
        add(.updates, String(localized: "Что уходит наружу"))
        if !hasAccounts {
            add(.mail, String(localized: "Подключить почту"), String(localized: "ящик аккаунт сервер пароль IMAP SMTP Exchange"))
        } else {
            add(.mail, String(localized: "Почтовые ящики"), String(localized: "добавить ящик аккаунт пароль подпись подключить IMAP SMTP Exchange"))
        }
        add(.mail, String(localized: "Вид почты"), String(localized: "мессенджер чат группировка по собеседникам подписи в чате картинки"))
        add(.mail, String(localized: "Список писем"), String(localized: "плотность группы даты диалоги копия метки"))
        add(.mail, String(localized: "Прочитанность писем"), String(localized: "прочтение задержка конверт непрочитанные"))
        add(.mail, String(localized: "Счётчики папок"), String(localized: "счётчики папок непрочитанные все письма"))
        add(.mail, String(localized: "Свайпы в списке писем"), String(localized: "жесты трекпад"))
        if hasAccounts {
            add(.mail, String(localized: "Новые письма и ответы"), String(localized: "подпись в ответах отправитель отдельное окно"))
            add(.mail, String(localized: "Папки в списке писем"), String(localized: "вкладки порядок"))
            add(.mail, String(localized: "Кнопка «В архив»"), String(localized: "папка архива"))
        }
        add(.mail, String(localized: "Почта по умолчанию"))
        add(.autoReply, nil, String(localized: "нет на месте отпуск отсутствие вне организации"))
        add(.notifications, String(localized: "Уведомления о встречах"), String(localized: "звук начало встречи полноэкранный отложить"))
        add(.notifications, String(localized: "Новые письма"), String(localized: "уведомления о почте оповещения"))
        add(.notifications, String(localized: "Куда отправлять уведомления"), String(localized: "центр уведомлений вырез Trunook") + " " + String(localized: "Во всплывающем окне Trudaybook"))
        add(.notifications, String(localized: "Содержание и звук"), String(localized: "предпросмотр отправитель тема"))
        add(.calendars, String(localized: "Календари на таймлайне"), String(localized: "цвет календаря видимость"))
        add(.calendars, String(localized: "Напоминания на таймлайне"), String(localized: "списки напоминаний"))
        add(.calendars, String(localized: "Новые встречи и напоминания"), String(localized: "длительность календарь по умолчанию"))
        add(.calendars, String(localized: "Таймлайн"), String(localized: "рабочий день часы шкала"))
        add(.calendars, String(localized: "Строка меню"), String(localized: "значок календаря клавиши ⌃⌥⌘J"))
        add(.calendars, String(localized: "Погода"), String(localized: "город прогноз"))
        add(.calendars, String(localized: "Подключение к встречам"), String(localized: "автоподключение созвон Zoom Teams"))
        add(.calendars, String(localized: "Телемост"))
        add(.calendars, String(localized: "Мои ссылки на созвон"))
        add(.calendars, String(localized: "Календарь по умолчанию"))
        add(.notes, String(localized: "Папки заметок"), String(localized: "папка заметок каталог файлы ежедневные Markdown"))
        add(.notes, String(localized: "Названия заметок"), String(localized: "заголовок ИИ"))
        add(.notes, String(localized: "Шаблоны заметок"), String(localized: "шаблон ежедневные произвольные Markdown"))
        add(.phone, String(localized: "Телефон SIP"))
        add(.phone, String(localized: "Учётная запись"), String(localized: "АТС логин пароль регистрация сервер SIP TLS"))
        add(.phone, String(localized: "Звонок"), String(localized: "звук микрофон динамик"))
        add(.phone, String(localized: "Журнал"))
        add(.phone, "Trunook")
        add(.ai, String(localized: "Движок"), "Ollama Qwen3 GGUF " + String(localized: "Встроенный"))
        add(.ai, String(localized: "Модель"), String(localized: "локальная модель ассистент"))
        add(.ai, String(localized: "ИИ в Trudaybook"), String(localized: "разметка пересказ ассистент"))
        add(.ai, String(localized: "Подсказывать продолжение письма при вводе"), "Tab Esc " + String(localized: "подсказки автодополнение текста"))
        add(.mcp, String(localized: "Локальный доступ к почте"), String(localized: "Почта"))
        add(.mcp, String(localized: "Локальный доступ к календарю"), String(localized: "Календарь"))
        add(.mcp, String(localized: "Подключение клиентов"), String(localized: "агенты Codex Claude Orca"))
        add(.trunook, String(localized: "Связь"), String(localized: "вырез интеграция"))
        add(.trunook, String(localized: "Что показывать"))
        add(.trunook, String(localized: "Сводка и фокус"))

        var seen = Set<String>()
        return results.sorted { $0.rank < $1.rank }.map(\.result).filter { seen.insert($0.id).inserted }
    }
}
