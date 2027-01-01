import Foundation

enum LarkError: LocalizedError, Equatable {
    case missingCLI, configuration, sessionUnavailable, authorization, network, badResponse, fetch, logout
    case taskAccess, taskLoad, taskCreate, taskChange

    var errorDescription: String? {
        switch self {
        case .missingCLI: "找不到随附的飞书组件，请重新安装 LarkMac。"
        case .configuration: "飞书应用配置未完成。请重试，或向管理员确认应用创建权限。"
        case .sessionUnavailable: "暂时无法读取飞书登录状态，请稍后重试。"
        case .authorization: "请登录飞书，并允许读取日程及管理任务。"
        case .taskAccess: "需要授权读取和更新飞书任务。"
        case .taskLoad: "暂时无法读取飞书任务。"
        case .taskCreate: "未能确认创建结果，请稍后重试。"
        case .taskChange: "未能更新任务状态，已恢复原状态。"
        case .network: "连接飞书超时或网络不可用，请稍后重试。"
        case .badResponse: "无法识别飞书返回的日程。"
        case .fetch: "读取日程失败，请检查日历权限或稍后重试。"
        case .logout: "退出登录失败，请重试。"
        }
    }
}

enum LoginStage: Equatable { case configure, authorize }

struct LarkCLI: Sendable {
    let executable: URL
    let directory: URL

    init(executable: URL? = nil, directory: URL? = nil) {
        self.executable = executable ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lark-cli")
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "LarkMac/CLI")
    }

    var configured: Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent("config.json").path)
    }

    struct Status: Decodable {
        struct User: Decodable {
            let openId: String?
            let status: String?
            let tokenStatus: String?

            var signedOut: Bool {
                tokenStatus == "expired" || (status == "missing" && tokenStatus == nil)
            }
        }
        struct Identities: Decodable { let user: User? }
        let identity: String
        let identities: Identities?
    }

    func status() async throws -> Status {
        // During keychain recovery the CLI can briefly report a bot as the default
        // identity while a valid or renewable user session still exists.
        func probe() async throws -> Status {
            let data = try await run(["auth", "status", "--json"], failure: .sessionUnavailable)
            let current = try JSONDecoder().decode(Status.self, from: data)
            if current.identity != "user", let user = current.identities?.user,
               user.status == "error" || user.tokenStatus == "valid" || user.tokenStatus == "needs_refresh" {
                throw LarkError.sessionUnavailable
            }
            return current
        }
        do { return try await probe() }
        catch LarkError.sessionUnavailable {
            try await Task.sleep(for: .milliseconds(500))
            return try await probe()
        }
    }

    func signedIn() async throws -> Bool {
        guard configured else { return false }
        return try await status().identity == "user"
    }

    func login(onLink: @escaping @Sendable (LoginStage, URL) -> Void) async throws {
        if !configured {
            _ = try await run(["config", "init", "--new", "--brand", "feishu", "--lang", "zh"],
                              failure: .configuration, stage: .configure) { onLink(.configure, $0) }
        }
        _ = try await run(["auth", "login", "--scope",
                           "calendar:calendar.event:read task:task:read task:task:write", "--json"],
                          failure: .authorization, stage: .authorize) { onLink(.authorize, $0) }
        guard try await signedIn() else { throw LarkError.authorization }
    }

    func logout() async throws {
        _ = try await run(["auth", "logout", "--json"], failure: .logout)
    }

    func agenda(days: [Date], calendar: Calendar) async throws -> [Event] {
        guard let first = days.first, let last = days.last else { return [] }
        let end = calendar.dateInterval(of: .day, for: last)!.end.addingTimeInterval(-1)
        let iso = ISO8601DateFormatter()
        let data = try await request(["calendar", "+agenda", "--as", "user", "--format", "json",
                                      "--start", iso.string(from: first), "--end", iso.string(from: end)],
                                     failure: .fetch)
        return try Event.decode(data, calendar: calendar)
    }

    // The CLI renews user tokens on API calls. Give a concurrent renewal time to finish,
    // but never replay a mutation whose result may already have reached Feishu.
    func request(_ arguments: [String], failure: LarkError) async throws -> Data {
        var canRetry = failure == .fetch || failure == .taskLoad
        while true {
            do {
                return try await run(arguments, failure: failure)
            } catch let problem as AccessFailure {
                if canRetry {
                    canRetry = false
                    try await Task.sleep(for: .milliseconds(500))
                    continue
                }
                switch problem {
                case .missingScope:
                    throw failure == .fetch ? LarkError.authorization : LarkError.taskAccess
                case .revoked:
                    throw LarkError.authorization
                case .checkSession:
                    let user = try? await status().identities?.user
                    try Task.checkCancellation()
                    if user?.signedOut == true { throw LarkError.authorization }
                    throw failure
                case .other:
                    throw failure
                }
            }
        }
    }

    static func verificationURL(line: String, stage: LoginStage) -> URL? {
        let raw: String
        switch stage {
        case .configure:
            raw = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard raw.hasPrefix("https://"), raw.contains("from=cli") else { return nil }
        case .authorize:
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  object["event"] as? String == "device_authorization",
                  let link = object["verification_uri_complete"] as? String else { return nil }
            raw = link
        }
        guard let url = URL(string: raw), url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              ["feishu.cn", "larksuite.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        return url
    }

    func run(_ arguments: [String], failure: LarkError, stage: LoginStage? = nil,
             onLink: (@Sendable (URL) -> Void)? = nil) async throws -> Data {
        try Task.checkCancellation()
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw LarkError.missingCLI }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let child = Child()
        let process = child.process
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "LANG": "zh_CN.UTF-8",
            "LARKSUITE_CLI_CONFIG_DIR": directory.path,
            "LARKSUITE_CLI_NO_UPDATE_NOTIFIER": "1",
            "NO_COLOR": "1",
        ]
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        // Registration streams its link on stderr. Login emits JSON lines on stdout.
        process.standardOutput = stage == .configure ? FileHandle.nullDevice as Any : pipe
        let diagnostics = arguments.first == "task" || arguments.first == "calendar" ? Pipe() : nil
        if let diagnostics { process.standardError = diagnostics }
        else { process.standardError = stage == .configure ? pipe as Any : FileHandle.nullDevice }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try child.start()
                        // Drain stderr alongside stdout so a verbose diagnostic cannot block the CLI.
                        let drain = diagnostics.map { pipe in
                            DispatchWorkItem { child.readFailure(from: pipe, operation: failure) }
                        }
                        if let drain { DispatchQueue.global().async(execute: drain) }
                        let timeout = DispatchWorkItem { child.stop(.network) }
                        DispatchQueue.global().asyncAfter(deadline: .now() + (stage == nil ? 45 : 660),
                                                          execute: timeout)
                        defer { timeout.cancel() }
                        var output = Data()
                        var linked = false
                        while true {
                            let chunk = pipe.fileHandleForReading.availableData
                            if chunk.isEmpty { break }
                            if stage == nil { output.append(chunk); continue }
                            guard let stage, !linked else { continue }
                            output.append(chunk)
                            while let newline = output.firstIndex(of: 10) {
                                let line = String(decoding: output[..<newline], as: UTF8.self)
                                output.removeSubrange(...newline)
                                if let url = Self.verificationURL(line: line, stage: stage) {
                                    linked = true
                                    onLink?(url)
                                    break
                                }
                            }
                        }
                        process.waitUntilExit()
                        drain?.wait()
                        try child.checkCompletion()
                        switch process.terminationStatus {
                        case 0: continuation.resume(returning: output)
                        case 3 where diagnostics != nil: throw child.failure
                        case 4: throw LarkError.network
                        default: throw failure
                        }
                    } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: {
            child.stop(nil)
        }
    }
}

// Exit 3 also covers config and transient credential errors. Only use the CLI's
// structured fields, never its localized messages or recovery links.
private enum AccessFailure: Error {
    case missingScope, revoked, checkSession, other

    private struct Envelope: Decodable {
        struct Problem: Decodable {
            let type: String
            let subtype: String
            let missingScopes: [String]?
        }
        let error: Problem
    }

    static func decode(_ data: Data, operation: LarkError) -> Self {
        // Warnings about renewal may precede the JSON object on stderr.
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let start = data.firstIndex(of: UInt8(ascii: "{")),
              let end = data.lastIndex(of: UInt8(ascii: "}")), start < end,
              let issue = try? decoder.decode(Envelope.self, from: data[start...end]).error else { return .other }
        switch (issue.type, issue.subtype) {
        case ("authorization", "missing_scope"), ("authorization", "token_scope_insufficient"):
            let scope = operation == .fetch ? "calendar:calendar.event:read"
                : (operation == .taskLoad ? "task:task:read" : "task:task:write")
            if let missing = issue.missingScopes, !missing.isEmpty, !missing.contains(scope) { return .other }
            return .missingScope
        case ("authorization", "user_unauthorized"), ("authentication", "refresh_token_revoked"),
             ("authentication", "refresh_token_expired"), ("authentication", "refresh_token_invalid"):
            return .revoked
        case ("authentication", "token_missing"), ("authentication", "token_invalid"),
             ("authentication", "token_expired"), ("authentication", "invalid_grant"),
             ("authentication", "refresh_token_reused"):
            return .checkSession
        default: return .other
        }
    }
}

// Serialise launching with cancellation so a cancelled task cannot leave a polling CLI running.
private final class Child: @unchecked Sendable {
    let process = Process()
    private let lock = NSLock()
    private var stopped: Error?
    private(set) var failure = AccessFailure.other

    func readFailure(from pipe: Pipe, operation: LarkError) {
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        failure = .decode(data, operation: operation)
    }

    func start() throws {
        try lock.withLock {
            if let stopped { throw stopped }
            try process.run()
        }
    }

    func stop(_ reason: LarkError?) {
        lock.withLock {
            guard stopped == nil else { return }
            stopped = reason as Error? ?? CancellationError()
            if process.isRunning { process.terminate() }
        }
    }

    func checkCompletion() throws {
        try lock.withLock { if let stopped { throw stopped } }
    }
}
