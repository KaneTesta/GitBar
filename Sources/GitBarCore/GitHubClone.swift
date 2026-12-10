import Foundation

extension GitHubRepository {
    public var fullName: String { "\(owner)/\(name)" }

    public init?(cloneInput: String) {
        let input = cloneInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = input.contains("://") ? input : "https://github.com/\(input)"
        guard let url = URLComponents(string: source), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !url.percentEncodedPath.contains("%") else { return nil }
        self.init(remoteURL: source)
    }
}

public enum GitHubCloneError: LocalizedError, Equatable {
    case missingCLI
    case listingFailed
    case destinationExists
    case cloneFailed

    public var errorDescription: String? {
        switch self {
        case .missingCLI: "Install GitHub CLI and run gh auth login to browse your repositories."
        case .listingFailed: "Couldn’t load repositories. Check your connection and run gh auth status to verify your sign-in."
        case .destinationExists: "A file or folder with this repository’s name already exists there. Choose another location."
        case .cloneFailed: "Couldn’t clone the repository. Check your connection and that your GitHub account has access."
        }
    }
}

public enum GitHubClone {
    public struct Entry: Identifiable, Sendable {
        public let repository: GitHubRepository
        public let isPrivate: Bool
        public var id: String { repository.fullName }
    }

    public static func listRepositories() throws -> [Entry] {
        struct Result: Decodable {
            let full_name: String
            let `private`: Bool
        }

        guard let gh = GitHubCLI.executable else { throw GitHubCloneError.missingCLI }
        let process = Process()
        let stdout = Pipe()
        process.executableURL = URL(filePath: gh)
        process.arguments = [
            "api", "--hostname", "github.com", "--paginate", "--slurp",
            "user/repos?per_page=100&sort=pushed&direction=desc"
        ]
        process.environment = GitHubCLI.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(25), execute: timeout)
        defer { timeout.cancel() }

        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let pages = try? JSONDecoder().decode([[Result]].self, from: data) else {
            throw GitHubCloneError.listingFailed
        }
        return pages.joined().compactMap { item in
            guard let repository = GitHubRepository(cloneInput: item.full_name) else { return nil }
            return Entry(repository: repository, isPrivate: item.private)
        }
    }

    public static func clone(_ repository: GitHubRepository, into parent: URL) throws -> URL {
        let files = FileManager.default
        let destination = parent.appending(path: repository.name, directoryHint: .isDirectory)
        guard !files.fileExists(atPath: destination.path) else { throw GitHubCloneError.destinationExists }

        // Publish the checkout only after Git finishes. A failed clone leaves the chosen path free.
        let staging = parent.appending(path: ".gitbar-\(UUID())", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        let checkout = staging.appending(path: "checkout", directoryHint: .isDirectory)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/git")
        process.currentDirectoryURL = staging
        var arguments = ["-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=45"]
        var environment = GitHubCLI.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        if let gh = GitHubCLI.executable {
            let directory = URL(filePath: gh).deletingLastPathComponent().path
            environment["PATH"] = "\(directory):\(environment["PATH"] ?? "/usr/bin:/bin")"
            arguments += ["-c", "credential.https://github.com.helper=",
                          "-c", "credential.https://github.com.helper=!gh auth git-credential"]
        }
        process.arguments = arguments + [
            "clone", "--", "https://github.com/\(repository.fullName).git", checkout.path
        ]
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw GitHubCloneError.cloneFailed }
        do {
            try files.moveItem(at: checkout, to: destination)
        } catch CocoaError.fileWriteFileExists {
            throw GitHubCloneError.destinationExists
        }
        return destination
    }
}
