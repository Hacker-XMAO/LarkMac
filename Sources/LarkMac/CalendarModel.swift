import AppKit
import Observation

@MainActor @Observable
final class CalendarModel {
    enum Tab { case calendar, tasks }
    enum State: Equatable {
        case signedOut, signingIn(LoginStage), calendar, signingOut
    }

    private(set) var state: State = .signedOut
    private(set) var tab: Tab = .calendar
    let tasks: TaskListModel
    private(set) var calendar = Calendar.local
    private(set) var selected = Calendar.local.startOfDay(for: .now)
    private(set) var entries: [Date: [Event]] = [:]
    private(set) var error: String?
    private(set) var verification: URL?
    private(set) var refreshing = false
    private(set) var updated: Date?
    private(set) var now = Date()

    private struct Month {
        let dates: [Date: [Event]]
        let updated: Date
    }

    @ObservationIgnored private var cache: [Date: Month] = [:]
    @ObservationIgnored private var requests: [Date: Task<Void, Never>] = [:]
    @ObservationIgnored private let cli: LarkCLI
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var loginID: UUID?
    @ObservationIgnored private var hoverTarget: Tab?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    init(cli: LarkCLI = LarkCLI()) {
        self.cli = cli
        self.tasks = TaskListModel(cli: cli)
    }

    func hoverTab(_ target: Tab?) {
        guard target != hoverTarget else { return }
        hoverTask?.cancel()
        hoverTask = nil
        hoverTarget = target
        guard let target, state == .calendar, target != tab else { return }
        // Passing over a tab on the way to the calendar should not change the panel.
        hoverTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(120)) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.hoverTask = nil
            self?.selectTab(target)
        }
    }

    func selectTab(_ newTab: Tab) {
        hoverTab(nil)
        guard state == .calendar, newTab != tab else { return }
        tab = newTab
        tick(opening: true)
    }

    private func startSync() {
        refresh()
        tasks.refresh()
    }

    var days: [Date] { calendar.grid(for: selected) }
    var events: [Event] { entries[selected, default: []] }

    func restore() {
        guard cli.configured else { return }
        operation = Task {
            do {
                guard try await cli.signedIn(), !Task.isCancelled else { return }
                state = .calendar
                startSync()
            } catch { showError(error) }
        }
    }

    func login() {
        guard state == .signedOut || (state == .calendar && tab == .tasks && tasks.needsAccess) else { return }
        operation?.cancel()
        clearMonths()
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
                tasks.reset()
                state = .calendar
                selected = calendar.startOfDay(for: .now)
                startSync()
            } catch {
                guard !Task.isCancelled else { return }
                state = tab == .tasks ? .calendar : .signedOut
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
        state = tab == .tasks ? .calendar : .signedOut
        error = nil
    }

    func logout() {
        guard state == .calendar, !tasks.writing else { return }
        operation?.cancel()
        tasks.reset()
        tab = .calendar
        state = .signingOut
        clearMonths()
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
        if switching { showMonth() }
    }

    func moveMonth(_ direction: Int) {
        guard let next = calendar.date(byAdding: .month, value: direction, to: selected) else { return }
        select(next)
    }

    func tick(opening: Bool = false) {
        let previous = now
        now = Date()
        guard state == .calendar else { return }
        tasks.refreshIfNeeded(after: opening && tab == .tasks ? 60 : 300)
        if calendar.timeZone != TimeZone.current {
            calendar = .local
            selected = calendar.startOfDay(for: now)
            clearMonths()
            refresh()
        } else if calendar.isDate(selected, inSameDayAs: previous),
                  !calendar.isDate(previous, inSameDayAs: now) {
            selected = calendar.startOfDay(for: now)
            showMonth()
            if !refreshing { refresh() }
        } else if !refreshing, !opening || tab == .calendar,
                  error != nil || now.timeIntervalSince(updated ?? .distantPast) > (opening ? 60 : 300) {
            refresh()
        }
    }

    private var currentMonth: Date { calendar.monthStart(selected) }

    private func showMonth() {
        let month = currentMonth
        let snapshot = cache[month]
        // Even a cache miss can share a week with the last visible grid.
        let visible = Set(days)
        entries = snapshot?.dates ?? entries.filter { visible.contains($0.key) }
        updated = snapshot?.updated
        error = nil
        refreshing = false
        if Date().timeIntervalSince(updated ?? .distantPast) >= 300 { refresh() }
        else { prefetch() }
    }

    func refresh() {
        guard state == .calendar else { return }
        error = nil
        refreshing = true
        request(currentMonth)
    }

    private func prefetch() {
        let month = currentMonth
        for direction in [-1, 1] {
            guard let next = calendar.date(byAdding: .month, value: direction, to: month) else { continue }
            if Date().timeIntervalSince(cache[next]?.updated ?? .distantPast) >= 300 {
                request(next)
            }
        }
    }

    private func request(_ month: Date) {
        guard requests[month] == nil else { return }
        let range = calendar.grid(for: month)
        // Limit work during rapid navigation. An in-flight neighbour can become the visible month.
        for (key, work) in requests where distance(to: key) > 1 {
            work.cancel()
            requests[key] = nil
        }
        requests[month] = Task {
            defer { if !Task.isCancelled { requests[month] = nil } }
            do {
                try Task.checkCancellation()
                let items = try await cli.agenda(days: range, calendar: calendar)
                try Task.checkCancellation()
                let snapshot = Month(dates: group(items, for: range), updated: .now)
                cache[month] = snapshot
                if cache.count > 7, let farthest = cache.keys.max(by: { distance(to: $0) < distance(to: $1) }) {
                    cache[farthest] = nil
                }
                guard month == currentMonth else { return }
                entries = snapshot.dates
                updated = snapshot.updated
                refreshing = false
                error = nil
                prefetch()
            } catch {
                guard !Task.isCancelled, month == currentMonth else { return }
                refreshing = false
                if error as? LarkError == .authorization, tab == .calendar, !tasks.writing {
                    clearMonths()
                    tasks.reset()
                    state = .signedOut
                    self.error = LarkError.authorization.errorDescription
                } else if updated == nil {
                    showError(error)
                }
            }
        }
    }

    private func distance(to month: Date) -> Int {
        abs(calendar.dateComponents([.month], from: currentMonth, to: month).month ?? 0)
    }

    private func group(_ items: [Event], for range: [Date]) -> [Date: [Event]] {
        Dictionary(uniqueKeysWithValues: range.map { day in
            let interval = calendar.dateInterval(of: .day, for: day)!
            return (day, items.filter { $0.overlaps(interval) })
        })
    }

    private func clearMonths() {
        for request in requests.values { request.cancel() }
        requests.removeAll()
        cache.removeAll()
        entries = [:]
        refreshing = false
        updated = nil
    }

    private func showError(_ issue: Error) {
        guard !Task.isCancelled else { return }
        error = (issue as? LarkError)?.errorDescription ?? "无法连接飞书组件，请重试。"
    }

    func stop() { hoverTab(nil); operation?.cancel(); clearMonths(); tasks.reset() }

    #if DEBUG
    var loadedMonthCount: Int { cache.count }
    func preview(_ items: [Event], date: Date) {
        now = date
        selected = calendar.startOfDay(for: date)
        state = .calendar
        entries = group(items, for: days)
        updated = date
    }
    #endif
}
