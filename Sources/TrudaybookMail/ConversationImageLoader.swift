import Foundation
import ImageIO
import UniformTypeIdentifiers

/// В чате показываем только первый кадр растровой картинки. Ни расширение
/// файла, ни объявленный отправителем MIME-тип не гарантируют её формат.
public enum ConversationImageLoader {
    private static let byteLimit = 10 * 1024 * 1024
    private static let formats: Set<UTType> = [.png, .jpeg, .gif, .webP, .heic, .heif, .bmp, .tiff]

    public static func thumbnail(data: Data) -> CGImage? {
        guard !Task.isCancelled, !data.isEmpty, data.count <= byteLimit,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String),
              formats.contains(type),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...32768).contains(width), (1...32768).contains(height),
              width * height <= 64_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(1200, max(width, height))
        ] as CFDictionary)
    }

    public static func thumbnail(url: URL) async -> CGImage? {
        await thumbnail(url: url, configuration: .ephemeral)
    }

    private static func permitted(_ url: URL) -> Bool {
        // URL.user возвращает nil и при ошибке декодирования имени.
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
            && url.user(percentEncoded: true) == nil && url.password(percentEncoded: true) == nil
    }

    static func thumbnail(url: URL, configuration: URLSessionConfiguration) async -> CGImage? {
        guard !Task.isCancelled, permitted(url) else { return nil }
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20

        // Отмена задачи при закрытии чата прерывает ожидание в AsyncStream
        // и сразу же закрывает сессию, даже если сервер ещё не прислал заголовки.
        let (stream, result) = AsyncStream.makeStream(of: Data.self)
        let session = URLSession(configuration: configuration, delegate: Download(result), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: url).resume()
        for await data in stream { return thumbnail(data: data) }
        return nil
    }

    /// Одна сессия на картинку. Буфер доступен только на последовательной
    /// очереди делегата. Размер проверяем и для ответов без Content-Length.
    private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let result: AsyncStream<Data>.Continuation
        private var buffer: Data?

        init(_ result: AsyncStream<Data>.Continuation) { self.result = result }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        didReceive challenge: URLAuthenticationChallenge) async
            -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            else { return (.cancelAuthenticationChallenge, nil) }
            return (.performDefaultHandling, nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard let url = request.url, permitted(url), let original = task.originalRequest?.url,
                  original.host?.lowercased() == url.host?.lowercased(), original.port == url.port else { return nil }
            return request
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.expectedContentLength <= byteLimit else { return completionHandler(.cancel) }
            buffer = Data()
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard let count = buffer?.count, data.count <= byteLimit - count else {
                buffer = nil
                dataTask.cancel()
                return
            }
            buffer?.append(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error == nil, let buffer { result.yield(buffer) }
            result.finish()
        }
    }
}
