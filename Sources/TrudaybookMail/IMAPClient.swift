import Foundation
import TrudaybookCore

public enum MailNetworkError: LocalizedError, Equatable {
    case closed
    case timeout
    case server(String)
    case authentication(String)
    case protocolError(String)
    /// Письма на сервере уже нет: его переложила или удалила другая
    /// программа (Outlook, приняв приглашение, кладёт его в «Удалённые»).
    case gone(String)

    public var errorDescription: String? {
        switch self {
        case .closed: return String(localized: "Сервер закрыл соединение")
        case .timeout: return String(localized: "Сервер не ответил вовремя")
        case .server(let text): return String(localized: "Сервер ответил ошибкой: \(text)")
        case .authentication(let text): return String(localized: "Не удалось войти: \(text)")
        case .protocolError(let text): return String(localized: "Непонятный ответ сервера: \(text)")
        case .gone(let text): return String(localized: "Письма уже нет на сервере: \(text)")
        }
    }
}

/// Поток байтов до почтового сервера.
///
/// `URLSessionStreamTask`, а не Network.framework: он умеет включить TLS
/// посреди соединения (`startSecureConnection`), а без этого не работает
/// STARTTLS у SMTP на порту 587. Для IMAP на 993 TLS включается сразу.
final class MailStream: @unchecked Sendable {
    private let session: URLSession
    private let task: URLSessionStreamTask
    private var buffer = Data()
    private let timeout: TimeInterval

    init(host: String, port: Int, implicitTLS: Bool, timeout: TimeInterval = 60) {
        session = URLSession(configuration: .ephemeral)
        task = session.streamTask(withHostName: host, port: port)
        self.timeout = timeout
        if implicitTLS { task.startSecureConnection() }
        task.resume()
    }

    func startTLS() {
        task.startSecureConnection()
    }

    func close() {
        task.closeWrite()
        task.cancel()
        session.invalidateAndCancel()
    }

    func write(_ data: Data) async throws {
        let task = self.task
        let timeout = self.timeout
        try await OnceContinuation.run { resume in
            task.write(data, timeout: timeout) { error in
                resume(error.map { .failure($0) } ?? .success(()))
            }
        }
    }

    /// Строка до `\n` включительно.
    func readLine(timeout custom: TimeInterval? = nil) async throws -> Data {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex...newline]
                buffer = Data(buffer[buffer.index(after: newline)...])
                return Data(line)
            }
            try await fill(timeout: custom ?? timeout)
        }
    }

    func read(count: Int) async throws -> Data {
        while buffer.count < count {
            try await fill(timeout: timeout)
        }
        let chunk = buffer.prefix(count)
        buffer = Data(buffer.dropFirst(count))
        return Data(chunk)
    }

    private func fill(timeout: TimeInterval) async throws {
        let task = self.task
        let (data, atEOF): (Data?, Bool) = try await OnceContinuation.run { resume in
            task.readData(ofMinLength: 1, maxLength: 256 * 1024, timeout: timeout) { data, atEOF, error in
                resume(error.map { .failure($0) } ?? .success((data, atEOF)))
            }
        }
        if let data, !data.isEmpty {
            buffer.append(data)
        } else if atEOF {
            throw MailNetworkError.closed
        }
    }
}

/// Continuation, которое возобновляется ровно один раз.
///
/// `URLSessionStreamTask` при обрыве соединения зовёт обработчик чтения
/// дважды: с ошибкой таймаута и ещё раз при отмене. Встроенный async-вариант
/// `readData` на втором вызове роняет процесс (повторное возобновление
/// continuation) — это поймано на недоступном сервере. Второй вызов здесь
/// просто отбрасывается.
enum OnceContinuation {
    static func run<T>(_ body: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            body { result in
                guard once.claim() else { return }
                continuation.resume(with: result)
            }
        }
    }

    /// Работа с пределом по времени. Не через группу задач: группа ждёт
    /// завершения всех детей, и зависшее ожидание сети подвесило бы и её.
    /// Здесь по истечении срока ошибка возвращается сразу, а зависшая
    /// работа отменяется и дочищается вызывающим (закрытием соединения).
    static func withTimeout<T: Sendable>(
        _ seconds: Double,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await run { resume in
            let work = Task {
                do { resume(.success(try await operation())) } catch { resume(.failure(error)) }
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                work.cancel()
                resume(.failure(MailNetworkError.timeout))
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }
}

/// Состояние папки после `SELECT`.
public struct IMAPSelection: Sendable, Equatable {
    public var exists: Int = 0
    public var uidValidity: UInt32 = 0
    public var uidNext: UInt32 = 0
    public var readOnly = false
}

/// Соединение с IMAP-сервером. Команды идут строго по одной.
public actor IMAPClient {
    public let host: String
    public let port: Int
    private var stream: MailStream?
    private var tagCounter = 0
    public private(set) var capabilities: Set<String> = []
    public private(set) var selected: String?
    /// Отладочный журнал обмена; пароль в него не попадает.
    private var log: (@Sendable (String) -> Void)?

    public init(host: String, port: Int = 993) {
        self.host = host
        self.port = port
    }

    public var isConnected: Bool { stream != nil }

    public func setLog(_ log: @escaping @Sendable (String) -> Void) {
        self.log = log
    }

    public func connect() async throws {
        disconnect()
        log?("соединяюсь с \(host):\(port)")
        let stream = MailStream(host: host, port: port, implicitTLS: true)
        self.stream = stream
        do {
            let greeting = try await readResponse()
            log?("← приветствие: \(greeting)")
            if case .status(let status, let code, let text) = greeting {
                guard status == "OK" || status == "PREAUTH" else { throw MailNetworkError.server(text) }
                if let code, code.uppercased().hasPrefix("CAPABILITY") { parseCapabilities(code) }
            }
            if capabilities.isEmpty { try await run("CAPABILITY") }
        } catch {
            log?("соединение не удалось: \(error)")
            disconnect()
            throw error
        }
    }

    public func disconnect() {
        stream?.close()
        stream = nil
        selected = nil
    }

    public func login(user: String, password: String) async throws {
        do {
            // Пароль с не-ASCII символами в кавычках слать нельзя — литералом.
            if IMAPArgument.needsLiteral(password) || IMAPArgument.needsLiteral(user) {
                try await run("LOGIN", literals: [Data(user.utf8), Data(password.utf8)], redacted: true)
            } else {
                try await run("LOGIN \(IMAPArgument.quoted(user)) \(IMAPArgument.quoted(password))", redacted: true)
            }
        } catch MailNetworkError.server(let text) {
            throw MailNetworkError.authentication(text)
        }
        // После входа сервер часто сообщает больше возможностей.
        try await run("CAPABILITY")
    }

    public func logout() async {
        _ = try? await run("LOGOUT")
        disconnect()
    }

    // MARK: - Папки

    public func listMailboxes() async throws -> [IMAPMailbox] {
        let responses = try await run(#"LIST "" "*""#)
        return Self.mailboxes(in: responses)
    }

    func listMailboxesWithCounts() async throws -> (mailboxes: [IMAPMailbox], counts: [String: MailFolder.Counts])? {
        guard capabilities.contains("LIST-STATUS") || capabilities.contains("IMAP4REV2") else { return nil }
        let responses = try await run(#"LIST "" "*" RETURN (STATUS (MESSAGES UNSEEN))"#)
        return (Self.mailboxes(in: responses), Self.folderCounts(in: responses))
    }

    func folderCounts(in mailbox: String) async throws -> MailFolder.Counts? {
        let responses: [IMAPResponse]
        if IMAPArgument.needsLiteral(mailbox) {
            // В команде после литерала ещё остаётся список атрибутов.
            responses = try await run("STATUS", literals: [Data(mailbox.utf8)], literalSuffix: " (MESSAGES UNSEEN)")
        } else {
            responses = try await run("STATUS \(IMAPArgument.quoted(mailbox)) (MESSAGES UNSEEN)")
        }
        return Self.folderCounts(in: responses)[Self.mailboxStatusKey(mailbox)]
    }

    private static func mailboxes(in responses: [IMAPResponse]) -> [IMAPMailbox] {
        responses.compactMap { response in
            if case .data(let values) = response { return IMAPMailbox(values) }
            return nil
        }
    }

    static func mailboxStatusKey(_ name: String) -> String {
        name.uppercased() == "INBOX" ? "INBOX" : name
    }

    static func folderCounts(in responses: [IMAPResponse]) -> [String: MailFolder.Counts] {
        var counts: [String: MailFolder.Counts] = [:]
        for response in responses {
            guard case .data(let values) = response, values.count == 3,
                  values[0].text?.uppercased() == "STATUS", let name = values[1].text,
                  let fields = values[2].list else { continue }
            let key = mailboxStatusKey(name)
            for index in stride(from: 0, to: fields.count - 1, by: 2) {
                guard let number = fields[index + 1].number, let count = UInt32(exactly: number) else { continue }
                switch fields[index].text?.uppercased() {
                case "UNSEEN": counts[key, default: .init()].unread = Int(count)
                case "MESSAGES": counts[key, default: .init()].total = Int(count)
                default: break
                }
            }
        }
        return counts
    }

    @discardableResult
    public func select(_ mailbox: String, readOnly: Bool = false) async throws -> IMAPSelection {
        let command = readOnly ? "EXAMINE" : "SELECT"
        let responses = if IMAPArgument.needsLiteral(mailbox) {
            try await run(command, literals: [Data(mailbox.utf8)], includeCompletion: true)
        } else {
            try await run("\(command) \(IMAPArgument.quoted(mailbox))", includeCompletion: true)
        }
        var selection = IMAPSelection(readOnly: readOnly)
        for response in responses {
            switch response {
            case .data(let values) where values.count == 2 && values[1].text?.uppercased() == "EXISTS":
                selection.exists = Int(values[0].number ?? 0)
            case .status(_, let code?, _):
                let parts = code.split(separator: " ")
                if parts.first?.uppercased() == "UIDVALIDITY", parts.count > 1 { selection.uidValidity = UInt32(parts[1]) ?? 0 }
                if parts.first?.uppercased() == "UIDNEXT", parts.count > 1 { selection.uidNext = UInt32(parts[1]) ?? 0 }
            case .tagged(_, "OK", let code?, _):
                if code.uppercased() == "READ-ONLY" { selection.readOnly = true }
            default:
                break
            }
        }
        selected = mailbox
        return selection
    }

    // MARK: - Письма

    public func uidSearch(_ criteria: String) async throws -> [UInt32] {
        Self.searchResults(try await run("UID SEARCH \(criteria)"))
    }

    /// Поиск по тексту на сервере. Слово с кириллицей уходит литералом
    /// с `CHARSET UTF-8`, иначе сервер его не поймёт.
    public func uidSearchText(_ text: String, field: String = "TEXT") async throws -> [UInt32] {
        if IMAPArgument.needsLiteral(text) {
            return Self.searchResults(try await run("UID SEARCH CHARSET UTF-8 \(field)", literals: [Data(text.utf8)]))
        }
        return try await uidSearch("\(field) \(IMAPArgument.quoted(text))")
    }

    /// Message-ID из заголовка не должен попадать в журнал команд.
    func uidSearchMessageID(_ messageID: String) async throws -> [UInt32] {
        let value = "<\(messageID)>"
        let charset = IMAPArgument.needsLiteral(value) ? "CHARSET UTF-8 " : ""
        return Self.searchResults(try await run("UID SEARCH \(charset)HEADER Message-ID",
                                                literals: [Data(value.utf8)], redacted: true))
    }

    private static func searchResults(_ responses: [IMAPResponse]) -> [UInt32] {
        responses.flatMap { response -> [UInt32] in
            guard case .data(let values) = response, values.first?.text?.uppercased() == "SEARCH" else { return [] }
            return values.dropFirst().compactMap { $0.number.map { UInt32(truncatingIfNeeded: $0) } }
        }
    }

    public func uidFetch(_ uids: [UInt32], items: String) async throws -> [IMAPFetch] {
        guard !uids.isEmpty else { return [] }
        let responses = try await run("UID FETCH \(IMAPArgument.uidSet(uids)) \(items)")
        return responses.compactMap { response in
            if case .data(let values) = response { return IMAPFetch(values) }
            return nil
        }
    }

    public func uidStore(_ uids: [UInt32], _ change: String) async throws {
        guard !uids.isEmpty else { return }
        try await run("UID STORE \(IMAPArgument.uidSet(uids)) \(change)")
    }

    func markSelectedMailboxRead() async throws {
        try await run("UID STORE 1:* +FLAGS.SILENT (\\Seen)")
    }

    /// Переложить письма в другую папку. Без расширения MOVE — копией,
    /// пометкой «удалено» и вычисткой.
    public func uidMove(_ uids: [UInt32], to mailbox: String) async throws {
        guard !uids.isEmpty else { return }
        _ = try await move(uids, to: mailbox)
    }

    func uidMoveOne(_ uid: UInt32, to mailbox: String) async throws -> IMAPCopyUID? {
        IMAPCopyUID(try await move([uid], to: mailbox), moving: uid)
    }

    private func move(_ uids: [UInt32], to mailbox: String) async throws -> [IMAPResponse] {
        let set = IMAPArgument.uidSet(uids)
        if capabilities.contains("MOVE") {
            return try await run("UID MOVE \(set) \(IMAPArgument.quoted(mailbox))", includeCompletion: true)
        }
        let responses = try await run("UID COPY \(set) \(IMAPArgument.quoted(mailbox))", includeCompletion: true)
        try await run("UID STORE \(set) +FLAGS.SILENT (\\Deleted)")
        // UID EXPUNGE трогает только эти письма, а простой EXPUNGE вычистил бы
        // и чужие пометки «удалено» — если сервер его не умеет, так и быть.
        try await run(capabilities.contains("UIDPLUS") ? "UID EXPUNGE \(set)" : "EXPUNGE")
        return responses
    }

    /// Стереть письма из выбранной папки насовсем. Только для прежних версий
    /// своего черновика: всё остальное приложение перекладывает, а не стирает.
    public func uidExpunge(_ uids: [UInt32]) async throws {
        guard !uids.isEmpty else { return }
        let set = IMAPArgument.uidSet(uids)
        try await run("UID STORE \(set) +FLAGS.SILENT (\\Deleted)")
        // Без UIDPLUS простой EXPUNGE вычистит и чужие пометки «удалено» в папке.
        try await run(capabilities.contains("UIDPLUS") ? "UID EXPUNGE \(set)" : "EXPUNGE")
    }

    /// Положить письмо в папку — копию отправленного в «Отправленные».
    public func append(_ message: Data, to mailbox: String, flags: String = "(\\Seen)") async throws {
        try await run("APPEND \(IMAPArgument.quoted(mailbox)) \(flags)", literals: [message])
    }

    public func noop() async throws {
        try await run("NOOP")
    }

    // MARK: - Обмен

    // «Вся цепочка» ищет по теме письма. Сервер может повторить запрос
    // в ответе, поэтому скрываем обе стороны обмена независимо от кодировки.
    struct LogEntry {
        let command: String
        private let hidden: Bool

        init(_ value: String, redacted: Bool) {
            let search = value.hasPrefix("UID SEARCH ")
            hidden = redacted || search
            command = search ? "UID SEARCH ***" : redacted ? String(value.prefix { $0 != " " }) + " ***" : value
        }

        func response(_ status: String, _ text: String) -> String {
            hidden ? status : "\(status) \(text)"
        }
    }

    /// Отправить команду и собрать ответы до завершающей строки с тегом.
    /// `NO` и `BAD` превращаются в ошибку с текстом сервера.
    ///
    /// Литералы дописываются в конец команды: ` {n}`, ожидание `+` от сервера,
    /// байты; следующий литерал — так же, с пробелом перед `{`.
    @discardableResult
    func run(_ command: String, literals: [Data] = [], literalSuffix: String = "", redacted: Bool = false,
             includeCompletion: Bool = false) async throws -> [IMAPResponse] {
        guard let stream else { throw MailNetworkError.closed }
        tagCounter += 1
        let tag = "t\(tagCounter)"
        let entry = LogEntry(command, redacted: redacted)
        log?("→ \(tag) \(entry.command)")

        var responses: [IMAPResponse] = []
        if literals.isEmpty {
            try await stream.write(Data("\(tag) \(command)\r\n".utf8))
        } else {
            var prefix = "\(tag) \(command)"
            for literal in literals {
                try await stream.write(Data("\(prefix) {\(literal.count)}\r\n".utf8))
                // Ждём приглашения «+»; всё, что сервер скажет до него, — тоже ответы.
                waiting: while true {
                    let response = try await readResponse()
                    switch response {
                    case .continuation:
                        break waiting
                    case .status("BYE", _, _):
                        disconnect()
                        throw MailNetworkError.closed
                    case .tagged(tag, let status, _, let text):
                        throw status == "OK" ? MailNetworkError.protocolError(text) : MailNetworkError.server(text)
                    default:
                        responses.append(response)
                    }
                }
                try await stream.write(literal)
                prefix = ""
            }
            try await stream.write(Data("\(literalSuffix)\r\n".utf8))
        }

        while true {
            let response = try await readResponse()
            if case .tagged(let responseTag, let status, let code, let text) = response, responseTag == tag {
                log?("← \(tag) \(entry.response(status, text))")
                guard status == "OK" else {
                    throw MailNetworkError.server([code.map { "[\($0)]" }, text].compactMap { $0 }.joined(separator: " "))
                }
                if let code, code.uppercased().hasPrefix("CAPABILITY") { parseCapabilities(code) }
                if includeCompletion { responses.append(response) }
                return responses
            }
            if case .data(let values) = response, values.first?.text?.uppercased() == "CAPABILITY" {
                capabilities = Set(values.dropFirst().compactMap { $0.text?.uppercased() })
            }
            if case .status("BYE", _, let text) = response, !command.hasPrefix("LOGOUT") {
                disconnect()
                throw MailNetworkError.server(text)
            }
            responses.append(response)
        }
    }

    private func readResponse() async throws -> IMAPResponse {
        guard let stream else { throw MailNetworkError.closed }
        var line = try await stream.readLine()
        while let count = IMAPParser.pendingLiteral(in: line) {
            line += try await stream.read(count: count)
            line += try await stream.readLine()
        }
        do {
            return try IMAPParser.parse(line)
        } catch {
            // Сырая строка может содержать заголовок или фрагмент тела письма.
            throw MailNetworkError.protocolError("IMAP")
        }
    }

    private func parseCapabilities(_ code: String) {
        capabilities = Set(code.split(separator: " ").dropFirst().map { $0.uppercased() })
    }
}
