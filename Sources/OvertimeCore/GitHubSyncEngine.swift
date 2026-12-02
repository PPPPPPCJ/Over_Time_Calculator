import Foundation

// MARK: - 云同步配置（仅保存在本机，永不随 store.json 上传）

public struct GitHubSyncConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var owner: String
    public var repo: String
    public var branch: String
    public var filePath: String
    public var token: String
    public var autoSync: Bool
    public var lastSyncedAt: Date?

    public static let `default` = GitHubSyncConfig(
        enabled: false,
        owner: "",
        repo: "Over_Time_Calculator_Data",
        branch: "main",
        filePath: "store.json",
        token: "",
        autoSync: true,
        lastSyncedAt: nil
    )

    public init(
        enabled: Bool = false,
        owner: String = "",
        repo: String = "Over_Time_Calculator_Data",
        branch: String = "main",
        filePath: String = "store.json",
        token: String = "",
        autoSync: Bool = true,
        lastSyncedAt: Date? = nil
    ) {
        self.enabled = enabled
        self.owner = owner.trimmingCharacters(in: .whitespacesAndNewlines)
        self.repo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBranch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        self.branch = cleanBranch.isEmpty ? "main" : cleanBranch
        let cleanPath = filePath.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.filePath = cleanPath.isEmpty ? "store.json" : cleanPath
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.autoSync = autoSync
        self.lastSyncedAt = lastSyncedAt
    }

    public var isConfigured: Bool {
        !owner.isEmpty && !repo.isEmpty && !token.isEmpty
    }

    public var repositoryFullName: String {
        "\(owner)/\(repo)"
    }

    /// 生成供 iPhone 扫码一键配对的 URL（overtimebar://pair?...）
    public func makePairingURL() -> String? {
        guard isConfigured else { return nil }
        var comps = URLComponents()
        comps.scheme = "overtimebar"
        comps.host = "pair"
        comps.queryItems = [
            URLQueryItem(name: "owner", value: owner),
            URLQueryItem(name: "repo", value: repo),
            URLQueryItem(name: "branch", value: branch),
            URLQueryItem(name: "path", value: filePath),
            URLQueryItem(name: "token", value: token)
        ]
        return comps.string
    }

    /// 解析 iPhone 扫描二维码或粘贴的配对链接
    public static func fromPairingURL(_ raw: String) -> GitHubSyncConfig? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              comps.scheme?.lowercased() == "overtimebar",
              comps.host?.lowercased() == "pair",
              let items = comps.queryItems
        else {
            return nil
        }
        var map: [String: String] = [:]
        for item in items {
            if let value = item.value {
                map[item.name] = value
            }
        }
        guard let owner = map["owner"], !owner.isEmpty,
              let repo = map["repo"], !repo.isEmpty,
              let token = map["token"], !token.isEmpty
        else {
            return nil
        }
        return GitHubSyncConfig(
            enabled: true,
            owner: owner,
            repo: repo,
            branch: map["branch"] ?? "main",
            filePath: map["path"] ?? "store.json",
            token: token,
            autoSync: true,
            lastSyncedAt: nil
        )
    }
}

// MARK: - 本机安全配置文件存储（独立于 store.json，权限 0600）

public final class SyncConfigStore: @unchecked Sendable {
    public let fileURL: URL
    public private(set) var config: GitHubSyncConfig

    public static func defaultConfigURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("OvertimeBar", isDirectory: true).appendingPathComponent("sync_config.json")
    }

    public init(fileURL: URL = SyncConfigStore.defaultConfigURL()) {
        self.fileURL = fileURL
        self.config = .default
        load()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? OvertimeStore.makeJSONDecoder().decode(GitHubSyncConfig.self, from: data)
        else {
            return
        }
        self.config = decoded
    }

    public func save(_ next: GitHubSyncConfig) {
        self.config = next
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? OvertimeStore.makeJSONEncoder().encode(next) {
            try? data.write(to: fileURL, options: [.atomic])
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
    }
}

// MARK: - 同步结果与错误类型

public enum SyncError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized
    case repositoryNotFound(String)
    case publicRepositoryBlocked(String)
    case conflictRetryExhausted
    case httpError(statusCode: Int, message: String)
    case invalidRemoteContent(String)
    case networkFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先填写 GitHub 用户名、私有仓库名和访问令牌（Token）"
        case .invalidURL:
            return "仓库地址格式无效，请检查用户名与仓库名"
        case .unauthorized:
            return "GitHub Token 无效或缺少该仓库 Contents 读写权限（HTTP 401/403）"
        case .repositoryNotFound(let repo):
            return "未找到仓库 \(repo)，请确认仓库已创建且 Token 有权访问"
        case .publicRepositoryBlocked(let repo):
            return "安全拦截：仓库 \(repo) 是公开仓库！为防止泄露个人薪资与加班数据，仅允许同步到 Private（私有）仓库"
        case .conflictRetryExhausted:
            return "另一台设备刚刚同步了更新，冲突重试次数已用尽，请再点一次立即同步"
        case .httpError(let code, let msg):
            return "GitHub 同步失败（HTTP \(code)）：\(msg)"
        case .invalidRemoteContent(let msg):
            return "远端同步文件格式异常：\(msg)"
        case .networkFailure(let msg):
            return "网络连接失败：\(msg)"
        }
    }
}

public struct SyncOutcome: Equatable, Sendable {
    public let syncedAt: Date
    public let uploaded: Bool
    public let pulledChanges: Bool
    public let totalEntries: Int
    public let summaryMessage: String
}

// MARK: - GitHub Contents REST API 双向同步客户端

public actor GitHubSyncClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    private struct RepoMetaResponse: Decodable {
        let full_name: String
        let `private`: Bool
        let default_branch: String?
    }

    private struct GitHubContentResponse: Decodable {
        let sha: String
        let content: String?
        let encoding: String?
    }

    private struct GitHubPutBody: Encodable {
        let message: String
        let content: String
        let branch: String
        let sha: String?
    }

    private struct GitHubErrorBody: Decodable {
        let message: String?
    }

    /// 校验 Token 与仓库是否可用，并强制校验目标仓库必须是 Private（私有）
    public func verifyPrivateRepository(config: GitHubSyncConfig) async throws -> String {
        guard config.isConfigured else { throw SyncError.notConfigured }
        guard let url = URL(string: "https://api.github.com/repos/\(escapeSegment(config.owner))/\(escapeSegment(config.repo))") else {
            throw SyncError.invalidURL
        }
        let (data, http) = try await performRequest(url: url, method: "GET", token: config.token, body: nil)
        switch http.statusCode {
        case 200:
            let meta = try JSONDecoder().decode(RepoMetaResponse.self, from: data)
            guard meta.private else {
                throw SyncError.publicRepositoryBlocked(meta.full_name)
            }
            return meta.full_name
        case 401, 403:
            throw SyncError.unauthorized
        case 404:
            throw SyncError.repositoryNotFound(config.repositoryFullName)
        default:
            throw SyncError.httpError(statusCode: http.statusCode, message: extractMessage(from: data))
        }
    }

    /// 执行一次完整的「校验私密性 -> 拉取远端 -> LWW 双向合并 -> 按需回传（带 409 冲突重试）」
    public func sync(
        store: OvertimeStore,
        config: GitHubSyncConfig,
        deviceLabel: String,
        preserveLocalDesktopLayout: Bool
    ) async throws -> SyncOutcome {
        guard config.isConfigured else { throw SyncError.notConfigured }
        _ = try await verifyPrivateRepository(config: config)

        let maxAttempts = 2
        for attempt in 1...maxAttempts {
            let remote = try await fetchRemoteSnapshot(config: config)
            let localSnapshot = store.snapshot

            if let remote {
                let mergeResult = OvertimeStore.mergeSnapshots(
                    local: localSnapshot,
                    remote: remote.snapshot,
                    preserveLocalDesktopLayout: preserveLocalDesktopLayout
                )

                if mergeResult.localChanged {
                    store.applyMergedSnapshot(mergeResult.merged)
                }

                if mergeResult.remoteChanged {
                    let pushed = try await uploadSnapshot(
                        mergeResult.merged,
                        sha: remote.sha,
                        config: config,
                        deviceLabel: deviceLabel
                    )
                    if !pushed {
                        if attempt < maxAttempts { continue }
                        throw SyncError.conflictRetryExhausted
                    }
                }

                let now = Date()
                let msg: String
                switch (mergeResult.localChanged, mergeResult.remoteChanged) {
                case (true, true):
                    msg = "双向同步完成（已合并双端更新）"
                case (true, false):
                    msg = "已拉取远端最新记录"
                case (false, true):
                    msg = "已上传本机更新到私有云"
                case (false, false):
                    msg = "已是最新（无需更新）"
                }

                return SyncOutcome(
                    syncedAt: now,
                    uploaded: mergeResult.remoteChanged,
                    pulledChanges: mergeResult.localChanged,
                    totalEntries: store.snapshot.entries.count,
                    summaryMessage: msg
                )
            } else {
                // 远端尚无 store.json，直接初始化上传本机数据
                let pushed = try await uploadSnapshot(
                    localSnapshot,
                    sha: nil,
                    config: config,
                    deviceLabel: deviceLabel
                )
                if !pushed {
                    if attempt < maxAttempts { continue }
                    throw SyncError.conflictRetryExhausted
                }
                return SyncOutcome(
                    syncedAt: Date(),
                    uploaded: true,
                    pulledChanges: false,
                    totalEntries: localSnapshot.entries.count,
                    summaryMessage: "已首次初始化上传到私有云"
                )
            }
        }

        throw SyncError.conflictRetryExhausted
    }

    private func fetchRemoteSnapshot(config: GitHubSyncConfig) async throws -> (snapshot: StoreSnapshot, sha: String)? {
        guard let url = contentURL(config: config, includeRefQuery: true) else {
            throw SyncError.invalidURL
        }
        let (data, http) = try await performRequest(url: url, method: "GET", token: config.token, body: nil)
        switch http.statusCode {
        case 200:
            let resp = try JSONDecoder().decode(GitHubContentResponse.self, from: data)
            guard let base64Raw = resp.content else {
                throw SyncError.invalidRemoteContent("远端响应缺少 content 字段")
            }
            let cleaned = base64Raw.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
            guard let jsonData = Data(base64Encoded: cleaned) else {
                throw SyncError.invalidRemoteContent("Base64 解码失败")
            }
            do {
                let snapshot = try OvertimeStore.makeJSONDecoder().decode(StoreSnapshot.self, from: jsonData)
                return (snapshot, resp.sha)
            } catch {
                throw SyncError.invalidRemoteContent(error.localizedDescription)
            }
        case 404:
            return nil
        case 401, 403:
            throw SyncError.unauthorized
        default:
            throw SyncError.httpError(statusCode: http.statusCode, message: extractMessage(from: data))
        }
    }

    /// 返回 true 表示上传成功；返回 false 表示 409/422 冲突，需要重试拉取合并
    private func uploadSnapshot(
        _ snapshot: StoreSnapshot,
        sha: String?,
        config: GitHubSyncConfig,
        deviceLabel: String
    ) async throws -> Bool {
        guard let url = contentURL(config: config, includeRefQuery: false) else {
            throw SyncError.invalidURL
        }
        let payloadData = try OvertimeStore.makeJSONEncoder().encode(snapshot)
        let body = GitHubPutBody(
            message: "sync(\(deviceLabel)): update overtime store",
            content: payloadData.base64EncodedString(),
            branch: config.branch,
            sha: sha
        )
        let bodyData = try JSONEncoder().encode(body)
        let (data, http) = try await performRequest(url: url, method: "PUT", token: config.token, body: bodyData)

        switch http.statusCode {
        case 200, 201:
            return true
        case 409, 422:
            return false
        case 401, 403:
            throw SyncError.unauthorized
        case 404:
            throw SyncError.repositoryNotFound(config.repositoryFullName)
        default:
            throw SyncError.httpError(statusCode: http.statusCode, message: extractMessage(from: data))
        }
    }

    private func contentURL(config: GitHubSyncConfig, includeRefQuery: Bool) -> URL? {
        let escapedOwner = escapeSegment(config.owner)
        let escapedRepo = escapeSegment(config.repo)
        let escapedPath = config.filePath
            .split(separator: "/")
            .map { escapeSegment(String($0)) }
            .joined(separator: "/")
        var comps = URLComponents(string: "https://api.github.com/repos/\(escapedOwner)/\(escapedRepo)/contents/\(escapedPath)")
        if includeRefQuery {
            comps?.queryItems = [URLQueryItem(name: "ref", value: config.branch)]
        }
        return comps?.url
    }

    private func escapeSegment(_ str: String) -> String {
        str.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? str
    }

    private func performRequest(
        url: URL,
        method: String,
        token: String,
        body: Data?
    ) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("OvertimeBar-Sync/1.3", forHTTPHeaderField: "User-Agent")
        if let body {
            req.httpBody = body
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw SyncError.networkFailure("响应协议异常")
            }
            return (data, http)
        } catch let err as SyncError {
            throw err
        } catch {
            throw SyncError.networkFailure(error.localizedDescription)
        }
    }

    private func extractMessage(from data: Data) -> String {
        if let err = try? JSONDecoder().decode(GitHubErrorBody.self, from: data),
           let msg = err.message, !msg.isEmpty {
            return msg
        }
        return "未知服务端响应"
    }
}
