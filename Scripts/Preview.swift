import AppKit
import SwiftUI

// Compile with the debug model only. No CLI commands or user data are involved.
@main
@MainActor
enum Preview {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let model = CalendarModel()
        let cal = model.calendar
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        var items = [
            Event(id: "1", title: "版本发布日", location: nil, start: date(16), end: date(17), allDay: true),
            Event(id: "2", title: "产品设计周会", location: "青山会议室 · 3F", start: date(16,10), end: date(16,11), allDay: false),
            Event(id: "3", title: "项目进度同步", location: "飞书视频会议", start: date(16,14,30), end: date(16,15), allDay: false),
        ]
        for day in [1, 3, 3, 4, 7, 9, 9, 11, 14, 15, 17, 17, 21, 23, 25, 25, 29, 30] {
            items.append(Event(id: UUID().uuidString, title: "例会", location: nil, start: date(day,9),
                               end: date(day,10), allDay: false))
        }
        try render(model, name: "login", appearance: .aqua)
        model.preview(items, date: date(16,10,27))
        try render(model, name: "calendar", appearance: .aqua)
        try render(model, name: "calendar-dark", appearance: .darkAqua)
        model.tasks.preview([
            FeishuTask(guid: "1", summary: "整理本周产品反馈", completed: false, dueAt: date(16)),
            FeishuTask(guid: "2", summary: "确认新版设计稿", completed: false, dueAt: nil),
            FeishuTask(guid: "4", summary: "更新项目排期", completed: true, dueAt: nil),
            FeishuTask(guid: "5", summary: "同步会议纪要", completed: true, dueAt: nil),
            FeishuTask(guid: "6", summary: "整理设计资料", completed: true, dueAt: nil),
            FeishuTask(guid: "7", summary: "检查交付清单", completed: true, dueAt: nil),
        ])
        model.selectTab(.tasks)
        try render(model, name: "tasks", appearance: .aqua)
        try render(model, name: "tasks-dark", appearance: .darkAqua)
    }

    private static func render(_ model: CalendarModel, name: String, appearance: NSAppearance.Name) throws {
        let panel = NSHostingView(rootView: Panel(model: model).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 334, height: 520),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = panel
        window.setContentSize(panel.fittingSize)
        panel.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let bitmap = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
        panel.cacheDisplay(in: panel.bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!
        try data.write(to: URL(fileURLWithPath: "docs/\(name).png"))
        print(name, panel.bounds.size)
    }
}
