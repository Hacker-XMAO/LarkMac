import AppKit
import XCTest
@testable import LarkMac

extension LarkMacTests {
    @MainActor
    private func waitFor(_ ready: () -> Bool) async throws {
        for _ in 0..<300 {
            if ready() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Operation did not finish")
    }

    @MainActor
    func testTaskAssignmentRetryCompleteReopenAndMore() async throws {
        let cli = try stub(#"""
        cd "$LARKSUITE_CLI_CONFIG_DIR"
        case "$1 $2" in
          "auth status")
            echo '{"identity":"user","identities":{"user":{"scope":"task:task:read task:task:write","openId":"ou_myself"}}}' ;;
          "task +get-my-tasks")
            case "$*" in
              *--complete=true*)
                echo '{"ok":true,"data":{"items":[{"guid":"c","summary":"归档","completed":true}],"has_more":false}}' ;;
              *--page-token=abc*)
                echo '{"ok":true,"data":{"items":[{"guid":"b","summary":"排期","completed":false}],"has_more":false}}' ;;
              *)
                test "$*" = "task +get-my-tasks --complete=false --page-limit 1 --as user --format json"
                echo '{"ok":true,"data":{"items":[{"guid":"a","summary":"开会","completed":false,"due_at":"2026-12-01T14:00:00+08:00"}],"has_more":true,"page_token":"abc"}}' ;;
            esac ;;
          "task +create")
            test "$3" = '--summary=-整理 "Q4" $HOME'
            test "$4 $5 $6" = "--assignee ou_myself --idempotency-key"
            test "$8 $9" = "--as user"
            if ! test -f key; then echo "$7" > key; exit 4; fi
            test "$(cat key)" = "$7"
            echo '{"ok":true,"data":{"guid":"created"}}' ;;
          "task +complete")
            test "$*" = "task +complete --task-id created --as user --format json"
            echo '{"ok":true,"data":{"guid":"created","status":"done"}}' ;;
          "task +reopen")
            test "$*" = "task +reopen --task-id created --as user --format json"
            echo '{"ok":true,"data":{"guid":"created","status":"todo"}}' ;;
          *) exit 1 ;;
        esac
        """#)
        let model = TaskListModel(cli: cli)
        model.refresh()
        try await waitFor { !model.busy }
        XCTAssertEqual(model.pending.first?.summary, "开会")
        XCTAssertNotNil(model.pending.first?.dueAt)
        model.loadMore()
        try await waitFor { !model.busy }
        XCTAssertEqual(model.pending.map(\.id), ["a", "b"])
        XCTAssertNil(model.morePending)
        model.toggleFinished()
        try await waitFor { !model.busy }
        XCTAssertEqual(model.finished.map(\.id), ["c"])
        model.draft = "    "
        XCTAssertFalse(model.canCreate)
        model.draft = #"  -整理 "Q4" $HOME  "#
        model.create()
        model.create()
        XCTAssertTrue(model.writing)
        try await waitFor { !model.busy }
        XCTAssertNotNil(model.error)
        XCTAssertTrue(model.canCreate)
        model.create()
        try await waitFor { !model.busy }
        XCTAssertEqual(model.draft, "")
        XCTAssertEqual(model.pending.map(\.id), ["created", "a", "b"])
        let item = try XCTUnwrap(model.pending.first)
        model.toggle(item)
        model.refresh()
        try await waitFor { !model.busy }
        XCTAssertEqual(model.finished.map(\.id), ["created", "c"])
        XCTAssertEqual(model.pending.map(\.id), ["a", "b"])
        model.toggle(try XCTUnwrap(model.finished.first))
        try await waitFor { !model.busy }
        XCTAssertEqual(model.pending.first, item)
        XCTAssertNil(model.error)
        model.reset()
        XCTAssertTrue(model.finished.isEmpty && model.pending.isEmpty)
    }

    @MainActor
    func testMostRecentThreeCompletionsAcrossUnsortedPages() async throws {
        let cli = try stub(#"""
        case "$*" in
          "auth status"*) echo '{"identity":"user","identities":{"user":{"scope":"task:task:read task:task:write","openId":"ou_me"}}}' ;;
          *--complete=false*) echo '{"ok":true,"data":{"has_more":false,"items":null}}' ;;
          *--page-token=second*)
            echo '{"ok":true,"data":{"has_more":false,"items":[{"guid":"4","summary":"最近","completed":true,"completed_at":"2026-11-04T00:00:00Z"},{"guid":"2","summary":"重复","completed":true,"completed_at":"2026-11-02T00:00:00Z"}]}}' ;;
          *--complete=true*)
            echo '{"ok":true,"data":{"has_more":true,"page_token":"second","items":[{"guid":"1","summary":"最早","completed":true,"completed_at":"2026-11-01T00:00:00Z"},{"guid":"3","summary":"第二","completed":true,"completed_at":"2026-11-03T00:00:00Z"},{"guid":"2","summary":"第三","completed":true,"completed_at":"2026-11-02T00:00:00Z"}]}}' ;;
          "task +reopen"*) echo '{"ok":true,"data":{"guid":"4","status":"todo"}}' ;;
          *) exit 1 ;;
        esac
        """#)
        let model = TaskListModel(cli: cli)
        model.refresh()
        try await waitFor { !model.busy }
        model.toggleFinished()
        XCTAssertEqual(model.finished.map(\.id), ["4", "3", "2"])
        XCTAssertTrue(model.finished.allSatisfy(\.completed))
        let first = try XCTUnwrap(model.finished.first)
        model.toggle(first)
        XCTAssertEqual(model.finished.map(\.id), ["3", "2", "1"])
        XCTAssertNotEqual(model.pending.first?.rowID, first.rowID)
        try await waitFor { !model.busy }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.pending.first?.completed, false)
    }

    @MainActor
    func testSilentReadDoesNotClearOrBlockEdits() async throws {
        let cli = try stub(#"""
        case "$1 $2" in
          "auth status") exec sleep 2 ;;
          "task +complete") echo '{"ok":true,"data":{"guid":"a","status":"done"}}' ;;
          *) exit 1 ;;
        esac
        """#)
        let model = TaskListModel(cli: cli)
        let item = FeishuTask(guid: "a", summary: "未完成", completed: false, dueAt: nil)
        model.preview([item, FeishuTask(guid: "b", summary: "已完成", completed: true, dueAt: nil)])
        model.draft = "新标题"
        model.refresh()
        XCTAssertTrue(model.busy)
        XCTAssertTrue(model.canCreate)
        XCTAssertEqual(model.finished.map(\.id), ["b"])
        model.toggleFinished()
        XCTAssertFalse(model.showsFinished)
        model.toggleFinished()
        model.toggle(item)
        XCTAssertTrue(model.pending.isEmpty)
        XCTAssertEqual(model.finished.map(\.id), ["a", "b"])
        XCTAssertNotEqual(model.finished.first?.rowID, item.rowID)
        try await waitFor { !model.busy }
        XCTAssertEqual(model.draft, "新标题")
        XCTAssertEqual(model.finished.first?.completed, true)
        XCTAssertNil(model.error)
    }

    @MainActor
    func testFailedCheckRestoresOnlyThatRow() async throws {
        let cli = try stub(#"""
        if test "$4" = "failed"; then exit 4; fi
        echo '{"ok":true,"data":{"guid":"ok","status":"done"}}'
        """#)
        let model = TaskListModel(cli: cli)
        let items = ["failed", "ok"].map { FeishuTask(guid: $0, summary: $0, completed: false, dueAt: nil) }
        model.preview(items)
        for item in items { model.toggle(item) }
        XCTAssertEqual(model.finished.count, 2)
        XCTAssertTrue(model.finished.allSatisfy(\.completed))
        XCTAssertTrue(model.pending.isEmpty)
        try await waitFor { !model.busy }
        XCTAssertEqual(model.pending, [items[0]])
        XCTAssertEqual(model.finished.map(\.id), ["ok"])
        XCTAssertNotNil(model.error)
    }

    @MainActor
    func testOldLoginRequestsTaskConsentWithoutLogout() async throws {
        let cli = try stub(#"""
        case "$1 $2" in
          "auth status") echo '{"identity":"user","identities":{"user":{"scope":"calendar:calendar.event:read","openId":"ou_me"}}}' ;;
          "auth login") exec /bin/sleep 5 ;;
          "calendar +agenda") echo '{"ok":true,"data":[]}' ;;
          *) exit 1 ;;
        esac
        """#)
        try Data().write(to: cli.directory.appendingPathComponent("config.json"))
        let model = CalendarModel(cli: cli)
        defer { model.stop() }
        model.restore()
        try await waitFor { model.state == .calendar }
        model.selectTab(.tasks)
        try await waitFor { model.tasks.needsAccess }
        model.login()
        XCTAssertEqual(model.state, .signingIn(.authorize))
        model.cancelLogin()
        model.selectTab(.calendar)
        XCTAssertEqual(model.state, .calendar)
        try await waitFor { model.updated != nil }
        XCTAssertNil(model.error)
    }

    func testEmptyListAndUnconfirmedWrite() async throws {
        let cli = try stub(#"""
        if test "$2" = "+get-my-tasks"; then
          echo '{"ok":true,"data":{"items":null,"has_more":false,"page_token":""}}'
        else
          echo '{"ok":true,"data":{"guid":"wrong","status":"todo"}}'
        fi
        """#)
        let page = try await cli.tasks(completed: false)
        XCTAssertNil(page.next)
        XCTAssertTrue((page.items ?? []).isEmpty)
        do {
            try await cli.setCompleted(true, id: "real")
            XCTFail("Receipt must match the target task")
        } catch { XCTAssertEqual(error as? LarkError, .taskChange) }
    }

    @MainActor
    func testMonthPrefetchAndImmediateNavigation() async throws {
        let cli = try stub(#"""
        cd "$LARKSUITE_CLI_CONFIG_DIR"
        if test "$1" = "auth"; then echo '{"identity":"user"}'; exit; fi
        echo "$8" >> requests
        echo '{"ok":true,"data":[{"event_id":"e","summary":"跨月","start_time":{"date":"2020-01-01"},"end_time":{"date":"2040-01-01"}}]}'
        """#)
        try Data().write(to: cli.directory.appendingPathComponent("config.json"))
        let model = CalendarModel(cli: cli)
        defer { model.stop() }
        model.restore()
        try await waitFor { model.updated != nil && model.loadedMonthCount == 3 }
        let start = model.calendar.monthStart(model.selected)
        let startKey = ISO8601DateFormatter().string(from: model.days[0])
        for direction in [1, -1, -1, 1] {
            model.moveMonth(direction)
            XCTAssertFalse(model.refreshing)
            XCTAssertEqual(model.events.first?.title, "跨月")
            XCTAssertNotNil(model.updated)
        }
        XCTAssertEqual(model.calendar.monthStart(model.selected), start)
        let lines = try String(contentsOf: cli.directory.appendingPathComponent("requests"), encoding: .utf8)
        XCTAssertEqual(lines.split(separator: "\n").filter { $0 == startKey }.count, 1)
        model.refresh()
        XCTAssertTrue(model.refreshing)
        XCTAssertEqual(model.events.first?.title, "跨月")
        try await waitFor { !model.refreshing }
        model.stop()
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(model.loadedMonthCount, 0)
    }

    @MainActor
    func testHoverSwitchesBothWaysAndKeepsDraft() async throws {
        let model = CalendarModel()
        model.preview([], date: .now)
        model.tasks.preview([])
        model.hoverTab(.tasks)
        try await waitFor { model.tab == .tasks }
        model.tasks.draft = "未提交的任务"
        model.hoverTab(.calendar)
        try await waitFor { model.tab == .calendar }
        model.hoverTab(.tasks)
        try await waitFor { model.tab == .tasks }
        model.hoverTab(nil)
        XCTAssertEqual(model.tab, .tasks)
        XCTAssertEqual(model.tasks.draft, "未提交的任务")
        XCTAssertTrue(model.tasks.pending.isEmpty)
    }

    @MainActor
    func testHoverCancelsWhenPointerLeavesOrReturnsToSelectedTab() async throws {
        let model = CalendarModel()
        model.preview([], date: .now)
        model.tasks.preview([])
        for destination: CalendarModel.Tab? in [nil, .calendar] {
            model.hoverTab(.tasks)
            try await Task.sleep(for: .milliseconds(25))
            model.hoverTab(destination)
            try await Task.sleep(for: .milliseconds(160))
            XCTAssertEqual(model.tab, .calendar)
        }
    }

    @MainActor
    func testPopupClickRouting() {
        _ = NSApplication.shared
        let panel = NSWindow()
        let anchor = NSWindow()
        let child = NSWindow()
        panel.addChildWindow(child, ordered: .above)
        defer { panel.removeChildWindow(child) }
        XCTAssertFalse(PopoverDismissal.isOutside(panel, panel: panel, anchor: anchor))
        XCTAssertFalse(PopoverDismissal.isOutside(child, panel: panel, anchor: anchor))
        XCTAssertFalse(PopoverDismissal.isOutside(anchor, panel: panel, anchor: anchor))
        XCTAssertTrue(PopoverDismissal.isOutside(NSWindow(), panel: panel, anchor: anchor))
        XCTAssertTrue(PopoverDismissal.isOutside(nil, panel: panel, anchor: anchor))
    }
}
