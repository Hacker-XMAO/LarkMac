import Foundation
import XCTest
@testable import LarkMac

final class LarkMacTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar.local
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func testMondayGridAndLeapDay() {
        let days = calendar.grid(for: date("2024-02-10T11:00:00+08:00"))
        XCTAssertEqual(days.count, 35)
        XCTAssertEqual(days.first, date("2024-01-29T00:00:00+08:00"))
        XCTAssertEqual(days[31], date("2024-02-29T00:00:00+08:00"))
        XCTAssertEqual(days.last, date("2024-03-03T00:00:00+08:00"))
        XCTAssertEqual(calendar.grid(for: date("2026-03-01T00:00:00+08:00")).count, 42)
        XCTAssertEqual(calendar.grid(for: date("2021-02-01T00:00:00+08:00")).count, 28)
    }

    func testAgendaAndRecurrence() throws {
        let data = Data(#"""
        {"ok":true,"identity":"user","data":[
          {"event_id":"a","summary":"  例会  ","start_time":{"datetime":"2026-12-01T05:45:00Z"},"end_time":{"datetime":"2026-12-01T14:30:00+08:00"},"location":{"name":"A307"}},
          {"event_id":"a","start_time":{"datetime":"2026-12-01T05:45:00Z"},"end_time":{"datetime":"2026-12-01T06:30:00Z"}},
          {"event_id":"a","start_time":{"datetime":"2026-12-02T05:45:00.500Z"},"end_time":{"datetime":"2026-12-02T06:30:00Z"}},
          {"event_id":"d","summary":"全天","start_time":{"date":"2026-12-01"},"end_time":{"date":"2026-12-02"}},
          {"status":"cancelled"}
        ]}
        """#.utf8)
        let events = try Event.decode(data, calendar: calendar)
        XCTAssertEqual(events.map(\.title), ["全天", "例会", "无标题日程"])
        XCTAssertEqual(events[1].location, "A307")
        XCTAssertEqual(calendar.timeLabel(events[1].start), "13:45")
        XCTAssertEqual(events[0].end, date("2026-12-03T00:00:00+08:00"))
        XCTAssertNotEqual(events[1].id, events[2].id)
    }

    func testOvernightAndMidnight() throws {
        let event = Event(id: "1", title: "跨天", location: nil,
                          start: date("2026-11-30T23:30:00+08:00"),
                          end: date("2026-12-02T00:00:00+08:00"), allDay: false)
        let day = date("2026-12-01T00:00:00+08:00")
        XCTAssertTrue(event.overlaps(calendar.dateInterval(of: .day, for: event.start)!))
        XCTAssertTrue(event.overlaps(calendar.dateInterval(of: .day, for: day)!))
        XCTAssertFalse(event.overlaps(calendar.dateInterval(of: .day, for: event.end)!))
        XCTAssertEqual(event.timeRange(on: day, calendar: calendar).1, "24:00")
    }

    func testDaylightSavingAllDay() throws {
        var local = calendar
        local.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let data = Data(#"{"ok":true,"data":[{"start_time":{"date":"2026-03-08"},"end_time":{"date":"2026-03-08"}}]}"#.utf8)
        let item = try XCTUnwrap(Event.decode(data, calendar: local).first)
        XCTAssertEqual(item.end.timeIntervalSince(item.start), 23 * 3600)
        XCTAssertEqual(local.timeLabel(item.end), "00:00")
    }

    func testFailedResponseIsNotAnEmptyCalendar() throws {
        XCTAssertThrowsError(try Event.decode(Data(#"{"ok":false}"#.utf8), calendar: calendar))
        XCTAssertThrowsError(try Event.decode(Data(#"{"ok":true,"data":[{}]}"#.utf8), calendar: calendar))
        XCTAssertEqual(try Event.decode(Data(#"{"ok":true,"data":[]}"#.utf8), calendar: calendar), [])
    }

    func testVerificationLinks() {
        let url = "https://accounts.feishu.cn/verify?user_code=DEMO"
        XCTAssertEqual(LarkCLI.verificationURL(line: #"{"event":"device_authorization","verification_uri_complete":"\#(url)"}"#,
                                               stage: .authorize)?.absoluteString, url)
        XCTAssertNotNil(LarkCLI.verificationURL(line: "  https://open.feishu.cn/new?from=cli", stage: .configure))
        for invalid in ["http://feishu.cn", "https://fakefeishu.cn", "https://user@feishu.cn",
                        "https://feishu.cn.example.org", "file:///tmp/a", "https://other.com"] {
            XCTAssertNil(LarkCLI.verificationURL(line: invalid + "?from=cli", stage: .configure))
        }
    }

    func stub(_ body: String) throws -> LarkCLI {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        let script = url.appendingPathComponent("lark-cli")
        try ("#!/bin/sh\nset -eu\n" + body).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return LarkCLI(executable: script, directory: url)
    }

    func testFirstLoginReadAndLogout() async throws {
        let cli = try stub(#"""
        cd "$LARKSUITE_CLI_CONFIG_DIR"
        case "$1 $2" in
          "config init")
            test "$*" = "config init --new --brand feishu --lang zh"
            printf '  https://open.feishu.cn/register?from=' >&2
            printf 'cli\n' >&2
            touch config.json ;;
          "auth login")
            test "$*" = "auth login --scope calendar:calendar.event:read task:task:read task:task:write --json"
            echo '{"event":"device_authorization","verification_uri_complete":"https://accounts.feishu.cn/verify"}'
            touch session ;;
          "auth status")
            if test -f session; then echo '{"identity":"user"}'; else echo '{"identity":"bot"}'; fi ;;
          "calendar +agenda")
            test "$*" = "calendar +agenda --as user --format json --start 2024-01-28T16:00:00Z --end 2024-03-03T15:59:59Z"
            echo '{"ok":true,"data":[]}' ;;
          "auth logout") unlink session ;;
          *) exit 1 ;;
        esac
        """#)
        let initial = try await cli.signedIn()
        XCTAssertFalse(initial)
        let config = expectation(description: "register")
        let auth = expectation(description: "authorize")
        try await cli.login { stage, _ in (stage == .configure ? config : auth).fulfill() }
        await fulfillment(of: [config, auth], timeout: 2, enforceOrder: true)
        let signed = try await cli.signedIn()
        XCTAssertTrue(signed)
        let days = calendar.grid(for: date("2024-02-10T11:00:00+08:00"))
        let result = try await cli.agenda(days: days, calendar: calendar)
        XCTAssertEqual(result.count, 0)
        try await cli.logout()
        let remaining = try await cli.signedIn()
        XCTAssertFalse(remaining)
        XCTAssertTrue(cli.configured)
    }

    func testCancelledPollingStopsChild() async throws {
        let cli = try stub(#"""
        echo 'https://open.feishu.cn/register?from=cli' >&2
        exec /bin/sleep 10
        """#)
        let started = expectation(description: "polling")
        let task = Task { try await cli.login { _, _ in started.fulfill() } }
        await fulfillment(of: [started], timeout: 2)
        let time = Date()
        task.cancel()
        do { try await task.value; XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertLessThan(Date().timeIntervalSince(time), 3)
    }
}
