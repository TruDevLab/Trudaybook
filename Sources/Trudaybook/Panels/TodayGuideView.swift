import SwiftUI
import TrudaybookCore

struct TodayGuideView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.controlActiveState) private var windowState
    let hasPhone: Bool
    @ViewState private var displayedTip: TodayGuide.Tip?

    var body: some View {
        VStack(spacing: 0) {
            if let setup = model.todayGuide.setup(now: model.now, calendar: model.calendar,
                                                  hasMail: !model.accounts.isEmpty, hasPhone: hasPhone) {
                setupCard(setup)
            } else if model.todayGuide.tipsEnabled, let tip = displayedTip {
                let content = content(for: tip)
                card(symbol: content.symbol, title: String(localized: "Совет дня"), text: content.text,
                     closeLabel: String(localized: "Скрыть совет на сегодня"), close: { displayedTip = nil }) {
                    Button(content.button) {
                        displayedTip = nil
                        content.action()
                    }
                }
                .onDisappear { displayedTip = nil }
            }
        }
        // Службы могут создать окно в фоне. Считаем показ только в активном
        // окне и оставляем карточку до ухода с «Сегодня».
        .onChange(of: windowState, initial: true) { _, state in
            guard state == .key, displayedTip == nil else { return }
            displayedTip = model.visitToday()
        }
    }

    private func setupCard(_ setup: TodayGuide.Setup) -> some View {
        let text = switch setup {
        case .both: String(localized: "Важные письма и пропущенные звонки появятся рядом со встречами и напоминаниями.")
        case .mail: String(localized: "Закрепляйте письма булавкой, чтобы они появлялись в «Сегодня».")
        case .phone: String(localized: "Подключите телефон по SIP, чтобы перезванивать прямо из «Сегодня».")
        }
        return card(symbol: "person.crop.circle.badge.plus", title: String(localized: "С чего начать"), text: text,
                    closeLabel: String(localized: "Скрыть предложение настройки"), close: { model.todayGuide.dismissSetup() }) {
            if setup != .phone {
                Button { SettingsWindow.show(model: model, tab: .mail) } label: {
                    Label("Подключить почту…", systemImage: "envelope")
                }
            }
            if setup != .mail {
                Button { SettingsWindow.show(model: model, tab: .phone) } label: {
                    Label("Настроить телефон…", systemImage: "phone")
                }
            }
        }
    }

    private func card(symbol: String, title: String, text: String, closeLabel: String,
                      close: @escaping () -> Void, @ViewBuilder actions: () -> some View) -> some View {
        let message = VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        let buttons = HStack(spacing: Space.md) { actions() }.fixedSize()
        return HStack(spacing: Space.lg) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.accentColor)
                .frame(width: ControlMetrics.primaryAction, height: ControlMetrics.primaryAction)
                .background(Circle().fill(Fill.accentFaint))
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.lg) {
                    message.frame(idealWidth: 290, maxWidth: .infinity, alignment: .leading)
                    buttons
                }
                VStack(alignment: .leading, spacing: Space.md) {
                    message
                    ViewThatFits(in: .horizontal) {
                        buttons
                        VStack(alignment: .leading, spacing: Space.sm) { actions() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: close) { HeaderIcon(symbol: "xmark", tint: Palette.secondaryText) }
                .buttonStyle(.borderless)
                .labelHelp(closeLabel)
        }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.lg)
        .controlGlass(in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .padding(.horizontal, Space.page)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.lg)
    }

    private struct TipContent {
        let symbol: String
        let text: String
        let button: String
        let action: () -> Void
    }

    private func content(for tip: TodayGuide.Tip) -> TipContent {
        switch tip {
        case .search:
            TipContent(symbol: "magnifyingglass",
                       text: String(localized: "Нажмите ⌘O и введите «Купить хлеб завтра». Нажмите ⌘1, чтобы проверить напоминание перед сохранением."),
                       button: String(localized: "Открыть поиск")) { QuickPanel.show(model: model) }
        case .ai:
            TipContent(symbol: "sparkles",
                       text: String(localized: "Откройте письмо и нажмите ⌥⌘A. Ассистент на вашем Mac может пересказать письмо и подготовить ответ."),
                       button: String(localized: "Настройки ИИ…")) { SettingsWindow.show(model: model, tab: .ai) }
        case .shortcuts:
            TipContent(symbol: "keyboard",
                       text: String(localized: "Нажмите ⌘/ и введите название команды, чтобы узнать её сочетание клавиш."),
                       button: String(localized: "Сочетания клавиш")) { ShortcutsWindow.show() }
        case .mcp:
            TipContent(symbol: "link",
                       text: String(localized: "Через MCP можно дать внешнему ассистенту доступ к Входящим одного ящика и отдельно к календарю."),
                       button: String(localized: "Интеграции MCP")) { SettingsWindow.show(model: model, tab: .mcp) }
        case .appearance:
            TipContent(symbol: "paintpalette",
                       text: model.background == .sky
                           ? String(localized: "Попробуйте тёмный фон «Сияние». В настройках можно остановить движение света.")
                           : String(localized: "Попробуйте фон «Небо». Он меняется в течение дня, а время года можно выбрать вручную."),
                       button: String(localized: "Выбрать фон")) { SettingsWindow.show(model: model, tab: .appearance) }
        case .capture:
            TipContent(symbol: "text.viewfinder",
                       text: String(localized: "Выделите фразу в письме или заметке. «Захват текста» превратит её в напоминание, встречу, письмо или заметку."),
                       button: String(localized: "Настроить захват текста…")) { SettingsWindow.show(model: model, tab: .capture) }
        case .calendar:
            TipContent(symbol: "calendar.day.timeline.leading",
                       text: String(localized: "Нажмите ⌥⌘L, чтобы свериться с расписанием прямо во время чтения письма или работы с заметкой."),
                       button: String(localized: "Календарь дня")) {
                model.showDayCalendarToday()
                model.dayCalendarOpen = true
            }
        case .notes:
            TipContent(symbol: "note.text",
                       text: String(localized: "Добавьте в шаблон ежедневной заметки разделы «Планы» и «Итоги». Они появятся в каждой новой записи дня."),
                       button: String(localized: "Шаблоны заметок")) { SettingsWindow.show(model: model, tab: .notes) }
        }
    }
}
