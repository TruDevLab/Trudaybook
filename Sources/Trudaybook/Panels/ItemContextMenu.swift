import SwiftUI
import TrudaybookCore

/// Меню правой кнопки — одно на строку списка и карточку таймлайна.
///
/// Порядок везде один: открыть → ответить или изменить → разобрать
/// (архив, перенести, приоритет) → файл → удалить. Разрушительное —
/// последним и с вопросом (встреча) или обратимо («Корзина» для писем).
struct ItemContextMenu: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem

    var body: some View {
        if model.multiSelection.count > 1, model.multiSelection.contains(item.id) {
            selection
        } else {
            switch item.kind {
            case .mail: mail
            case .event: event
            case .reminder: reminder
            }
        }
    }

    // MARK: - Выделение

    /// По выделенной строке — про всё выделение.
    @ViewBuilder
    private var selection: some View {
        let count = model.multiSelection.count
        Button { model.archiveSelection() } label: {
            Label(String(localized: "В архив всё выделенное: \(count)"), systemImage: "archivebox")
        }
        Divider()
        Button(role: .destructive) { model.trash(Array(model.multiSelection)) } label: {
            Label("Выделенные письма — в корзину", systemImage: "trash")
        }
        Divider()
        Button("Снять выделение") { model.clearMultiSelection() }
    }

    // MARK: - Письмо

    @ViewBuilder
    private var mail: some View {
        Button { LetterWindow.show(item, model: model) } label: {
            Label("Открыть в окне", systemImage: "arrow.up.left.and.arrow.down.right")
        }
        Button(model.isRead(item) ? String(localized: "Пометить непрочитанным") : String(localized: "Пометить прочитанным")) {
            model.toggleRead(item)
        }
        Button { model.findRelated(to: item) } label: {
            Label("Найти связанные", systemImage: "point.3.connected.trianglepath.dotted")
        }
        Divider()
        action(.reply)
        action(.replyAll)
        Button { model.startMeeting(with: item) } label: {
            Label("Назначить встречу…", systemImage: "calendar.badge.plus")
        }
        Divider()
        action(.archive, model.showsMailConversations && !model.chatsByPerson
               ? String(localized: "Цепочку в архив…") : nil)
        action(.reschedule, String(localized: "Отложить…"))
        if model.canPinToday(item) || model.todayPinnedDates[item.id] != nil {
            Button { model.toggleTodayPin(item) } label: {
                Label(model.todayPinnedDates[item.id] == nil ? String(localized: "Добавить в «Сегодня»") : String(localized: "Убрать из «Сегодня»"),
                      systemImage: model.todayPinnedDates[item.id] == nil ? "pin" : "pin.slash")
            }
        }
        reopen
        priority
        LabelPicker(item: item)
        Divider()
        Button {
            Task {
                guard let body = await model.letterBody(of: item.id) else { return }
                LetterFileButton.save(item, body)
            }
        } label: {
            Label("Сохранить письмо…", systemImage: "square.and.arrow.down")
        }
        Divider()
        Button(role: .destructive) { model.trash([item.id]) } label: {
            Label("В корзину", systemImage: "trash")
        }
    }

    // MARK: - Встреча

    @ViewBuilder
    private var event: some View {
        let info = item.event!
        Button { model.selectedID = item.id } label: {
            Label("Подробнее", systemImage: "info.circle")
        }
        if let link = info.link {
            Button { if model.options.demo { model.selectedID = item.id } else { MeetingOpener.open(link) } } label: {
                Label("Подключиться · \(link.provider.rawValue)", systemImage: "video.fill")
            }
        }
        Button { model.startEditing(item) } label: {
            Label("Изменить…", systemImage: "pencil")
        }
        .disabled(!info.canEdit)
        Divider()
        if info.attendees.contains(where: { !$0.isMe }) {
            action(.replyAll, String(localized: "Написать участникам"))
            if let organizer = info.organizer, !model.isMine(organizer) {
                action(.reply, String(localized: "Написать организатору"))
            }
            Divider()
        }
        Button { model.forwardEventTarget = item } label: {
            Label("Переслать…", systemImage: ForwardButton.symbol)
        }
        .disabled(!model.canForwardEvent(item))
        action(.reschedule, String(localized: "Перенести…"))
        action(.archive, String(localized: "Разобрано"))
        reopen
        priority
        Menu {
            EventColorMenu(item: item)
        } label: {
            Label("Цвет", systemImage: "paintpalette")
        }
        Divider()
        if info.isCancelled {
            Button(role: .destructive) { model.removeCancelledEvent(item) } label: {
                Label("Удалить из календаря", systemImage: "calendar.badge.minus")
            }
        } else if info.attendees.contains(where: { !$0.isMe }) {
            // Отказ и отмена уходят людям — `perform` сначала спросит.
            action(.decline, info.canEdit ? String(localized: "Отменить встречу…") : String(localized: "Отклонить…"))
        }
        Button(role: .destructive) { model.deleteEventTarget = item } label: {
            Label("Удалить…", systemImage: "trash")
        }
        .disabled(!model.canDelete(item))
    }

    // MARK: - Напоминание

    @ViewBuilder
    private var reminder: some View {
        Button { model.selectedID = item.id } label: {
            Label("Подробнее", systemImage: "info.circle")
        }
        Divider()
        action(.archive, String(localized: "Выполнено"))
        action(.reschedule, String(localized: "Перенести…"))
        reopen
        priority
        Divider()
        action(.decline, String(localized: "Удалить…"))
    }

    // MARK: - Общее

    /// Действие с тем же правилом доступности, что у кнопок панели.
    private func action(_ action: ItemAction, _ title: String? = nil) -> some View {
        Button { model.performListAction(action, on: item.id) } label: {
            Label(title ?? action.title, systemImage: action.symbol)
        }
        .disabled(!model.listAvailability(of: action, for: item).isEnabled)
    }

    @ViewBuilder
    private var reopen: some View {
        if model.canReopen(item) {
            Button { model.reopen(item.id) } label: {
                if item.kind == .mail {
                    Label("Переместить во Входящие", systemImage: "tray.and.arrow.down")
                } else {
                    Label("Вернуть в работу", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    private var priority: some View {
        let current = model.priority(of: item)
        return Menu {
            PriorityPicker(id: item.id, current: current)
        } label: {
            Label("Приоритет", systemImage: current == .none ? "flag" : current.symbol)
        }
    }
}
