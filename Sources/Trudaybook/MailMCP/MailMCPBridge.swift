import AppKit
import Combine
import Network
import TrudaybookCore

@MainActor
final class MailMCPBridge {
    private struct Access {
        let id = UUID()
        let box: CombinedMailProvider.Box
    }

    private let model: AppModel
    private weak var window: NSWindow?
    private var configuredAccountID: String?
    private var selectionObservation: AnyCancellable?
    private var calendarObservation: AnyCancellable?
    private var calendarScope = UUID()
    private var calendarEnabled = false
    private var access: Access?
    private struct FoundMessage { let item: TimelineItem; let expires: Date }
    private var messages: [UUID: FoundMessage] = [:]
    private var listener: NWListener?
    private var lockFD: Int32 = -1
    private var request: NWConnection?
    private var pendingAlert: NSAlert?

    init(model: AppModel, window: NSWindow) {
        self.model = model
        self.window = window
        selectionObservation = model.$mailMCPAccountID.sink { [weak self] id in
            guard let self, self.configuredAccountID != id else { return }
            self.configuredAccountID = id
            self.resetAccess()
        }
        calendarObservation = model.$calendarMCPEnabled.sink { [weak self] enabled in
            guard let self, self.calendarEnabled != enabled else { return }
            self.calendarEnabled = enabled
            self.calendarScope = UUID()
            self.dismissAlert()
        }
    }

    func start() throws {
        let socket = MailMCPSocket.endpoint(demo: model.options.demo)
        let directory = socket.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_uid == geteuid(),
              (info.st_mode & S_IFMT) == S_IFDIR, (info.st_mode & 0o777) == 0o700 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let lockPath = socket.appendingPathExtension("lock").path
        let fd = open(lockPath, O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        var lockInfo = stat()
        guard fstat(fd, &lockInfo) == 0, lockInfo.st_uid == geteuid(),
              (lockInfo.st_mode & S_IFMT) == S_IFREG, (lockInfo.st_mode & 0o777) == 0o600,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw CocoaError(.fileWriteFileExists)
        }
        do {
            unlink(socket.path)
            let parameters = MailMCPSocket.parameters()
            parameters.requiredLocalEndpoint = .unix(path: socket.path)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            listener.stateUpdateHandler = { state in
                if case .failed = state { DebugLog.write("MCP: локальный сокет недоступен") }
            }
            listener.start(queue: MailMCPSocket.queue)
            self.listener = listener
            lockFD = fd
        } catch {
            close(fd)
            throw error
        }
    }

    func stop() {
        resetAccess()
        request?.cancel()
        request = nil
        listener?.cancel()
        listener = nil
        if lockFD >= 0 {
            close(lockFD)
            lockFD = -1
        }
    }

    private func resetAccess() {
        access = nil
        messages.removeAll()
        dismissAlert()
    }

    private func currentAccess() -> Access? {
        guard let id = configuredAccountID,
              let box = model.mailMCPBoxes.first(where: { $0.accountID == id }) else {
            if access != nil { resetAccess() }
            return nil
        }
        if let access, access.box.provider === box.provider { return access }
        resetAccess()
        let next = Access(box: box)
        access = next
        return next
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: MailMCPSocket.queue)
        guard request == nil else {
            send(LocalMailMCP.failure("Trudaybook is handling another MCP request."), to: connection)
            return
        }
        request = connection
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(50))
            guard let self, self.request === connection else { return }
            self.dismissAlert()
            self.request = nil
            connection.cancel()
        }
        MailMCPSocket.read(connection) { [weak self] data in
            Task { @MainActor in
                guard let self, self.request === connection else { connection.cancel(); return }
                let result = await self.handle(data)
                guard self.request === connection else { return }
                self.request = nil
                self.send(result, to: connection)
            }
        }
    }

    private func send(_ result: [String: Any], to connection: NWConnection) {
        guard let data = LocalMailMCP.encode(result), data.count < LocalMailMCP.maxFrame else {
            connection.cancel()
            return
        }
        MailMCPSocket.send(data, to: connection) { _ in connection.cancel() }
    }

    private func isCurrent(_ grant: Access) -> Bool {
        guard access?.id == grant.id, configuredAccountID == grant.box.accountID else { return false }
        return model.mailMCPBoxes.contains {
            $0.accountID == grant.box.accountID && $0.provider === grant.box.provider
        }
    }

    private func dismissAlert() {
        if let alert = pendingAlert, let parent = alert.window.sheetParent {
            parent.endSheet(alert.window, returnCode: .cancel)
        }
    }

    private func handle(_ data: Data?) async -> [String: Any] {
        guard let connection = request, let data,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let name = json["name"] as? String, let args = json["arguments"] as? [String: Any],
              let action = LocalMailMCP.Action(name: name, arguments: args) else {
            return LocalMailMCP.failure("Unknown tool or invalid arguments.")
        }

        switch action {
        case .listEvents(let range): return await listEvents(range, connection: connection)
        case .prepareEvent(let draft): return await prepareEvent(draft, connection: connection)
        default: break
        }

        let locked = LocalMailMCP.failure("Enable local MCP and select a connected mailbox in Trudaybook Settings → MCP.")
        guard let access = currentAccess() else { return locked }
        let provider = access.box.provider
        do {
            switch action {
            case .search(let query):
                guard let inbox = try await provider.folders().first(where: { $0.role == .inbox }) else {
                    return LocalMailMCP.failure("The Inbox is unavailable.")
                }
                let items = if query == "*" {
                    try await provider.messages(inFolder: inbox.id, limit: 15)
                } else {
                    try await provider.search(query, inFolder: inbox.id, fullText: false)
                }
                guard isCurrent(access), request === connection else { return locked }
                messages = messages.filter { $0.value.expires > Date() }
                if messages.count > 135 { messages.removeAll(keepingCapacity: true) }
                let matches = items.filter {
                    $0.mail?.accountID == access.box.accountID && model.isMCPInboxLetter($0)
                }.prefix(15).map { item in
                    let id = messages.first { $0.value.item.id == item.id }?.key ?? UUID()
                    messages[id] = FoundMessage(item: item, expires: Date().addingTimeInterval(600))
                    return header(item, id: id)
                }
                return LocalMailMCP.success(["messages": matches])
            case .read(let id):
                guard let item = try await validatedMessage(id, access: access, connection: connection) else { return unknownMessage() }
                let body = try await provider.peekBody(of: item.id).plainText
                guard isCurrent(access), request === connection, model.isMCPInboxLetter(item) else { return locked }
                let prefix = body.utf8.prefix(LocalMailMCP.bodyLimit)
                var result = header(item, id: id)
                result["text"] = String(decoding: prefix, as: UTF8.self)
                result["truncated"] = prefix.endIndex != body.utf8.endIndex
                return LocalMailMCP.success(result)
            case .draft(let id, let text):
                guard let item = try await validatedMessage(id, access: access, connection: connection) else { return unknownMessage() }
                guard var draft = ReplyBuilder.reply(to: item, body: nil, all: false, ownAddresses: provider.ownAddresses),
                      let address = draft.to.first?.address, !address.isEmpty,
                      !address.contains(where: { $0.isNewline }) else {
                    return LocalMailMCP.failure("No valid reply recipient.")
                }
                draft.text = text
                draft.accountID = access.box.accountID
                let recipient = displayLine(address, limit: 320)
                let subject = displayLine(draft.subject, limit: 200)
                let approved = await confirm(
                    String(localized: "Открыть черновик ответа из MCP?"),
                    details: String(localized: "Получатель: \(recipient)\nТема: \(subject)"),
                    button: String(localized: "Открыть черновик"))
                guard isCurrent(access), request === connection else { return locked }
                guard approved else { return LocalMailMCP.failure("The user did not open the draft.") }
                guard try await validatedMessage(id, access: access, connection: connection) != nil else { return unknownMessage() }
                ComposeWindow.show(draft, model: model, replyingTo: item.id)
                return LocalMailMCP.success(["status": "Draft opened in Trudaybook for manual review and sending."])
            case .archive(let id):
                guard let item = try await validatedMessage(id, access: access, connection: connection) else { return unknownMessage() }
                let sender = displayLine(item.mail?.from.formatted ?? "", limit: 250)
                let subject = displayLine(item.title, limit: 200)
                let approved = await confirm(
                    String(localized: "Переместить письмо в архив?"),
                    details: String(localized: "Отправитель: \(sender)\nТема: \(subject)"),
                    button: String(localized: "В архив"))
                guard isCurrent(access), request === connection else { return locked }
                guard approved else { return LocalMailMCP.failure("The user did not approve archiving.") }
                guard let current = try await validatedMessage(id, access: access, connection: connection), model.queueMCPArchive(current) else {
                    return LocalMailMCP.failure("The message is no longer available for archiving or has an open reply.")
                }
                return LocalMailMCP.success(["status": "archive_queued", "undo_seconds": 10])
            case .listEvents, .prepareEvent:
                return LocalMailMCP.failure("Unknown mail tool.")
            }
        } catch {
            return LocalMailMCP.failure("Trudaybook could not read this mail. Check the Inbox and account status in the app.")
        }
    }

    private func validatedMessage(_ id: UUID, access: Access, connection: NWConnection) async throws -> TimelineItem? {
        guard let found = messages[id], found.expires > Date(), isCurrent(access), request === connection,
              model.isMCPInboxLetter(found.item) else { return nil }
        let provider = access.box.provider
        guard let inbox = try await provider.folders().first(where: { $0.role == .inbox }) else { return nil }
        let from = found.item.time.addingTimeInterval(-1)
        let to = found.item.time.addingTimeInterval(1)
        let candidates = try await provider.messages(inFolder: inbox.id, from: from, to: to)
        guard isCurrent(access), request === connection else { return nil }
        return candidates.first { $0.id == found.item.id && $0.mail?.accountID == access.box.accountID && model.isMCPInboxLetter($0) }
    }

    private var calendarLocked: [String: Any] {
        LocalMailMCP.failure("Enable calendar access in Trudaybook Settings → MCP.")
    }

    private func listEvents(_ requested: DateInterval?, connection: NWConnection) async -> [String: Any] {
        guard calendarEnabled else { return calendarLocked }
        guard let range = requested ?? model.calendar.dateInterval(of: .day, for: model.now) else {
            return LocalMailMCP.failure("The date range is unavailable.")
        }
        let scope = calendarScope
        let items = await model.calendarItems(from: range.start, to: range.end)
        guard calendarEnabled, calendarScope == scope, request === connection else { return calendarLocked }
        let visible = Set(model.calendarSources.filter {
            $0.kind == .events && !model.hiddenCalendars.contains($0.id)
        }.map(\.id))
        let events = items.filter { item in
            guard let event = item.event, let id = event.calendarID else { return false }
            return !event.isCancelled && visible.contains(id) && item.overlaps(from: range.start, to: range.end)
        }.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
        let rows: [[String: Any]] = events.prefix(50).compactMap { item in
            guard let info = item.event else { return nil }
            return [
                "title": displayLine(item.title, limit: 250),
                "calendar": displayLine(info.calendarTitle, limit: 160),
                "start": item.time.ISO8601Format(),
                "end": (item.end ?? item.time).ISO8601Format(),
                "all_day": item.isAllDay,
                "location": displayLine(info.location ?? "", limit: 250),
            ]
        }
        return LocalMailMCP.success(["events": rows, "truncated": events.count > rows.count,
                                     "time_zone": model.calendar.timeZone.identifier])
    }

    private func prepareEvent(_ draft: EventDraft, connection: NWConnection) async -> [String: Any] {
        guard calendarEnabled else { return calendarLocked }
        let scope = calendarScope
        let approved = await confirm(String(localized: "Открыть черновик встречи из MCP?"),
                                     details: displayLine(draft.title, limit: 200),
                                     button: String(localized: "Открыть черновик"))
        guard approved, calendarEnabled, calendarScope == scope, request === connection else { return calendarLocked }
        guard model.openMCPEvent(draft) else {
            return LocalMailMCP.failure("Close the current event editor or enable a writable calendar that supports the requested guests.")
        }
        return LocalMailMCP.success(["status": "event_draft_opened"])
    }

    private func header(_ item: TimelineItem, id: UUID) -> [String: Any] {
        [
            "message_id": id.uuidString,
            "subject": String(item.title.prefix(500)),
            "from": String((item.mail?.from.formatted ?? "").prefix(500)),
            "date": item.time.ISO8601Format(),
        ]
    }

    private func unknownMessage() -> [String: Any] {
        LocalMailMCP.failure("Run search_inbox first and use a message_id from the current mailbox.")
    }

    private func displayLine(_ text: String, limit: Int) -> String {
        let scalars = text.unicodeScalars.prefix(limit).filter {
            !$0.properties.isBidiControl && !CharacterSet.controlCharacters.contains($0)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private func confirm(_ title: String, details: String, button: String) async -> Bool {
        guard let window, window.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        let cancel = alert.addButton(withTitle: String(localized: "Отмена"))
        let open = alert.addButton(withTitle: button)
        cancel.keyEquivalent = "\r"
        open.keyEquivalent = ""
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        pendingAlert = alert
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { [weak self] result in
                self?.pendingAlert = nil
                continuation.resume(returning: result == .alertSecondButtonReturn)
            }
        }
    }
}
