import Foundation
import TrudaybookCore

/// NSXPCConnection вызывает делегат на своей очереди. При переключении
/// движка поздние фрагменты должны пропасть вместе со старым запросом.
private final class InferenceProgress: NSObject, InferenceProgressProtocol {
    weak var client: BuiltinClient?

    func append(_ text: String, to id: String) {
        DispatchQueue.main.async { [weak self] in self?.client?.receive(text, id: id) }
    }
}

@MainActor
final class BuiltinClient {
    static var available: Bool {
        let path = "Contents/XPCServices/TrudaybookInference.xpc"
        return Bundle(url: Bundle.main.bundleURL.appendingPathComponent(path))?.bundleIdentifier == InferenceIdentity.service
    }

    private var connection: NSXPCConnection?
    private var connectionID: UUID?
    private var current: String?
    private var timeout: Task<Void, Never>?
    private var continuation: CheckedContinuation<String, Error>?
    private var progress: (@MainActor @Sendable (String) -> Void)?
    private var partial = ""
    var onDisconnect: (() -> Void)?

    fileprivate func receive(_ text: String, id: String) {
        guard id == current, let progress else { return }
        partial += text
        progress(partial)
    }

    func unload() {
        let old = connection
        connection = nil
        connectionID = nil
        if let current { (old?.remoteObjectProxy as? InferenceServiceProtocol)?.cancel(current) }
        old?.invalidate()
        if let current { finish(current, .failure(CancellationError())) }
        onDisconnect?()
    }

    private func interrupted(_ id: UUID) {
        guard connectionID == id else { return }
        if let current { finish(current, .failure(InferenceFailure.unavailable)) }
        unload()
    }

    private func connect() throws -> NSXPCConnection {
        if let connection { return connection }
        guard Self.available, let peer = InferenceIdentity.requirement(for: [InferenceIdentity.service])
        else { throw InferenceFailure.unavailable }
        let channel = NSXPCConnection(serviceName: InferenceIdentity.service)
        channel.setCodeSigningRequirement(peer)
        channel.remoteObjectInterface = NSXPCInterface(with: InferenceServiceProtocol.self)
        let sink = InferenceProgress()
        sink.client = self
        channel.exportedInterface = NSXPCInterface(with: InferenceProgressProtocol.self)
        channel.exportedObject = sink
        let id = UUID()
        connectionID = id
        let disconnected: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in self?.interrupted(id) }
        }
        channel.interruptionHandler = disconnected
        channel.invalidationHandler = disconnected
        connection = channel
        channel.resume()
        return channel
    }

    private func finish(_ id: String, _ result: Result<String, Error>) {
        guard id == current else { return }
        current = nil
        timeout?.cancel()
        timeout = nil
        progress = nil
        partial = ""
        let completion = continuation
        continuation = nil
        completion?.resume(with: result)
    }

    /// Метаданные чужого файла разбирает служба в песочнице на отдельном
    /// соединении. Ни запросов к почте, ни предыдущей модели у него нет.
    static func inspect(_ file: FileHandle) async throws -> String {
        let client = BuiltinClient()
        defer { client.unload() }
        return try await client.perform(onText: nil) { proxy, id, reply in
            proxy.inspect(id, model: file, reply: reply)
        }
    }

    private func verifiedFile(_ store: BuiltinModelStore) async throws -> FileHandle {
        let check = Task.detached(priority: .userInitiated) { try store.openVerified() }
        return try await withTaskCancellationHandler {
            try await check.value
        } onCancel: { check.cancel() }
    }

    /// При наборе текста проверку файла и загрузку весов не повторяем
    /// вслед за каждой новой версией абзаца.
    func prepare(store: BuiltinModelStore) async throws {
        try Task.checkCancellation()
        guard connection == nil else { return }
        let file = try await verifiedFile(store)
        defer { try? file.close() }
        _ = try await perform(onText: nil) { proxy, id, reply in
            proxy.prepare(id, model: file, reply: reply)
        }
    }

    /// Только первый запрос в соединении несёт проверенный дескриптор.
    /// При потере соединения повторно отправлять письмо без команды нельзя.
    func generate(_ request: InferenceRequest, store: BuiltinModelStore,
                  forTyping: Bool = false,
                  onText: (@MainActor @Sendable (String) -> Void)?) async throws -> String {
        try Task.checkCancellation()
        var file: FileHandle?
        if connection == nil {
            guard !forTyping else { throw InferenceFailure.unavailable }
            file = try await verifiedFile(store)
        }
        defer { try? file?.close() }
        try Task.checkCancellation()
        let data = try JSONEncoder().encode(request)
        return try await perform(onText: onText, forTyping: forTyping) { proxy, id, reply in
            proxy.run(id, request: data, model: file, reply: reply)
        }
    }

    private func perform(onText: (@MainActor @Sendable (String) -> Void)?, forTyping: Bool = false,
                         send: (InferenceServiceProtocol, String, @escaping (String, String) -> Void) -> Void) async throws -> String {
        try Task.checkCancellation()
        let channel = try connect()
        let id = UUID().uuidString
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { pending in
                current = id
                continuation = pending
                progress = onText
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(forTyping ? 10 : 300))
                    guard !Task.isCancelled, self?.current == id else { return }
                    (self?.connection?.remoteObjectProxy as? InferenceServiceProtocol)?.cancel(id)
                    self?.finish(id, .failure(InferenceFailure.unavailable))
                    self?.unload()
                }
                let proxy = channel.remoteObjectProxyWithErrorHandler { [weak self] _ in
                    Task { @MainActor in self?.finish(id, .failure(InferenceFailure.unavailable)) }
                } as? InferenceServiceProtocol
                guard let proxy else { finish(id, .failure(InferenceFailure.unavailable)); return }
                send(proxy, id) { [weak self] answer, code in
                    Task { @MainActor in
                        if !code.isEmpty {
                            self?.finish(id, .failure(InferenceFailure(rawValue: code) ?? .generation))
                        } else {
                            self?.finish(id, .success(answer))
                        }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard self?.current == id else { return }
                if forTyping {
                    // Дожидаемся подтверждения отмены на той же очереди XPC.
                    // Иначе следующая просьба может застать службу занятой.
                    (self?.connection?.remoteObjectProxy as? InferenceServiceProtocol)?.cancel(id)
                } else {
                    self?.unload()
                }
            }
        }
    }
}
