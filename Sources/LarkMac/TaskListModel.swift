import Foundation
import Observation

@MainActor @Observable
final class TaskListModel {
    private(set) var pending: [FeishuTask] = []
    private var history: [FeishuTask] = []
    var finished: [FeishuTask] { Array(history.prefix(3)) }
    private(set) var morePending: String?
    private(set) var showsFinished = false
    private(set) var needsAccess = false
    private(set) var error: String?
    private(set) var updated: Date?
    var draft = "" {
        didSet { if oldValue != draft { creationKey = UUID() } }
    }

    private enum Mutation: Hashable { case create, toggle(String) }
    private var writes: [Mutation: Task<Void, Never>] = [:]
    private var owner: String?
    @ObservationIgnored private var creationKey = UUID()
    @ObservationIgnored private var read: Task<Void, Never>?
    @ObservationIgnored private let cli: LarkCLI

    init(cli: LarkCLI) { self.cli = cli }

    var busy: Bool { read != nil || writing }
    var writing: Bool { !writes.isEmpty }
    var creating: Bool { writes[.create] != nil }
    var canCreate: Bool {
        owner != nil && !creating && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func refreshIfNeeded(after seconds: TimeInterval) {
        guard !needsAccess, Date().timeIntervalSince(updated ?? .distantPast) > seconds else { return }
        refresh()
    }

    func refresh() {
        load {
            let id = try await self.cli.taskOwner()
            try Task.checkCancellation()
            self.owner = id
            async let open = self.cli.tasks(completed: false)
            async let done = self.cli.completedTasks()
            let (page, history) = try await (open, done)
            try Task.checkCancellation()

            // Publish both sections together. Leave the current rows on screen while reading.
            self.history = history
            self.replacePending(page, append: false)
            self.updated = .now
            self.error = nil
        }
    }

    func toggleFinished() { showsFinished.toggle() }

    func loadMore() {
        guard let token = morePending else { return }
        load {
            let page = try await self.cli.tasks(completed: false, token: token)
            try Task.checkCancellation()
            self.replacePending(page, append: true)
            self.error = nil
        }
    }

    private func replacePending(_ page: TaskPage, append: Bool) {
        var list = append ? pending : []
        var seen = Set(history.map(\.id))
        seen.formUnion(list.map(\.id))
        list.append(contentsOf: (page.items ?? []).filter { seen.insert($0.id).inserted })
        pending = list
        morePending = page.next
    }

    private func load(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        read = Task {
            defer { if !Task.isCancelled { read = nil } }
            do { try await action() }
            catch {
                guard !Task.isCancelled else { return }
                if error as? LarkError == .taskAccess { needsAccess = true }
                else if updated == nil { self.error = LarkError.taskLoad.errorDescription }
            }
        }
    }

    func create() {
        guard canCreate, let owner else { return }
        let title = draft
        let key = creationKey
        write(.create) {
            let item = try await self.cli.createTask(title: title, owner: owner, key: key)
            try Task.checkCancellation()
            self.pending.removeAll { $0.id == item.id }
            self.pending.insert(item, at: 0)
            if self.draft == title { self.draft = "" }
        }
    }

    func toggle(_ item: FeishuTask) {
        let key = Mutation.toggle(item.id)
        guard writes[key] == nil,
              let index = (item.completed ? history : pending).firstIndex(of: item) else { return }

        var changed = item
        changed.completed.toggle()
        changed.completedAt = changed.completed ? .now : nil
        move(changed, to: 0)
        write(key, rollback: { self.move(item, to: index) }) {
            try await self.cli.setCompleted(!item.completed, id: item.id)
        }
    }

    private func move(_ item: FeishuTask, to index: Int) {
        pending.removeAll { $0.id == item.id }
        history.removeAll { $0.id == item.id }
        if item.completed { history.insert(item, at: min(index, history.count)) }
        else { pending.insert(item, at: min(index, pending.count)) }
    }

    // A read started before a tap must never overwrite the edit, even if its result arrives late.
    private func write(_ key: Mutation, rollback: @escaping () -> Void = {},
                       action: @escaping @MainActor () async throws -> Void) {
        read?.cancel()
        read = nil
        error = nil
        writes[key] = Task {
            defer { if !Task.isCancelled { writes[key] = nil } }
            do { try await action() }
            catch {
                guard !Task.isCancelled else { return }
                rollback()
                if error as? LarkError == .taskAccess { needsAccess = true }
                else { self.error = (error as? LarkError)?.errorDescription ?? "无法连接飞书，请重试。" }
            }
        }
    }

    func reset() {
        read?.cancel()
        read = nil
        for work in writes.values { work.cancel() }
        writes.removeAll()
        owner = nil
        draft = ""
        needsAccess = false
        error = nil
        updated = nil
        showsFinished = false
        pending = []
        history = []
        morePending = nil
    }

    #if DEBUG
    func preview(_ items: [FeishuTask]) {
        owner = "preview"
        pending = items.filter { !$0.completed }
        history = items.filter(\.completed)
        showsFinished = true
        updated = .now
    }
    #endif
}
