import Foundation
import CryptoKit

/// Создание ссылки через официальный API Телемоста. Сведения о событии и
/// участниках остаются в календаре: сервису достаточно режима комнаты ожидания.
public enum TelemostAPI {
    public static let scope = "telemost-api:conferences.create"
    public static let callbackScheme = "com.trudaybook.telemost"
    public static let redirectURI = "\(callbackScheme):/oauth2/yandex"

    public enum Access: String, Sendable {
        case everyone = "PUBLIC"
        case organization = "ORGANIZATION"
        case organizers = "ADMINS"
    }

    public struct Token: Codable, Sendable {
        public let clientID: String
        fileprivate let accessToken: String
        public let expiresAt: Date

        public func isValid(for clientID: String, now: Date = Date()) -> Bool {
            self.clientID == clientID && !accessToken.isEmpty && expiresAt > now
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case authorizationRequired, authorizationRejected, invalidCallback
        case insufficientPermissions, forbidden, rateLimited, invalidResponse
        case network, http(Int)

        public var errorDescription: String? {
            switch self {
            case .authorizationRequired: String(localized: "Войдите в Телемост заново.")
            case .authorizationRejected: String(localized: "Яндекс не подтвердил вход. Попробуйте ещё раз.")
            case .invalidCallback: String(localized: "Не удалось подтвердить безопасность ответа Яндекса.")
            case .insufficientPermissions: String(localized: "Яндекс не предоставил разрешение на создание встреч.")
            case .forbidden: String(localized: "Телемост не разрешил встречу с этим уровнем доступа.")
            case .rateLimited: String(localized: "Слишком много запросов к Телемосту. Попробуйте позже.")
            case .invalidResponse: String(localized: "Телемост вернул неожиданный ответ.")
            case .network: String(localized: "Не удалось связаться с Яндексом. Проверьте подключение.")
            case .http(let code): String(localized: "Ошибка Телемоста: HTTP \(code)")
            }
        }
    }

    /// PKCE защищает код даже при перехвате схемы ссылки другим приложением.
    /// `state` дополнительно связывает ответ с конкретным сеансом входа.
    public struct Authorization: Sendable {
        public let clientID: String
        private let verifier: String
        private let state: String

        public init(clientID: String) {
            self.init(clientID: clientID, verifier: UUID().uuidString + UUID().uuidString, state: UUID().uuidString)
        }

        init(clientID: String, verifier: String, state: String) {
            self.clientID = clientID
            self.verifier = verifier
            self.state = state
        }

        public var url: URL {
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return TelemostAPI.url("https://oauth.yandex.ru/authorize", fields: [
                ("response_type", "code"), ("client_id", clientID), ("scope", scope),
                ("redirect_uri", redirectURI), ("state", state), ("force_confirm", "yes"),
                ("code_challenge", challenge), ("code_challenge_method", "S256"),
            ])
        }

        func tokenRequest(callback: URL) throws -> URLRequest {
            guard let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
                  parts.scheme?.lowercased() == callbackScheme, parts.host == nil,
                  parts.path == "/oauth2/yandex", parts.fragment == nil,
                  let items = parts.queryItems,
                  items.filter({ $0.name == "state" }).map(\.value) == [state] else {
                throw Failure.invalidCallback
            }
            guard !items.contains(where: { $0.name == "error" }) else { throw Failure.authorizationRejected }
            let codes = items.filter { $0.name == "code" }
            guard codes.count == 1, let code = codes.first?.value, !code.isEmpty else { throw Failure.invalidCallback }
            var request = URLRequest(url: URL(string: "https://oauth.yandex.ru/token")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(TelemostAPI.form([("grant_type", "authorization_code"), ("code", code),
                                                       ("client_id", clientID), ("code_verifier", verifier)]).utf8)
            return request
        }
    }

    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static func authorize(_ authorization: Authorization, callback: URL,
                                 transport: Transport = { try await send($0) }, now: Date = Date()) async throws -> Token {
        let request = try authorization.tokenRequest(callback: callback)
        let (data, status) = try await perform(request, transport: transport)
        guard status == 200 else { throw Failure.authorizationRejected }
        struct Reply: Decodable {
            let access_token: String
            let expires_in: TimeInterval
            let scope: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              !reply.access_token.isEmpty, !reply.access_token.contains(where: \.isNewline),
              reply.expires_in.isFinite, reply.expires_in > 0 else { throw Failure.invalidResponse }
        if let scope = reply.scope, !scope.split(separator: " ").contains(Substring(Self.scope)) {
            throw Failure.insufficientPermissions
        }
        return Token(clientID: authorization.clientID, accessToken: reply.access_token,
                     expiresAt: now.addingTimeInterval(reply.expires_in))
    }

    public static func create(access: Access, token: Token, transport: Transport = { try await send($0) }) async throws -> URL {
        guard token.isValid(for: token.clientID) else { throw Failure.authorizationRequired }
        var request = URLRequest(url: URL(string: "https://cloud-api.yandex.net/v1/telemost-api/conferences")!)
        request.httpMethod = "POST"
        request.setValue("OAuth \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["waiting_room_level": access.rawValue])
        let (data, status) = try await perform(request, transport: transport)
        switch status {
        case 201: break
        case 401, 410: throw Failure.authorizationRequired
        case 403: throw Failure.forbidden
        case 429: throw Failure.rateLimited
        default: throw Failure.http(status)
        }
        struct Reply: Decodable { let join_url: URL }
        guard let response = try? JSONDecoder().decode(Reply.self, from: data),
              let parts = URLComponents(url: response.join_url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, parts.port == nil,
              let link = MeetingLink.extract(url: response.join_url, location: nil, notes: nil),
              link.provider == .telemost, link.nativeApp != nil else { throw Failure.invalidResponse }
        return response.join_url
    }

    private static func url(_ address: String, fields: [(String, String)]) -> URL {
        var components = URLComponents(string: address)!
        components.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.url!
    }

    private static func form(_ fields: [(String, String)]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&")
    }

    private static func perform(_ request: URLRequest, transport: Transport) async throws -> (Data, Int) {
        let result: (Data, URLResponse)
        do { result = try await transport(request) }
        catch is CancellationError { throw CancellationError() }
        catch { throw Failure.network }
        guard let response = result.1 as? HTTPURLResponse else { throw Failure.invalidResponse }
        return (result.0, response.statusCode)
    }

    /// Перенаправления запрещены: OAuth-токен и код предназначены только
    /// указанным выше HTTPS-адресам, даже если сервер предлагает другой URL.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    public static func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }
}
