import Foundation
import TrudaybookCore
import TrudaybookMail

/// Снимок нужен один раз за открытие палитры, иначе при каждом нажатии
/// пришлось бы заново расшифровывать заголовки всех ящиков.
struct QuickMailIndex: Sendable {
    var documents: [QuickDocument] = []
    var items: [String: TimelineItem] = [:]

    static func load(provider: any MailProvider, folders: [MailFolder], excluded: Set<String>,
                     previews: [String: String]) async -> QuickMailIndex {
        var index = QuickMailIndex()
        let byID = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let own = provider.ownAddresses
        let letters = await provider.localMessages()
        index.documents.reserveCapacity(letters.count)
        index.items.reserveCapacity(letters.count)
        for item in letters {
            guard !Task.isCancelled else { return QuickMailIndex() }
            guard let mail = item.mail, !mail.movedAway, !excluded.contains(item.id),
                  index.items[item.id] == nil else { continue }
            let folder = MailItemID.folderID(of: item.id).flatMap { byID[$0] }
            let outgoing = mail.from.normalizedAddress.map(own.contains) == true
            let peer = outgoing ? mail.to.first ?? mail.from : mail.from
            let subtitle = [peer.display, folder?.name, folder?.accountName].compactMap { $0 }.joined(separator: " · ")
            var people = [mail.from]
            if let reply = mail.replyTo { people.append(reply) }
            people += mail.to
            people += mail.cc
            let text = [Person.formatList(people), folder?.path ?? "", mail.snippet, previews[item.id] ?? ""]
                .joined(separator: "\n")
            let title = item.title.isEmpty ? String(localized: "(без темы)") : item.title
            index.documents.append(QuickDocument(kind: .mail, id: item.id, title: title,
                                                  subtitle: subtitle, text: text, date: item.time))
            index.items[item.id] = item
        }
        return index
    }
}

extension AppModel {
    func quickMailIndex() async -> QuickMailIndex {
        let source = quickMailProvider
        let index = await QuickMailIndex.load(provider: source, folders: folders, excluded: quickMailExclusions,
                                              previews: quickMailPreviews)
        return source === quickMailProvider && !Task.isCancelled ? index : QuickMailIndex()
    }

    func openQuickMail(_ item: TimelineItem) -> Bool {
        guard let account = item.mail?.accountID,
              (quickMailProvider as? CombinedMailProvider)?.boxes.contains(where: { $0.accountID == account })
                ?? ((quickMailProvider as? DemoMailProvider)?.accountID == account) else {
            errorMessage = String(localized: "Ящик этого письма отключён")
            return false
        }
        guard !quickMailExclusions.contains(item.id), item.mail?.movedAway != true else {
            errorMessage = String(localized: "Письмо недоступно")
            return false
        }
        // isDraft проверяет только текущую папку. Из палитры черновик
        // продолжают в отдельном окне даже при открытом календаре.
        let folderID = MailItemID.folderID(of: item.id)
        if draftItems.contains(where: { $0.id == item.id }) || folders.contains(where: { $0.id == folderID && $0.role == .drafts }) {
            continueDraft(item, inWindow: true)
        } else {
            LetterWindow.show(item, model: self)
        }
        return true
    }
}
