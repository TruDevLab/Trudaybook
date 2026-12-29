import Foundation

final class InferenceListener: NSObject, NSXPCListenerDelegate {
    private let peer = InferenceIdentity.requirement(for: [
        "com.trudaybook.Trudaybook", "com.trudaybook.Trudaybook.demo"
    ])

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let peer else { return false }
        let service = InferenceService(connection: connection)
        connection.setCodeSigningRequirement(peer)
        connection.exportedInterface = NSXPCInterface(with: InferenceServiceProtocol.self)
        connection.exportedObject = service
        connection.remoteObjectInterface = NSXPCInterface(with: InferenceProgressProtocol.self)
        connection.invalidationHandler = { service.close() }
        connection.resume()
        return true
    }
}

private final class InferenceService: NSObject, InferenceServiceProtocol {
    // Только очередь вычислений владеет контекстом Metal. Отмена приходит
    // по XPC независимо, в том числе пока контекст ещё загружается.
    private static let queue = DispatchQueue(label: "Trudaybook.Inference", qos: .userInitiated)
    private var runner: QwenRunner?
    private weak var connection: NSXPCConnection?
    private let lock = NSLock()
    private var active: String?
    private var closed = false

    init(connection: NSXPCConnection) {
        self.connection = connection
    }

    func close() {
        lock.withLock {
            closed = true
            active = nil
        }
        Self.queue.async { self.runner = nil }
    }

    func cancel(_ id: String) {
        lock.withLock { if active == id { active = nil } }
    }

    func inspect(_ id: String, model: FileHandle, reply: @escaping (String, String) -> Void) {
        perform(id, reply: reply) { _ in
            defer { try? model.close() }
            return try QwenRunner.inspect(file: model).name
        }
    }

    /// Первый набор текста может закончиться раньше загрузки. Подготовка
    /// весов не получает черновик, который к этому времени уже устарел.
    func prepare(_ id: String, model: FileHandle, reply: @escaping (String, String) -> Void) {
        perform(id, reply: reply) { [self] _ in
            defer { try? model.close() }
            runner = try QwenRunner(file: model)
            return ""
        }
    }

    private func perform(_ id: String, reply: @escaping (String, String) -> Void,
                         operation: @escaping (() -> Bool) throws -> String) {
        let accepted = lock.withLock {
            guard !closed, active == nil else { return false }
            active = id
            return true
        }
        guard accepted else { reply("", InferenceFailure.unavailable.rawValue); return }
        Self.queue.async { [self] in
            func cancelled() -> Bool { lock.withLock { active != id } }
            var result = ""
            var failure = ""
            do {
                guard !cancelled() else { throw InferenceFailure.cancelled }
                result = try operation(cancelled)
            } catch {
                failure = ((error as? InferenceFailure) ?? .generation).rawValue
            }
            lock.withLock {
                if active != id { failure = InferenceFailure.cancelled.rawValue }
                if active == id { active = nil }
            }
            reply(failure.isEmpty ? result : "", failure)
        }
    }

    func run(_ id: String, request: Data, model: FileHandle?, reply: @escaping (String, String) -> Void) {
        perform(id, reply: reply) { [self] cancelled in
            guard request.count <= 2_000_000,
                  let input = try? JSONDecoder().decode(InferenceRequest.self, from: request)
            else { throw InferenceFailure.invalid }
            if let model {
                defer { try? model.close() }
                runner = nil
                runner = try QwenRunner(file: model)
            }
            guard let runner, !cancelled() else { throw InferenceFailure.unavailable }
            let stream = connection?.remoteObjectProxy as? InferenceProgressProtocol
            var result = ""
            try runner.generate(input, cancelled: cancelled) { delta in
                result += delta
                stream?.append(delta, to: id)
            }
            return result
        }
    }
}
