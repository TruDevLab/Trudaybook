import SwiftUI
import AppKit
import TrudaybookCore

/// Один и тот же вход доступен в настройках и при создании первой встречи.
struct TelemostConnectionView: View {
    @ObservedObject var service: TelemostService
    @ViewState private var enteredClientID = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if service.connected {
                HStack {
                    Label("Телемост подключён", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Palette.successText)
                    Spacer(minLength: Space.sm)
                    Button("Выйти") { service.signOut() }
                        .disabled(service.signingIn)
                }
            } else {
                if service.needsClientID {
                    TextField("ClientID приложения Яндекс", text: $enteredClientID)
                        .textFieldStyle(GlassTextFieldStyle())
                        .disabled(service.signingIn)
                    SettingsHint(String(localized: "Для этой сборки нужно указать ClientID зарегистрированного приложения Trudaybook с правом создавать встречи в Телемосте."))
                    Link("Регистрация приложения в Яндекс OAuth", destination: URL(string: "https://oauth.yandex.ru/client/new/id/")!)
                        .font(.caption)
                }
                HStack(spacing: Space.sm) {
                    Button("Войти в Яндекс") {
                        service.signIn(clientID: service.needsClientID ? enteredClientID : nil)
                    }
                    .disabled(service.signingIn || (service.needsClientID && enteredClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    if service.signingIn { ProgressView().controlSize(.small) }
                }
                SettingsHint(String(localized: "Вход откроется в браузере. Trudaybook запрашивает только разрешение создавать видеовстречи."))
            }
            if let notice = service.notice { InlineNotice(notice).font(.caption) }
        }
        .onAppear { enteredClientID = service.clientID }
    }
}
