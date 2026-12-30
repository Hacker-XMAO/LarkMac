import Foundation

enum LarkError: LocalizedError, Equatable {
    case missingCLI, configuration, authorization, network, badResponse, fetch, logout
    case taskAccess, taskLoad, taskCreate, taskChange

    var errorDescription: String? {
        switch self {
        case .missingCLI: "找不到随附的飞书组件，请重新安装 LarkMac。"
        case .configuration: "飞书应用配置未完成。请重试，或向管理员确认应用创建权限。"
        case .authorization: "请登录飞书，并允许读取日程及管理任务。"
        case .taskAccess: "需要授权读取和更新飞书任务。"
        case .taskLoad: "无法读取任务，请刷新重试。"
        case .taskCreate: "未能确认创建结果，请刷新后重试。"
        case .taskChange: "未能更新任务状态，请刷新后重试。"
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
        let data = try await run(["calendar", "+agenda", "--as", "user", "--format", "json",
                                  "--start", iso.string(from: first), "--end", iso.string(from: end)],
                                 failure: .fetch)
        return try Event.decode(data, calendar: calendar)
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
        process.standardError = stage == .configure ? pipe as Any : FileHandle.nullDevice

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try child.start()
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
                        try child.checkCompletion()
                        switch process.terminationStatus {
                        case 0: continuation.resume(returning: output)
                        case 3 where failure == .fetch: throw LarkError.authorization
                        case 3 where arguments.first == "task": throw LarkError.taskAccess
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

// Serialise launching with cancellation so a cancelled task cannot leave a polling CLI running.
private final class Child: @unchecked Sendable {
    let process = Process()
    private let lock = NSLock()
    private var stopped: Error?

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
