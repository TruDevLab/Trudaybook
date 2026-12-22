import Foundation
import Darwin
import Network
import TrudaybookCore

/// Сокет в личной временной папке macOS. Никакого сетевого порта.
enum MailMCPSocket {
    static let queue = DispatchQueue(label: "Trudaybook.MailMCP")

    static func endpoint(demo: Bool) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TrudaybookMCP", isDirectory: true)
            .appendingPathComponent(demo ? "demo.sock" : "mail.sock")
    }

    static func parameters() -> NWParameters {
        NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
    }

    static func read(_ connection: NWConnection, data: Data = Data(), done: @escaping (Data?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { chunk, _, complete, error in
            var buffer = data
            if let chunk { buffer.append(chunk) }
            guard error == nil, buffer.count <= LocalMailMCP.maxFrame else { return done(nil) }
            if let end = buffer.firstIndex(of: 10) {
                done(Data(buffer[..<end]))
            } else if complete {
                done(nil)
            } else {
                read(connection, data: buffer, done: done)
            }
        }
    }

    static func send(_ frame: Data, to connection: NWConnection, done: @escaping (NWError?) -> Void) {
        var line = frame
        line.append(10)
        connection.send(content: line, completion: .contentProcessed(done))
    }

    /// Отдельный процесс Orca только пересылает разрешённые вызовы.
    static func runClient(demo: Bool) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = chunk.withUnsafeMutableBytes { Darwin.read(STDIN_FILENO, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return }
            buffer.append(contentsOf: chunk.prefix(count))
            while let end = buffer.firstIndex(of: 10) {
                guard end - buffer.startIndex <= LocalMailMCP.maxFrame else { return }
                let frame = Data(buffer[..<end])
                buffer.removeSubrange(...end)
                if var result = LocalMailMCP.response(to: frame, call: { request($0, demo: demo) }) {
                    result.append(10)
                    do { try FileHandle.standardOutput.write(contentsOf: result) } catch { return }
                }
            }
            guard buffer.count <= LocalMailMCP.maxFrame else { return }
        }
    }

    private static func request(_ frame: Data, demo: Bool) -> Data? {
        let connection = NWConnection(to: .unix(path: endpoint(demo: demo).path), using: parameters())
        let semaphore = DispatchSemaphore(value: 0)
        let reply = MailMCPReply()
        connection.stateUpdateHandler = { state in
            switch state {
            case .failed, .waiting, .cancelled: semaphore.signal()
            default: break
            }
        }
        connection.start(queue: queue)
        send(frame, to: connection) { error in
            if error != nil { semaphore.signal() }
        }
        read(connection) { data in
            reply.set(data)
            semaphore.signal()
        }
        let received = semaphore.wait(timeout: .now() + 55) == .success
        connection.cancel()
        return received ? reply.get() : nil
    }
}

private final class MailMCPReply: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func set(_ value: Data?) { lock.withLock { data = value } }
    func get() -> Data? { lock.withLock { data } }
}
