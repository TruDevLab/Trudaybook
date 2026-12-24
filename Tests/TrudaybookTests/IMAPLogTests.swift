import Testing
@testable import TrudaybookMail

@Suite("Журнал обмена с почтой")
struct IMAPLogTests {
    @Test("Скрываем тему, поисковую фразу, идентификатор письма и их повтор в ответе", arguments: [
        "UID SEARCH SUBJECT \"Private notes\"", "UID SEARCH CHARSET UTF-8 TEXT",
        "UID SEARCH HEADER Message-ID \"<a@example.test>\""
    ])
    func search(_ command: String) {
        let entry = IMAPClient.LogEntry(command, redacted: false)
        #expect(entry.command == "UID SEARCH ***")
        #expect(entry.response("NO", command) == "NO")
    }

    @Test("Скрываем данные входа и сохраняем обычную диагностику")
    func otherCommands() {
        let login = IMAPClient.LogEntry("LOGIN name password", redacted: true)
        #expect(login.command == "LOGIN ***")
        #expect(login.response("NO", "name password") == "NO")
        let check = IMAPClient.LogEntry("NOOP", redacted: false)
        #expect(check.command == "NOOP")
        #expect(check.response("OK", "completed") == "OK completed")
    }
}
