import Foundation
import TrudaybookCore

/// Черновик открытого письма в «Черновиках» ящика.
///
/// Сохраняет сам: через несколько секунд после правки и когда письмо
/// закрыли, не отправив (выбрали другое, закрыли окно). Сохраняется только
/// поправленное: открыли ответ и ушли — в папке ничего не появится.
/// Каждая версия заменяет прежнюю; отправка убирает черновик (`AppModel.send`).
@MainActor
final class DraftKeeper: ObservableObject {
    enum Status: Equatable {
        case idle
        case saving
        case saved(Date)
        case failed(String)
        case localOnly(String)
    }

    @Published private(set) var status: Status = .idle
    weak var model: AppModel?
    private(set) var recoveryID = UUID()
    private var replyID: String?
    private var localPending: Task<Void, Never>?
    private var localSaved = false
    private var discarded = false
    private var serverSaving = false

    /// Сохранённая версия — её заменит следующее сохранение.
    private(set) var handle: String?
    /// Каким письмо открыли — без правок его не сохраняем.
    private var baseline: OutgoingMail?
    private var lastSaved: OutgoingMail?
    /// Снимок письма — у окна: текст живёт в поле ввода.
    private var snapshot: (() -> OutgoingMail?)?
    /// Последний снимок, снятый при правке. Когда письмо закрывают выбором
    /// другого, модель обнуляет черновик раньше, чем уходит окно ввода, —
    /// живого снимка тогда уже не снять.
    private var latest: OutgoingMail?
    private var pending: Task<Void, Never>?
    /// Сохранения — по очереди: иначе две версии разошлись бы по меткам.
    private var queue: Task<Void, Never>?
    /// Нажали «Отправить» — не сохранять, а сохранённое во время отправки убрать.
    private var sending = false
    /// «Не сохранять» или ушло — больше ничего.
    private var finished = false
    private var transferred = false

    static let delay: Duration = .seconds(5)

    func start(_ mail: OutgoingMail, original: OutgoingMail, replyID: String?, snapshot: @escaping () -> OutgoingMail?) {
        baseline = Self.comparable(mail)
        lastSaved = original.recoveryID == nil ? baseline : nil
        handle = original.draftHandle
        recoveryID = original.recoveryID ?? UUID()
        self.replyID = replyID
        self.snapshot = snapshot
        model?.registerDraftRecovery(recoveryID) { [weak self] in self?.saveLocalNow() }
    }

    /// Поправили — сохранить, когда человек остановится.
    func changed() {
        guard baseline != nil, !finished else { return }
        sending = false
        latest = snapshot?() ?? latest
        localPending?.cancel()
        localPending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.saveLocalNow()
        }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Есть ли что терять — для вопроса на «Отмене».
    var isEdited: Bool {
        guard let baseline, let current = snapshot?() ?? latest else { return false }
        return Self.comparable(current) != baseline || Self.comparable(current) != lastSaved
    }

    func saveNow() {
        pending?.cancel()
        guard !finished, !sending, let current = snapshot?() ?? latest else { return }
        latest = current
        saveLocalNow()
        enqueue(current)
    }

    private func saveLocalNow(force: Bool = false) {
        localPending?.cancel()
        guard !discarded, let model, var current = snapshot?() ?? latest, baseline != nil else { return }
        latest = current
        guard force || sending || serverSaving || Self.comparable(current) != lastSaved else {
            model.removeDraftRecovery(recoveryID)
            return
        }
        current.draftHandle = handle
        current.recoveryID = recoveryID
        localSaved = model.saveDraftRecovery(.init(id: recoveryID, mail: current, replyID: replyID))
        if !localSaved { status = .failed(String(localized: "Локальная копия черновика не записана")) }
    }

    /// Письмо ушло со страницы, не отправленным и не отменённым, — сохранить.
    func left() {
        guard !transferred else { return }
        if !sending { saveNow() }
        finished = true
        snapshot = nil
        model?.releaseDraftRecovery(recoveryID)
    }

    /// Передать единственный черновик другому редактору после завершения записи на сервер.
    func transfer(_ current: OutgoingMail) async -> OutgoingMail {
        pending?.cancel()
        localPending?.cancel()
        latest = current
        saveLocalNow()
        finished = true
        transferred = true
        await queue?.value
        var moved = current
        moved.draftHandle = handle
        moved.recoveryID = Self.comparable(current) == lastSaved ? nil : recoveryID
        latest = moved
        snapshot = nil
        saveLocalNow()
        model?.releaseDraftRecovery(recoveryID)
        return moved
    }

    /// «Сохранить» на «Отмене».
    func saveAndFinish() {
        saveNow()
        finished = true
    }

    /// «Не сохранять»: черновик, заведённый в этот раз, — убрать; открытый
    /// из папки остаётся в последней сохранённой версии.
    func discard(keepingOpened opened: Bool) {
        pending?.cancel()
        localPending?.cancel()
        finished = true
        discarded = true
        model?.removeDraftRecovery(recoveryID)
        guard !opened else { return }
        let previous = queue
        // Сильная ссылка: окно уже закрывается, а убрать черновик надо.
        queue = Task {
            await previous?.value
            guard let handle = self.handle else { return }
            await self.model?.deleteDraft(handle)
            self.handle = nil
        }
    }

    /// «Отправить»: ждать, чем кончится. Ошибка оставит окно — и правки снова сохраняются.
    func sendStarted() {
        pending?.cancel()
        saveLocalNow(force: true)
        sending = true
    }

    func sendFailed() {
        sending = false
        if !finished { changed() }
    }

    private func enqueue(_ mail: OutgoingMail) {
        let previous = queue
        // Сильная ссылка: сохранение при закрытии идёт уже без окна.
        queue = Task {
            await previous?.value
            await self.save(mail)
        }
    }

    private func save(_ mail: OutgoingMail) async {
        guard let model, baseline != nil, !discarded, !sending else { return }
        let comparable = Self.comparable(mail)
        guard comparable != lastSaved else { return }
        var mail = mail
        mail.draftHandle = handle
        status = .saving
        serverSaving = true
        defer { serverSaving = false }
        switch await model.saveDraft(mail) {
        case .success(let saved):
            handle = saved
            lastSaved = comparable
            status = .saved(Date())
            // Отправили, пока сохранялось, — эта версия уже лишняя.
            if sending {
                await model.deleteDraft(saved)
                handle = nil
                lastSaved = nil
            } else if !discarded, latest.map(Self.comparable) == comparable {
                model.removeDraftRecovery(recoveryID)
            } else if !discarded {
                // Пока сервер сохранял старую версию, пользователь продолжал писать.
                // Новая локальная версия должна помнить уже полученную метку.
                saveLocalNow()
            }
        case .failure(let error):
            status = .failed(error.message)
            saveLocalNow()
            if localSaved { status = .localOnly(error.message) }
        }
    }

    /// Письмо без метки — сравнивать содержимое, а не версию.
    private static func comparable(_ mail: OutgoingMail) -> OutgoingMail {
        var mail = mail
        mail.draftHandle = nil
        mail.recoveryID = nil
        mail.recoveryRichText = nil
        return mail
    }
}
