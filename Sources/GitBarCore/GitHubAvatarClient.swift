import Foundation

public struct GitHubRepository: Hashable, Sendable {
    public let owner: String
    public let name: String

    init?(remoteURL: String) {
        let scpPrefix = "git@github.com:"
        let path: String
        if remoteURL.hasPrefix(scpPrefix) {
            path = String(remoteURL.dropFirst(scpPrefix.count))
        } else {
            guard let url = URLComponents(string: remoteURL),
                  url.host?.lowercased() == "github.com", let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "ssh",
                  url.port == nil || url.port == (scheme == "https" ? 443 : 22) else { return nil }
            path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let owner = String(parts[0])
        let repository = String(parts[1])
        let name = repository.hasSuffix(".git") ? String(repository.dropLast(4)) : repository
        guard owner.range(of: #"\A[A-Za-z0-9-]{1,39}\z"#, options: .regularExpression) != nil,
              name.range(of: #"\A[A-Za-z0-9_.-]{1,100}\z"#, options: .regularExpression) != nil,
              name != ".", name != ".." else { return nil }
        self.owner = owner
        self.name = name
    }
}

public struct GitHubCommit: Hashable, Sendable {
    public let repository: GitHubRepository
    public let sha: String
    fileprivate var endpoint: String { "repos/\(repository.owner)/\(repository.name)/commits/\(sha)" }
}

public actor GitHubAvatarClient {
    private struct CacheEntry {
        let avatar: URL?
        let expires: Date
    }

    private var cache: [GitHubCommit: CacheEntry] = [:]
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        session = URLSession(configuration: config)
    }

    public func avatar(for commit: GitHubCommit) async -> URL? {
        if let cached = cache[commit], cached.expires > Date() {
            return cached.avatar
        }

        let data = await Task.detached(priority: .utility) { Self.authenticatedResponse(for: commit) }.value
        guard !Task.isCancelled else { return nil }
        let response: Data?
        if let data {
            response = data
        } else {
            response = await publicResponse(for: commit)
        }
        let avatar = response.flatMap(Self.avatarURL(from:))
        if cache.count >= 128 { cache.removeAll(keepingCapacity: true) }
        cache[commit] = CacheEntry(avatar: avatar, expires: Date().addingTimeInterval(avatar == nil ? 60 : 3_600))
        return avatar
    }

    private static func authenticatedResponse(for commit: GitHubCommit) -> Data? {
        guard let gh = GitHubCLI.executable else { return nil }

        let process = Process()
        let stdout = Pipe()
        process.executableURL = URL(filePath: gh)
        process.arguments = [
            "api", "--hostname", "github.com", commit.endpoint,
            "--jq", "{author: {avatar_url: .author.avatar_url}}"
        ]
        process.environment = GitHubCLI.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(6), execute: timeout)
        defer { timeout.cancel() }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }

    private func publicResponse(for commit: GitHubCommit) async -> Data? {
        guard let url = URL(string: "https://api.github.com/\(commit.endpoint)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    static func avatarURL(from data: Data) -> URL? {
        struct Response: Decodable {
            struct Author: Decodable { let avatar_url: String? }
            let author: Author?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let avatar = response.author?.avatar_url, var url = URLComponents(string: avatar),
              url.scheme == "https", url.host?.lowercased() == "avatars.githubusercontent.com",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return nil }
        url.queryItems = (url.queryItems ?? []).filter { $0.name != "s" } + [URLQueryItem(name: "s", value: "80")]
        return url.url
    }
}


enum GitHubCLI {
    static var executable: String? {
        let path = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let directories = ["/opt/homebrew/bin", "/usr/local/bin"] + path.filter { $0.hasPrefix("/") }
        return directories.map { $0 + "/gh" }.first(where: FileManager.default.isExecutableFile(atPath:))
    }

    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["GH_NO_UPDATE_NOTIFIER"] = "1"
        environment.removeValue(forKey: "GH_DEBUG")
        return environment
    }
}
