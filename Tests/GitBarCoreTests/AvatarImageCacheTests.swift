import Foundation
import Testing
@testable import GitBarCore

@Test func avatarImageIsReusedAfterRelaunchAndRefetchedAfterOneDay() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }

    let url = URL(string: "https://avatars.githubusercontent.com/u/1?s=80")!
    let first = Data([1])
    let updated = Data([2])
    let original = AvatarImageCache(directory: directory, download: { _ in first })
    #expect(await original.data(for: url) == first)

    let reopened = AvatarImageCache(directory: directory, download: { _ in updated })
    #expect(await reopened.data(for: url) == first)

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    let cachedFile = try #require(files.first)
    let yesterday = Date().addingTimeInterval(-25 * 60 * 60)
    try FileManager.default.setAttributes([.modificationDate: yesterday], ofItemAtPath: cachedFile.path)
    #expect(await reopened.data(for: url) == updated)
}

@Test func concurrentAvatarViewsShareOneDownload() async {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = URL(string: "https://avatars.githubusercontent.com/u/2?s=80")!
    let server = AvatarFixture()
    let cache = AvatarImageCache(directory: directory, download: { _ in await server.serve() })

    async let first = cache.data(for: url)
    async let second = cache.data(for: url)
    let (firstImage, secondImage) = await (first, second)
    #expect(firstImage == Data([1]))
    #expect(secondImage == firstImage)
    #expect(await server.requests == 1)
}

private actor AvatarFixture {
    private(set) var requests = 0

    func serve() async -> Data {
        requests += 1
        try? await Task.sleep(for: .milliseconds(25))
        return Data([1])
    }
}
