import Foundation
import Observation

@MainActor @Observable
final class TaskListModel {
    private(set) var pending: [FeishuTask] = []
    private(set) var finished: [FeishuTask] = []
    private(set) var morePending: String?
    private(set) var moreFinished: String?
    private(set) var showsFinished = false
    private(set) var needsAccess = false
    private(set) var error: String?
    private(set) var busy = false
    private(set) var writing = false
    private(set) var updated: Date?
    var draft = "" {
        didSet { if oldValue != draft { creationKey = UUID() } }
    }

    @ObservationIgnored private var creationKey = UUID()
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var loadedFinished = false
    @ObservationIgnored private let cli: LarkCLI

    init(cli: LarkCLI) { self.cli = cli }

    var canCreate: Bool {
        owner != nil && !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func refreshIfNeeded(after seconds: TimeInterval) {
        guard !busy, !needsAccess, Date().timeIntervalSince(updated ?? .distantPast) > seconds else { return }
        refresh()
    }

    func refresh() {
        perform {
            let id = try await self.cli.taskOwner()
            try Task.checkCancellation()
            self.owner = id
            let page = try await self.cli.tasks(completed: false)
            try Task.checkCancellation()
            self.replace(page, completed: false)
            self.updated = .now
            self.loadedFinished = false
            self.finished = []
            self.moreFinished = nil
            if self.showsFinished { try await self.fetchFinished() }
        }
    }

    func toggleFinished() {
        guard !busy else { return }
        showsFinished.toggle()
        if showsFinished && !loadedFinished {
            perform { try await self.fetchFinished() }
        }
    }

    private func fetchFinished() async throws {
        let page = try await cli.tasks(completed: true)
        try Task.checkCancellation()
        replace(page, completed: true)
        loadedFinished = true
    }

    func more(completed: Bool) {
        guard let token = completed ? moreFinished : morePending else { return }
        perform {
            let page = try await self.cli.tasks(completed: completed, token: token)
            try Task.checkCancellation()
            self.replace(page, completed: completed, append: true)
        }
    }

    private func replace(_ page: TaskPage, completed: Bool, append: Bool = false) {
        var list = append ? (completed ? finished : pending) : []
        var seen = Set(list.map(\.id))
        list.append(contentsOf: (page.items ?? []).filter { seen.insert($0.id).inserted })
        if completed {
            finished = list
            moreFinished = page.next
        } else {
            pending = list
            morePending = page.next
        }
    }

    func create() {
        guard canCreate, let owner else { return }
        let title = draft
        let key = creationKey
        perform(write: true) {
            let item = try await self.cli.createTask(title: title, owner: owner, key: key)
            try Task.checkCancellation()
            self.pending.removeAll { $0.id == item.id }
            self.pending.insert(item, at: 0)
            if self.draft == title { self.draft = "" }
        }
    }

    func toggle(_ item: FeishuTask) {
        guard (item.completed ? finished : pending).contains(item) else { return }
        perform(write: true) {
            try await self.cli.setCompleted(!item.completed, id: item.id)
            try Task.checkCancellation()
            var changed = item
            changed.completed.toggle()
            self.pending.removeAll { $0.id == item.id }
            self.finished.removeAll { $0.id == item.id }
            if changed.completed {
                self.finished.insert(changed, at: 0)
            } else {
                self.pending.insert(changed, at: 0)
            }
        }
    }

    // One request at a time. Changing tabs and refreshing must never cancel a write.
    private func perform(write: Bool = false, _ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        writing = write
        error = nil
        operation = Task {
            defer {
                if !Task.isCancelled {
                    busy = false
                    writing = false
                    operation = nil
                }
            }
            do { try await action() }
            catch {
                guard !Task.isCancelled else { return }
                if error as? LarkError == .taskAccess { needsAccess = true }
                else { self.error = (error as? LarkError)?.errorDescription ?? "无法连接飞书，请重试。" }
            }
        }
    }

    func reset() {
        operation?.cancel()
        operation = nil
        owner = nil
        draft = ""
        needsAccess = false
        error = nil
        updated = nil
        busy = false
        writing = false
        loadedFinished = false
        showsFinished = false
        pending = []
        finished = []
        morePending = nil
        moreFinished = nil
    }

    #if DEBUG
    func preview(_ items: [FeishuTask]) {
        owner = "preview"
        pending = items.filter { !$0.completed }
        finished = items.filter(\.completed)
        showsFinished = true
        loadedFinished = true
        updated = .now
    }
    #endif
}
