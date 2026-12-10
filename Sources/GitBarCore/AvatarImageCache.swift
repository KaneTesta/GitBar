import CryptoKit
import Foundation
import ImageIO

public actor AvatarImageCache {
    public static let shared = AvatarImageCache(
        directory: URL.cachesDirectory.appending(path: "GitBar/Avatars", directoryHint: .isDirectory),
        download: fetchImage
    )

    private static let lifetime: TimeInterval = 24 * 60 * 60
    private static let maximumEntries = 128
    private static let maximumImageSize = 256 * 1024
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 12
        return URLSession(configuration: configuration)
    }()

    private let directory: URL
    private let download: @Sendable (URL) async -> Data?
    private var downloads: [URL: Task<Data?, Never>] = [:]

    init(directory: URL, download: @escaping @Sendable (URL) async -> Data?) {
        self.directory = directory
        self.download = download
    }

    public func data(for url: URL) async -> Data? {
        let key = SHA256.hash(data: Data(url.absoluteString.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let file = directory.appending(path: key).appendingPathExtension("avatar")
        let files = FileManager.default
        if let modified = modificationDate(of: file), Date().timeIntervalSince(modified) < Self.lifetime,
           let data = try? Data(contentsOf: file), !data.isEmpty {
            return data
        }

        if let pending = downloads[url] { return await pending.value }
        let task = Task { [download] in await download(url) }
        downloads[url] = task
        defer { downloads[url] = nil }
        guard let data = await task.value else { return nil }

        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            trim()
        } catch {
            // A cache write failure should not prevent displaying the downloaded avatar.
        }
        return data
    }

    private func modificationDate(of file: URL) -> Date? {
        try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private func trim() {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let stored = try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else {
            return
        }

        let expiry = Date().addingTimeInterval(-Self.lifetime)
        let entries = stored.filter { $0.pathExtension == "avatar" }.compactMap { file in
            modificationDate(of: file).map { (file: file, modified: $0) }
        }.sorted { $0.modified > $1.modified }
        for (index, entry) in entries.enumerated() where index >= Self.maximumEntries || entry.modified <= expiry {
            try? files.removeItem(at: entry.file)
        }
    }

    private static func fetchImage(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= maximumImageSize,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete else { return nil }
        return data
    }
}
