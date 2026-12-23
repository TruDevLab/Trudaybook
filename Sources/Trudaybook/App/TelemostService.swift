import AppKit
import AuthenticationServices
import SwiftUI
import TrudaybookCore
import TrudaybookMail

/// Каждый пользователь входит в свой аккаунт в системном браузере.
/// Общий идентификатор приложения публичен, токен пользователя — в Связке ключей.
@MainActor
final class TelemostService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    private static let tokenAccount = "telemost-oauth"
    private static let clientIDKey = "telemostClientID"
    private let demo: Bool
    private let builtInClientID: String
    private var token: TelemostAPI.Token?
    private var session: ASWebAuthenticationSession?
    private weak var anchor: NSWindow?
    @Published private(set) var clientID: String
    @Published private(set) var connected = false
    @Published private(set) var signingIn = false
    @Published private(set) var notice: String?

    init(demo: Bool) {
        self.demo = demo
        builtInClientID = (Bundle.main.object(forInfoDictionaryKey: "TelemostClientID") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        clientID = demo ? "demo" : (builtInClientID.isEmpty
            ? UserDefaults.standard.string(forKey: Self.clientIDKey) ?? "" : builtInClientID)
        super.init()
        if demo {
            connected = true
        } else if !clientID.isEmpty,
                  let saved = Keychain.password(for: Self.tokenAccount),
                  let savedToken = try? JSONDecoder().decode(TelemostAPI.Token.self, from: Data(saved.utf8)),
                  savedToken.isValid(for: clientID) {
            token = savedToken
            connected = true
        }
    }

    /// В опубликованной сборке ClientID общий. Поле в настройках — для
    /// локальных сборок разработчика до регистрации публичного приложения.
    var needsClientID: Bool { builtInClientID.isEmpty && !demo }

    func signIn(clientID entered: String? = nil) {
        guard !signingIn else { return }
        let chosen = (entered ?? clientID).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chosen.isEmpty else { return }
        notice = nil
        if demo {
            connected = true
            return
        }
        guard let window = NSApp.keyWindow else {
            notice = String(localized: "Откройте окно Trudaybook и повторите вход.")
            return
        }
        let authorization = TelemostAPI.Authorization(clientID: chosen)
        anchor = window
        signingIn = true
        let login = ASWebAuthenticationSession(url: authorization.url, callback: .customScheme(TelemostAPI.callbackScheme)) { [weak self] url, error in
            Task { @MainActor in
                guard let self else { return }
                await self.finishSignIn(authorization, url: url, error: error)
            }
        }
        login.presentationContextProvider = self
        session = login
        // Браузер показывает системное окно входа, пароль приложение не получает.
        if !login.start() {
            signingIn = false
            session = nil
            notice = String(localized: "Не удалось открыть вход в Яндекс.")
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? NSApp.keyWindow ?? NSApp.mainWindow ?? NSWindow()
    }

    private func finishSignIn(_ authorization: TelemostAPI.Authorization, url: URL?, error: Error?) async {
        defer { session = nil; signingIn = false }
        if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin { return }
        guard let url else {
            notice = String(localized: "Не удалось войти в Яндекс.")
            return
        }
        do {
            let newToken = try await TelemostAPI.authorize(authorization, callback: url)
            let data = try JSONEncoder().encode(newToken)
            try Keychain.setPassword(String(decoding: data, as: UTF8.self), for: Self.tokenAccount, label: "Trudaybook Telemost")
            clientID = authorization.clientID
            UserDefaults.standard.set(clientID, forKey: Self.clientIDKey)
            token = newToken
            connected = true
        } catch {
            notice = message(for: error)
        }
    }

    func signOut() {
        guard !signingIn else { return }
        notice = nil
        do {
            if !demo {
                // Перезапись с проверкой результата: при отказе Связки ключей
                // нельзя показывать, будто секрет уже удалён.
                try Keychain.setPassword("", for: Self.tokenAccount, label: "Trudaybook Telemost")
            }
            token = nil
            connected = false
        } catch {
            notice = message(for: error)
        }
    }

    func create(_ access: TelemostAPI.Access) async throws -> URL {
        if demo { return URL(string: "https://telemost.yandex.ru/j/12345678901234")! }
        guard let token, token.isValid(for: clientID) else {
            connected = false
            throw TelemostAPI.Failure.authorizationRequired
        }
        do {
            return try await TelemostAPI.create(access: access, token: token)
        } catch TelemostAPI.Failure.authorizationRequired {
            self.token = nil
            connected = false
            throw TelemostAPI.Failure.authorizationRequired
        }
    }

    private func message(for error: Error) -> String {
        if let error = error as? TelemostAPI.Failure { return error.localizedDescription }
        if let error = error as? Keychain.Failure { return error.localizedDescription }
        return String(localized: "Не удалось сохранить вход в Телемост.")
    }
}
