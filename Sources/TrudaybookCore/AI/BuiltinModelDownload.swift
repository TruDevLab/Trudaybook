import Foundation
import Darwin

/// Загрузчик получает ровно одну запись из подписанного каталога. У службы
/// вычислений нет доступа к сети, содержимое почты здесь не используется.
public enum BuiltinModelDownload {
    public enum Failure: Error { case source, size }

    static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return ["huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co", "cas-bridge.xethub.hf.co",
                "cdn-lfs-us-1.hf.co", "cdn-lfs-eu-1.hf.co", "cdn.hf.co"].contains(host)
            || host.hasSuffix(".cdn.hf.co")
    }

    public static func install(_ model: BuiltinModel, demo: Bool,
                               progress: @escaping @Sendable (Double) -> Void) async throws {
        let entry = BuiltinModel.primary
        guard entry.model == model, allowed(entry.url) else { throw Failure.source }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 24 * 3600
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let temporary = try await fetch(entry.url, bytes: model.bytes, session: session, progress: progress)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try BuiltinModelStore(demo: demo, model: model).install(from: temporary) {
            progress(0.9 + 0.1 * $0)
        }
    }

    static func fetch(_ url: URL, bytes: Int64, session: URLSession,
                      progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard allowed(url) else { throw Failure.source }
        let delegate = Monitor(bytes: bytes, progress: progress)
        let (temporary, response) = try await session.download(from: url, delegate: delegate)
        var accepted = false
        defer { if !accepted { try? FileManager.default.removeItem(at: temporary) } }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              allowed(response.url) else { throw Failure.source }
        let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size == bytes else { throw Failure.size }
        // URLSession может вернуть системный псевдоним /var. Разрешаем его
        // только для своего временного файла. Хранилище повторно сверит SHA
        // на копии и оставит прошлую версию при любой ошибке.
        let path = try physicalPath(of: temporary)
        accepted = true
        return path
    }

    static func physicalPath(of url: URL) throws -> URL {
        guard let resolved = realpath(url.path, nil) else { throw BuiltinModelStore.Failure.access }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }

    /// Обработчики URLSession вызываются последовательно на очереди делегата.
    private final class Monitor: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        private let bytes: Int64
        private let progress: @Sendable (Double) -> Void
        private var last: Double = 0

        init(bytes: Int64, progress: @escaping @Sendable (Double) -> Void) {
            self.bytes = bytes
            self.progress = progress
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(BuiltinModelDownload.allowed(request.url) ? request : nil)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData count: Int64, totalBytesWritten written: Int64,
                        totalBytesExpectedToWrite expected: Int64) {
            guard written <= bytes, expected <= bytes else { downloadTask.cancel(); return }
            let share = Double(written) / Double(bytes) * 0.9
            guard share >= last + 0.002 else { return }
            last = share
            progress(share)
        }

        // Владение файлом передаётся вызывающему через async download.
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {}
    }
}
