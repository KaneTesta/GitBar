import Foundation
import Testing
@testable import GitBarCore

@Test func remembersMultipleRepositoriesAndMigratesThePreviousSelection() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let preference = RepositoryPreference(file: folder.appending(path: "last-repo.json"))
    let first = URL(filePath: "/repos/first", directoryHint: .isDirectory)
    let second = URL(filePath: "/repos/second", directoryHint: .isDirectory)
    try JSONEncoder().encode(first.path).write(to: preference.file)
    #expect(preference.repositories() == [first])
    try preference.save(second)
    try preference.save(first)
    #expect(preference.load() == first)
    #expect(preference.repositories() == [first, second])
}
