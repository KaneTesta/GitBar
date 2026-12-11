import Foundation

enum ClaudeSessions {
    static func load() throws -> [AgentSession] {
        guard let executable else { throw CocoaError(.fileNoSuchFile) }
        let command = Process()
        let output = Pipe()
        command.executableURL = executable
        command.arguments = ["agents", "--json"]
        command.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = output
        command.standardError = FileHandle.nullDevice
        try command.run()

        let timeout = DispatchWorkItem { if command.isRunning { command.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(4), execute: timeout)
        defer { timeout.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return try AgentSession.claudeSessions(data)
    }

    private static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
            .filter { $0.hasPrefix("/") }.map(String.init)
        let directories = paths + [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"]
        for directory in directories {
            let file = URL(filePath: directory, directoryHint: .isDirectory).appending(path: "claude")
            if FileManager.default.isExecutableFile(atPath: file.path) { return file }
        }

        let desktopCLI = home.appending(path: "Library/Application Support/Claude/claude-code")
        let versions = folders(in: desktopCLI).sorted {
            $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending
        }
        return versions.lazy.flatMap { folders(in: $0) }
            .map { $0.appending(path: "claude.app/Contents/MacOS/claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func folders(in root: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                       options: [.skipsHiddenFiles]))?
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true } ?? []
    }
}
