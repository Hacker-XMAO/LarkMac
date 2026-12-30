import SwiftUI

struct Panel: View {
    let model: CalendarModel

    var body: some View {
        Group {
            if model.state == .calendar {
                VStack(spacing: 0) {
                    ZStack(alignment: .trailing) {
                        Picker("内容", selection: Binding(get: { model.tab }, set: model.selectTab)) {
                            Text("日历").tag(CalendarModel.Tab.calendar)
                            Text("任务").tag(CalendarModel.Tab.tasks)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                        .background { TabHoverArea(model: model) }
                        .frame(maxWidth: .infinity)
                        Menu { actions } label: {
                            Image(systemName: "ellipsis.circle").frame(width: 20, height: 21)
                        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多")
                    }.padding(.horizontal, 17).padding(.top, 14)
                    if model.tab == .calendar {
                        monthHeader
                        monthGrid
                        Divider().padding(.horizontal, 16)
                        agenda
                    } else {
                        TaskPanel(tasks: model.tasks, authorizationError: model.error, authorize: model.login)
                    }
                }
                .frame(width: 334)
            } else {
                account
            }
        }
        .fixedSize()
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        if model.state == .calendar {
            Button("退出登录", action: model.logout)
                .disabled(model.tasks.writing)
            Divider()
        }
        Button("退出 LarkMac") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var account: some View {
        VStack(spacing: 12) {
            if let error = model.error {
                Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(width: 220).fixedSize(horizontal: false, vertical: true)
            }
            switch model.state {
            case .signedOut:
                Button("登录飞书", action: model.login)
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            case .signingIn(let stage):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(stage == .configure ? "请在浏览器中确认创建应用" : "请在浏览器中授权日历和任务")
                }
                HStack {
                    Button("取消", action: model.cancelLogin).keyboardShortcut(.cancelAction)
                    if model.verification != nil {
                        Button("重新打开", action: model.openVerification)
                    }
                }
            case .signingOut:
                ProgressView("正在退出登录…").controlSize(.small)
            case .calendar: EmptyView()
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .frame(minWidth: 206)
    }

    private var monthHeader: some View {
        let cal = model.calendar
        let selected = model.selected
        return HStack(spacing: 7) {
            Text("\(cal.component(.year, from: selected).formatted(.number.grouping(.never)))年\(cal.component(.month, from: selected))月")
                .font(.system(size: 17, weight: .semibold))
            Spacer()
            Button { model.moveMonth(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 20, height: 22)
            }.help("上个月").keyboardShortcut(.leftArrow, modifiers: [])
            Button("今天") { model.select(model.now) }
                .buttonStyle(.bordered).controlSize(.small)
                .keyboardShortcut("t")
            Button { model.moveMonth(1) } label: {
                Image(systemName: "chevron.right").frame(width: 20, height: 22)
            }.help("下个月").keyboardShortcut(.rightArrow, modifiers: [])
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .padding(.horizontal, 19).padding(.top, 16).padding(.bottom, 12)
    }

    private var monthGrid: some View {
        let days = model.days
        return Grid(horizontalSpacing: 0, verticalSpacing: 1) {
            GridRow {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { title in
                    Text(title).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary).frame(width: 43, height: 20)
                }
            }
            ForEach(0..<(days.count / 7), id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let date = days[7 * row + column]
                        DayCell(date: date, calendar: model.calendar,
                                selected: date == model.selected,
                                today: model.calendar.isDate(date, inSameDayAs: model.now),
                                thisMonth: model.calendar.isDate(date, equalTo: model.selected, toGranularity: .month),
                                count: model.entries[date]?.count ?? 0) { model.select(date) }
                    }
                }
            }
        }.padding(.bottom, 11)
    }

    private var agenda: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Text(model.calendar.dayLabel(model.selected)).fontWeight(.semibold)
                if !model.events.isEmpty {
                    Text("\(model.events.count) 项").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 19).padding(.vertical, 10)

            if model.events.isEmpty {
                Group {
                    if let error = model.error {
                        Text(error).font(.callout).multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                    } else if model.entries[model.selected] != nil {
                        Label("当天没有日程", systemImage: "calendar.badge.checkmark")
                    } else {
                        Color.clear
                    }
                }
                .foregroundStyle(.secondary).frame(height: 63).padding(.bottom, 12)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(model.events) { item in
                            EventRow(event: item, day: model.selected, calendar: model.calendar, now: model.now)
                        }
                    }.padding(.horizontal, 11)
                }
                .id(model.selected)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(model.events.count, 4)) * 49)
                .padding(.bottom, 12)
            }
        }
    }
}

// Measure the native segmented picker itself, excluding the header margins and menu.
private struct TabHoverArea: NSViewRepresentable {
    let model: CalendarModel

    func makeNSView(context: Context) -> Tracker { Tracker() }
    func updateNSView(_ view: Tracker, context: Context) { view.model = model }
    static func dismantleNSView(_ view: Tracker, coordinator: ()) { view.stop() }

    final class Tracker: NSView {
        weak var model: CalendarModel?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            window.acceptsMouseMovedEvents = true
            let events: NSEvent.EventTypeMask = [.mouseMoved, .mouseExited, .leftMouseDragged]
            monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                self?.track(event)
                return event
            }
        }

        private func track(_ event: NSEvent) {
            guard let window, window.isVisible, event.window === window, event.type != .leftMouseDragged else {
                model?.hoverTab(nil)
                return
            }
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point) else {
                model?.hoverTab(nil)
                return
            }
            guard event.type == .mouseMoved else { return }
            let left = point.x < bounds.midX
            model?.hoverTab(left == (userInterfaceLayoutDirection == .leftToRight) ? .calendar : .tasks)
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            model?.hoverTab(nil)
        }
    }
}

private struct DayCell: View {
    let date: Date
    let calendar: Calendar
    let selected: Bool
    let today: Bool
    let thisMonth: Bool
    let count: Int
    let select: () -> Void
    @State private var hover = false

    private var color: Color {
        if selected { return .white }
        if today { return .red }
        if !thisMonth { return .secondary.opacity(0.54) }
        return calendar.isDateInWeekend(date) ? .secondary : .primary
    }

    var body: some View {
        Button(action: select) {
            VStack(spacing: 1) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 13, weight: selected || today ? .semibold : .regular))
                    .foregroundStyle(color)
                    .frame(width: 26, height: 26)
                    .background {
                        if selected { Circle().fill(today ? Color.red : Color.accentColor) }
                        else if hover { Circle().fill(.primary.opacity(0.09)) }
                    }
                HStack(spacing: 2) {
                    ForEach(0..<min(count, 3), id: \.self) { _ in
                        Circle().fill(Color.accentColor).frame(width: 3.5, height: 3.5)
                    }
                }.frame(height: 4).opacity(thisMonth ? 1 : 0.4)
            }.frame(width: 43, height: 33).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hover = $0 }
        .accessibilityLabel("\(calendar.dayLabel(date))，\(count) 项日程")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct EventRow: View {
    let event: Event
    let day: Date
    let calendar: Calendar
    let now: Date
    @State private var hover = false

    var body: some View {
        let (start, end) = event.timeRange(on: day, calendar: calendar)
        let live = !event.allDay && event.start <= now && event.end > now
        let tint: Color = live ? .green : event.allDay ? .orange : .accentColor
        HStack(spacing: 11) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(start).fontWeight(.medium)
                if let end { Text(end).foregroundStyle(.secondary) }
            }.font(.system(size: 11.5)).monospacedDigit().frame(width: 40, alignment: .trailing)
            Capsule().fill(tint).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).fontWeight(.medium)
                if let location = event.location {
                    Text(location).font(.caption).foregroundStyle(.secondary)
                }
            }.lineLimit(1)
            Spacer(minLength: 0)
            if live { Text("进行中").font(.caption).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.horizontal, 8).frame(height: 47)
        .background(.primary.opacity(hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 7))
        .onHover { hover = $0 }
        .help([event.title, event.location].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .combine)
    }
}
