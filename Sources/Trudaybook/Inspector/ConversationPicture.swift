import SwiftUI
import TrudaybookCore
import TrudaybookMail

struct ConversationPictureOptions: View {
    @Binding var allowRemote: Bool
    @ViewState private var presented = false

    var body: some View {
        BarIconButton(symbol: allowRemote ? "photo.fill" : "photo", tint: allowRemote ? .accentColor : nil,
                      help: String(localized: "Картинки и подписи в чате")) { presented.toggle() }
            .popover(isPresented: $presented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: Space.md) {
                    Toggle(isOn: $allowRemote) {
                        Text("Загружать из сети в этом чате").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(ConversationPicture.loadHelp)
                        .font(.callout).foregroundStyle(Palette.secondaryText)
                    Divider().padding(.vertical, Space.xs)
                    ChatSignaturePicker()
                }
                .toggleStyle(GlassSwitchStyle())
                .frame(width: 300)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Space.xxl)
            }
    }
}

struct ChatSignaturePicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Подписи и баннеры во всех чатах")
            CapsulePicker("Подписи и баннеры во всех чатах", selection: $model.chatSignatureMode,
                          values: ChatSignatureMode.allCases) { mode in
                switch mode {
                case .hidden: Text("Скрыть")
                case .text: Text("Без картинок")
                case .full: Text("Целиком")
                }
            }
            if model.chatSignatureMode == .hidden {
                Text("Нажмите «…» под сообщением, чтобы увидеть скрытую часть письма.")
                    .font(.callout).foregroundStyle(Palette.secondaryText)
            }
        }
    }
}

struct ConversationPicture: View {
    let picture: ConversationMessage.Picture
    @Binding var allowRemote: Bool

    static var loadHelp: String {
        String(localized: "Загрузить картинки из сети, пока открыт этот чат. Отправитель может узнать об открытии письма.")
    }

    var body: some View {
        if case .remote = picture.source, !allowRemote {
            Button { allowRemote = true } label: {
                Label("Загрузить картинки в чате", systemImage: "photo")
                    .font(.callout)
            }
            .buttonStyle(.link)
            .help(Self.loadHelp)
        } else {
            // Отзыв разрешения убирает и миниатюру, и задачу её загрузки.
            Thumbnail(picture: picture)
        }
    }

    private struct Thumbnail: View {
        let picture: ConversationMessage.Picture
        @ViewState private var visible = false
        @ViewState private var image: CGImage?
        @ViewState private var failed = false
        @ViewState private var enlarged = false

        var body: some View {
            Group {
                if let image {
                    Button { enlarged = true } label: {
                        drawing(image)
                            .frame(maxWidth: min(440, CGFloat(picture.width ?? image.width)), maxHeight: 300, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.sm))
                    }
                    .buttonStyle(.plain)
                    .labelHelp(picture.alt.isEmpty ? String(localized: "Открыть картинку") : picture.alt)
                    .popover(isPresented: $enlarged) {
                        let scale = min(760 / CGFloat(image.width), 560 / CGFloat(image.height))
                        drawing(image)
                            .frame(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                            .padding(Space.lg)
                    }
                } else if failed {
                    Label("Картинка недоступна", systemImage: "photo.badge.exclamationmark")
                        .foregroundStyle(Palette.secondaryText)
                        .font(.callout)
                        .help(picture.alt)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            // У длинного письма видимая доля может быть совсем небольшой.
            // Смотрим на место картинки, чтобы не загружать невидимый хвост.
            .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
            .task(id: visible) {
                guard visible, image == nil, !failed else { return }
                let loaded: CGImage?
                switch picture.source {
                case .embedded(let data):
                    loaded = await Task.detached(priority: .utility) {
                        ConversationImageLoader.thumbnail(data: data)
                    }.value
                case .remote(let url):
                    loaded = await ConversationImageLoader.thumbnail(url: url)
                case .unavailable:
                    loaded = nil
                }
                guard !Task.isCancelled else { return }
                image = loaded
                failed = loaded == nil
            }
        }

        private func drawing(_ image: CGImage) -> some View {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        }
    }
}
