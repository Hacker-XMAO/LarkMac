import Foundation

struct FeishuTask: Decodable, Identifiable, Equatable {
    let guid: String
    let summary: String
    var completed: Bool
    let dueAt: Date?
    var completedAt: Date? = nil
    var id: String { guid }
    // A row moving between ForEach sections must not reuse its old checkbox and action.
    var rowID: String { (completed ? "done:" : "todo:") + guid }
}

struct TaskPage: Decodable {
    let items: [FeishuTask]?
    let hasMore: Bool
    let pageToken: String?

    var next: String? { hasMore ? pageToken : nil }
}

extension LarkCLI {
    struct Status: Decodable {
        struct Identities: Decodable {
            struct User: Decodable {
                let openId: String?
                let scope: String?
            }
            let user: User?
        }
        let identity: String
        let identities: Identities?
    }

    func status() async throws -> Status {
        let result = try await run(["auth", "status", "--json"], failure: .configuration)
        return try JSONDecoder().decode(Status.self, from: result)
    }

    func taskOwner() async throws -> String {
        let current = try await status()
        guard current.identity == "user", let user = current.identities?.user,
              let id = user.openId, !id.isEmpty else { throw LarkError.taskAccess }
        let scopes = Set((user.scope ?? "").split { $0 == " " || $0 == "," })
        guard scopes.contains("task:task:read"), scopes.contains("task:task:write") else {
            throw LarkError.taskAccess
        }
        return id
    }

    private struct ResultBody<T: Decodable>: Decodable {
        let ok: Bool
        let data: T
    }

    private struct Receipt: Decodable {
        let guid: String
        let status: String?
    }

    private func taskRequest<T: Decodable>(_ args: [String], failure: LarkError) async throws -> T {
        let data = try await run(["task"] + args + ["--as", "user", "--format", "json"], failure: failure)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        guard let result = try? decoder.decode(ResultBody<T>.self, from: data), result.ok else {
            throw failure
        }
        return result.data
    }

    func tasks(completed: Bool, token: String? = nil) async throws -> TaskPage {
        var args = ["+get-my-tasks", "--complete=\(completed)", "--page-limit", "1"]
        if let token { args.append("--page-token=" + token) }
        let page: TaskPage = try await taskRequest(args, failure: .taskLoad)
        guard !page.hasMore || (!(page.next ?? "").isEmpty && page.next != token),
              (page.items ?? []).allSatisfy({ !$0.guid.isEmpty && $0.completed == completed }) else {
            throw LarkError.taskLoad
        }
        return page
    }

    func completedTasks() async throws -> [FeishuTask] {
        // Feishu's list order is not completion order, even within a single page.
        var items = [FeishuTask]()
        var token: String?
        var visited = Set<String>()
        repeat {
            let page = try await tasks(completed: true, token: token)
            items.append(contentsOf: page.items ?? [])
            token = page.next
            if let token, !visited.insert(token).inserted { throw LarkError.taskLoad }
        } while token != nil
        var seen = Set<String>()
        return items.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .filter { seen.insert($0.id).inserted }
    }

    func createTask(title: String, owner: String, key: UUID) async throws -> FeishuTask {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !owner.isEmpty else { throw LarkError.taskCreate }
        let receipt: Receipt = try await taskRequest(
            ["+create", "--summary=" + name, "--assignee", owner, "--idempotency-key", key.uuidString],
            failure: .taskCreate)
        guard !receipt.guid.isEmpty else { throw LarkError.taskCreate }
        return FeishuTask(guid: receipt.guid, summary: name, completed: false, dueAt: nil)
    }

    func setCompleted(_ completed: Bool, id: String) async throws {
        let receipt: Receipt = try await taskRequest(
            [completed ? "+complete" : "+reopen", "--task-id", id], failure: .taskChange)
        guard receipt.guid == id, completed ? receipt.status == "done" : receipt.status != "done" else {
            throw LarkError.taskChange
        }
    }
}
