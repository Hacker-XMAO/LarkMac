import AppKit
import Observation

@MainActor @Observable
final class CalendarModel {
    enum State: Equatable {
        case signedOut, signingIn(LoginStage), calendar, signingOut
    }

    private(set) var state: State = .signedOut
    private(set) var calendar = Calendar.local
    private(set) var selected = Calendar.local.startOfDay(for: .now)
    private(set) var entries: [Date: [Event]] = [:]
    private(set) var error: String?
    private(set) var verification: URL?
    private(set) var refreshing = false
    private(set) var updated: Date?
    private(set) var now = Date()

    @ObservationIgnored private let cli: LarkCLI
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var loginID: UUID?

    init(cli: LarkCLI = LarkCLI()) { self.cli = cli }

    var days: [Date] { calendar.grid(for: selected) }
    var events: [Event] { entries[selected, default: []] }

    func restore() {
        guard cli.configured else { return }
        operation = Task {
            do {
                guard try await cli.signedIn(), !Task.isCancelled else { return }
                state = .calendar
                refresh()
            } catch { showError(error) }
        }
    }

    func login() {
        guard state == .signedOut else { return }
        operation?.cancel()
        error = nil
        state = .signingIn(cli.configured ? .authorize : .configure)
        let id = UUID()
        loginID = id
        operation = Task {
            do {
                try await cli.login { [self] stage, link in
                    Task { @MainActor in
                        guard self.loginID == id else { return }
                        self.state = .signingIn(stage)
                        self.verification = link
                        self.openVerification()
                    }
                }
                guard !Task.isCancelled else { return }
                loginID = nil
                verification = nil
                state = .calendar
                selected = calendar.startOfDay(for: .now)
                refresh()
            } catch {
                guard !Task.isCancelled else { return }
                state = .signedOut
                loginID = nil
                verification = nil
                showError(error)
            }
        }
    }

    func openVerification() {
        if let verification, !NSWorkspace.shared.open(verification) {
            error = "无法打开浏览器，请检查默认浏览器设置。"
        }
    }

    func cancelLogin() {
        loginID = nil
        operation?.cancel()
        verification = nil
        state = .signedOut
        error = nil
    }

    func logout() {
        guard state == .calendar else { return }
        operation?.cancel()
        state = .signingOut
        entries = [:]
        updated = nil
        refreshing = false
        error = nil
        operation = Task {
            do {
                try await cli.logout()
                state = .signedOut
            } catch {
                state = .calendar
                showError(error)
            }
        }
    }

    func select(_ date: Date) {
        let switching = !calendar.isDate(selected, equalTo: date, toGranularity: .month)
        selected = calendar.startOfDay(for: date)
        if switching {
            entries = [:]
            updated = nil
            refresh()
        }
    }

    func moveMonth(_ direction: Int) {
        guard let next = calendar.date(byAdding: .month, value: direction, to: selected) else { return }
        select(next)
    }

    func tick() {
        let previous = now
        now = Date()
        guard state == .calendar else { return }
        if calendar.timeZone != TimeZone.current {
            calendar = .local
            selected = calendar.startOfDay(for: now)
            entries = [:]
            updated = nil
            refresh()
        } else if calendar.isDate(selected, inSameDayAs: previous),
                  !calendar.isDate(previous, inSameDayAs: now) {
            select(now)
            if !refreshing { refresh() }
        } else if !refreshing, let updated, now.timeIntervalSince(updated) > 300, error == nil {
            refresh()
        }
    }

    func refresh() {
        guard state == .calendar else { return }
        operation?.cancel()
        refreshing = true
        error = nil
        let range = days
        operation = Task {
            do {
                let items = try await cli.agenda(days: range, calendar: calendar)
                guard !Task.isCancelled else { return }
                populate(items, for: range)
            } catch {
                guard !Task.isCancelled else { return }
                refreshing = false
                if error as? LarkError == .authorization {
                    entries = [:]
                    updated = nil
                    state = .signedOut
                }
                showError(error)
            }
        }
    }

    private func populate(_ items: [Event], for range: [Date]) {
        entries = Dictionary(uniqueKeysWithValues: range.map { day in
            let interval = calendar.dateInterval(of: .day, for: day)!
            return (day, items.filter { $0.overlaps(interval) })
        })
        refreshing = false
        updated = .now
    }

    private func showError(_ issue: Error) {
        guard !Task.isCancelled else { return }
        error = (issue as? LarkError)?.errorDescription ?? "无法连接飞书组件，请重试。"
    }

    func stop() { operation?.cancel() }

    #if DEBUG
    func preview(_ items: [Event], date: Date) {
        now = date
        selected = calendar.startOfDay(for: date)
        state = .calendar
        populate(items, for: days)
        updated = date
    }
    #endif
}
