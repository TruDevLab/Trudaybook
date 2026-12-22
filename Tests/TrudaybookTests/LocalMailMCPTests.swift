import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Инструменты почты MCP")
struct LocalMailMCPTests {
    @Test func onlyApprovedOperationsAreAdvertised() throws {
        let response = try respond(method: "tools/list") { _ in
            Issue.record("Listing tools should not touch the mailbox")
            return nil
        }
        let result = try #require(response["result"] as? [String: Any])
        let tools = try #require(result["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == [
            "search_inbox", "read_message", "prepare_reply", "archive_message", "list_calendar_events", "prepare_event",
        ])
    }

    @Test func malformedAndWriteRequestsNeverReachTheMailbox() throws {
        let ids = UUID().uuidString
        let requests: [(String, [String: Any])] = [
            ("send_mail", ["message_id": ids]),
            ("send_event", [:]),
            ("get_attachment", ["message_id": ids]),
            ("archive_message", ["message_id": ids, "confirmed": true]),
            ("prepare_reply", ["message_id": ids, "text": "Test", "to": "elsewhere@example.test"]),
            ("read_message", ["message_id": "mail:demo:raw-server-id"]),
            ("search_inbox", ["query": "*", "folder": "Sent"]),
            ("search_inbox", ["query": String(repeating: "я", count: 151)]),
        ]
        for (name, args) in requests {
            let response = try respond(method: "tools/call", params: ["name": name, "arguments": args]) { _ in
                Issue.record("Disallowed call reached the mailbox")
                return nil
            }
            #expect(response["error"] != nil)
        }
    }

    @Test func calendarUsesExplicitOffsetsAndBoundedIntervals() throws {
        let start = "2026-09-23T12:15:00+03:00"
        let end = "2026-09-23T10:00:00Z"
        let action = LocalMailMCP.Action(name: "list_calendar_events", arguments: ["start": start, "end": end])
        guard case .listEvents(let range) = action else {
            Issue.record("Expected an explicit event range")
            return
        }
        let duration = try #require(range).duration
        #expect(duration == 2_700)
        #expect(LocalMailMCP.Action(name: "list_calendar_events", arguments: [:]) == .listEvents(nil))
        #expect(LocalMailMCP.Action(name: "list_calendar_events", arguments: ["start": end, "end": start]) == nil)
        #expect(LocalMailMCP.Action(name: "list_calendar_events",
                                  arguments: ["start": start, "end": "2027-01-01T10:00:00Z"]) == nil)
        #expect(LocalMailMCP.Action(name: "list_calendar_events",
                                  arguments: ["start": "2026-09-23T09:00:00", "end": end]) == nil)
    }

    @Test func eventToolOnlyPreparesEditableDraft() throws {
        let fields: [String: Any] = [
            "title": "Планирование", "start": "2026-09-23T12:15:00+03:00", "end": "2026-09-23T13:00:00+03:00",
            "notes": "Повестка", "attendees": ["guest@example.test"],
        ]
        let action = LocalMailMCP.Action(name: "prepare_event", arguments: fields)
        guard case .prepareEvent(let draft) = action else {
            Issue.record("Expected an event draft")
            return
        }
        #expect(draft.title == "Планирование")
        #expect(draft.attendees.map(\.address) == ["guest@example.test"])
        #expect(draft.calendarID == nil)
        var tampered = fields
        tampered["send"] = true
        #expect(LocalMailMCP.Action(name: "prepare_event", arguments: tampered) == nil)
        tampered = fields
        tampered["attendees"] = ["guest@example.test\nCc: other@example.test"]
        #expect(LocalMailMCP.Action(name: "prepare_event", arguments: tampered) == nil)
    }

    @Test func validRequestIsForwardedAndResponsePreservesID() throws {
        let response = try respond(method: "tools/call", params: ["name": "search_inbox", "arguments": ["query": "*"]]) { data in
            let call = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            #expect(call?["name"] as? String == "search_inbox")
            #expect((call?["arguments"] as? [String: String])?["query"] == "*")
            return LocalMailMCP.encode(LocalMailMCP.success(["messages": []]))
        }
        #expect(response["id"] as? String == "test-id")
        #expect(response["result"] != nil)
    }

    @Test func clientsCanOmitArgumentsForCalendar() throws {
        let response = try respond(method: "tools/call", params: ["name": "list_calendar_events"]) { data in
            let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            #expect((message?["arguments"] as? [String: Any])?.isEmpty == true)
            return LocalMailMCP.encode(LocalMailMCP.success(["events": []]))
        }
        #expect(response["result"] != nil)
        let malformed = try respond(method: "tools/call", params: ["name": "list_calendar_events", "arguments": "invalid"]) { _ in
            Issue.record("Malformed arguments reached the calendar")
            return nil
        }
        #expect(malformed["error"] != nil)
    }

    @Test func clientCommandsUseStdioAndQuotePath() {
        let path = "/Applications/Trudaybook Demo.app/Contents/MacOS/Trudaybook"
        #expect(LocalMailMCP.clientCommand(executable: path, claude: false, demo: true) ==
                "codex mcp add trudaybook -- '\(path)' --mcp --demo")
        #expect(LocalMailMCP.clientCommand(executable: path, claude: true) ==
                "claude mcp add --scope user --transport stdio trudaybook -- '\(path)' --mcp")
    }

    private func respond(method: String, params: [String: Any] = [:],
                         call: (Data) -> Data?) throws -> [String: Any] {
        let data = try #require(LocalMailMCP.encode([
            "jsonrpc": "2.0", "id": "test-id", "method": method, "params": params,
        ]))
        let responseData = LocalMailMCP.response(to: data, call: call)
        let response = try #require(responseData)
        return try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
    }
}
