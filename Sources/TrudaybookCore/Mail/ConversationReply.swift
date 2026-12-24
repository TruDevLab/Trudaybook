import Foundation

/// Правка списка действует только на этот ответ. Исходные адресаты
/// письма и заголовки цепочки остаются прежними.
public struct ConversationRecipients: Equatable, Sendable {
    public private(set) var to: [Person]
    public private(set) var cc: [Person]

    public init(_ reply: OutgoingMail) {
        to = reply.to
        cc = reply.cc
    }

    public enum Addition { case added, duplicate, invalid }

    /// Имя тоже попадает в заголовок письма. Перенос в нём мог бы
    /// превратиться в ещё один заголовок при отправке через Exchange.
    public static func isValid(_ person: Person) -> Bool {
        Person.isValidAddress(person.address ?? "")
            && person.name?.rangeOfCharacter(from: .newlines) == nil
    }

    /// Вставленный список проверяем целиком. Адрес из другого поля
    /// нельзя молча перенести в «Кому» и отправить ему личный ответ.
    public mutating func add(_ people: [Person], copy: Bool) -> Addition {
        guard !people.isEmpty, people.allSatisfy(Self.isValid) else { return .invalid }
        var addresses = Set((to + cc).compactMap(\.normalizedAddress))
        for person in people {
            guard let address = person.normalizedAddress, addresses.insert(address).inserted else { return .duplicate }
        }
        if copy { cc += people } else { to += people }
        return .added
    }

    public mutating func remove(_ person: Person) {
        to.removeAll { $0 == person }
        cc.removeAll { $0 == person }
    }

    public mutating func move(_ person: Person) {
        if let index = to.firstIndex(of: person) {
            cc.append(to.remove(at: index))
        } else if let index = cc.firstIndex(of: person) {
            to.append(cc.remove(at: index))
        }
    }

    public func applying(to reply: OutgoingMail) -> OutgoingMail {
        var result = reply
        result.to = to
        result.cc = cc
        return result
    }
}

/// Копия уходит только по явной команде «Отправить всем».
public enum ConversationReply {
    public static func canSend(_ reply: OutgoingMail, text: String, files: [MailBody.Attachment], all: Bool) -> Bool {
        // MessageBuilder пропускает вложения без данных. Не отправляем
        // сообщение, которое дошло бы без выбранного пользователем файла.
        guard !reply.to.isEmpty, files.allSatisfy({ $0.data != nil }),
              !files.isEmpty || text.contains(where: { !$0.isWhitespace }) else { return false }
        let recipients = all ? reply.to + reply.cc : reply.to
        return recipients.allSatisfy(ConversationRecipients.isValid)
    }

    /// В локальном черновике RTFD и отправляемом письме подпись должна
    /// совпадать, а в поле ввода не должна накапливаться при автосохранении.
    @MainActor
    public static func body(text: NSAttributedString, signature: NSAttributedString) -> NSAttributedString {
        let body = NSMutableAttributedString(attributedString: text)
        if signature.length > 0 {
            body.append(NSAttributedString(string: "\n\n"))
            body.append(signature)
        }
        return body
    }

    @MainActor
    public static func compose(_ reply: OutgoingMail, text: NSAttributedString, files: [MailBody.Attachment],
                               all: Bool, signature: NSAttributedString) -> OutgoingMail {
        let message = body(text: text, signature: signature)
        let rendered = RichTextHTML.render(message, signature: signature.string)
        var mail = OutgoingMail(to: reply.to, cc: all ? reply.cc : [], subject: reply.subject,
                                text: message.string, html: rendered.html, inReplyTo: reply.inReplyTo,
                                references: reply.references, accountID: reply.accountID, attachments: files)
        mail.inlineImages = rendered.images
        return mail
    }
}
