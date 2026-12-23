import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Телемост: OAuth и создание видеовстреч")
struct TelemostAPITests {
    private let authorization = TelemostAPI.Authorization(clientID: "test-client",
        verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "test-state")

    private var callback: URL {
        URL(string: "\(TelemostAPI.redirectURI)?code=test%2Bcode&state=test-state")!
    }

    @Test("Только право на создание встреч, PKCE S256 и проверка state")
    func oauthRequest() throws {
        let components = try #require(URLComponents(url: authorization.url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })
        #expect(components.host == "oauth.yandex.ru")
        #expect(items["scope"] == "telemost-api:conferences.create")
        #expect(items["redirect_uri"] == TelemostAPI.redirectURI)
        #expect(items["state"] == "test-state")
        #expect(items["code_challenge_method"] == "S256")
        #expect(items["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let body = try #require(try authorization.tokenRequest(callback: callback).httpBody)
        let encoded = String(decoding: body, as: UTF8.self)
        #expect(encoded.contains("code=test%2Bcode"))
        #expect(encoded.contains("code_verifier="))
        #expect(!encoded.contains("client_secret"))
        for invalid in ["\(TelemostAPI.redirectURI)?code=x&state=other",
                        "\(TelemostAPI.redirectURI)?code=x&state=test-state&state=other",
                        "\(TelemostAPI.callbackScheme):/wrong?code=x&state=test-state"] {
            #expect(throws: TelemostAPI.Failure.invalidCallback) {
                try authorization.tokenRequest(callback: URL(string: invalid)!)
            }
        }
    }

    private func token() async throws -> TelemostAPI.Token {
        try await TelemostAPI.authorize(authorization, callback: callback, transport: { request in
            #expect(request.url?.absoluteString == "https://oauth.yandex.ru/token")
            #expect(request.httpMethod == "POST")
            return Self.response(request, 200, #"{"access_token":"synthetic-token","expires_in":3600,"scope":"telemost-api:conferences.create"}"#)
        })
    }

    @Test("Режим комнаты ожидания и ссылка; данные календаря не передаются")
    func createConference() async throws {
        let token = try await token()
        for access in [TelemostAPI.Access.everyone, .organization, .organizers] {
            let url = try await TelemostAPI.create(access: access, token: token, transport: { request in
                #expect(request.url?.absoluteString == "https://cloud-api.yandex.net/v1/telemost-api/conferences")
                #expect(request.httpMethod == "POST")
                #expect(request.value(forHTTPHeaderField: "Authorization") == "OAuth synthetic-token")
                let body = try #require(request.httpBody)
                let fields = try JSONDecoder().decode([String: String].self, from: body)
                #expect(fields == ["waiting_room_level": access.rawValue])
                return Self.response(request, 201, #"{"id":"12345678901234","join_url":"https://telemost.yandex.ru/j/12345678901234"}"#)
            })
            #expect(url.absoluteString == "https://telemost.yandex.ru/j/12345678901234")
            #expect(MeetingLinkHistory.inserting(url, into: "Переговорная").hasSuffix(url.absoluteString))
        }
    }

    @Test("Чужой хост не принимается, ошибка доступа возвращает запрос входа")
    func invalidConferenceResponse() async throws {
        let token = try await token()
        for address in ["http://telemost.yandex.ru/j/12345678901234", "https://telemost.yandex.ru.example.test/j/12345678901234"] {
            await #expect(throws: TelemostAPI.Failure.invalidResponse) {
                try await TelemostAPI.create(access: .everyone, token: token, transport: { request in
                    Self.response(request, 201, "{\"join_url\":\"\(address)\"}")
                })
            }
        }
        await #expect(throws: TelemostAPI.Failure.authorizationRequired) {
            try await TelemostAPI.create(access: .everyone, token: token, transport: { request in
                Self.response(request, 401, "{}")
            })
        }
    }

    @Test("Новая встреча с созданной ссылкой сохраняется в календаре")
    @MainActor
    func savedMeetingLink() async throws {
        let now = Date()
        let calendar = DemoCalendar(clock: { now })
        let url = "https://telemost.yandex.ru/j/12345678901234"
        let draft = EventDraft(title: "Проверка Телемоста", start: now,
                               end: now.addingTimeInterval(1800), location: url)
        try await calendar.create(draft)
        let items = await calendar.items(from: now.addingTimeInterval(-3600), to: now.addingTimeInterval(3600))
        let item = try #require(items.first { $0.title == draft.title })
        #expect(item.event?.link?.provider == .telemost)
        #expect(item.event?.link?.url.absoluteString == url)
    }

    private static func response(_ request: URLRequest, _ status: Int, _ body: String) -> (Data, URLResponse) {
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status,
                                        httpVersion: "HTTP/1.1", headerFields: nil)!)
    }
}
