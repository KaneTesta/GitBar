import Foundation
import Testing
@testable import GitBarCore

@Test func mergeGraphAndBranchNamesComeFromGit() throws {
    try withRepository { root in
        let base = try git(root, "rev-parse", "HEAD")
        try git(root, "switch", "-c", "feature/waves")
        try commit(root, file: "feature.txt", contents: "Feature\n", message: "Build wave schedule")
        let feature = try git(root, "rev-parse", "HEAD")
        try git(root, "switch", "main")
        try commit(root, file: "main.txt", contents: "Main\n", message: "Update opening hours")
        try git(root, "merge", "--no-ff", "feature/waves", "-m", "Merge wave schedule")
        try git(root, "branch", "ops/waves")
        let snapshot = try Repository.open(root).snapshot()
        #expect(snapshot.currentBranch == "main")
        #expect(snapshot.rows.first?.commit.subject == "Merge wave schedule")
        #expect(snapshot.rows.first?.commit.parents.count == 2)
        #expect(snapshot.rows.first?.outgoing.count == 2)
        #expect(snapshot.rows.first?.outgoing.contains { $0.from != $0.to } == true)
        #expect(snapshot.rows.first?.branches.map(\.name) == ["main", "ops/waves"])
        #expect(snapshot.rows.first { $0.id == feature }?.branches.map(\.name) == ["feature/waves"])
        #expect(snapshot.rows.first { $0.id == base }?.commit.parents.isEmpty == true)
    }
}

@Test func mainStaysVisibleBesideTheCurrentBranchOnASharedCommit() throws {
    try withRepository { root in
        try git(root, "branch", "alpha")
        try git(root, "switch", "-c", "topic")
        let snapshot = try Repository.open(root).snapshot()
        let row = try #require(snapshot.rows.first)
        #expect(row.branches.map(\.name) == ["topic", "main", "alpha"])
    }
}

@Test func commitDetailsReadMessageAuthorAndChangedFilesWithoutMovingHead() throws {
    try withRepository { root in
        try commit(root, file: "old name.txt", contents: "same contents\n", message: "Add old file")
        let parent = try git(root, "rev-parse", "HEAD")
        try git(root, "mv", "--", "old name.txt", "new\nname.txt")
        try "Changed readme\n".write(to: root.appending(path: "README.md"), atomically: true, encoding: .utf8)
        try git(root, "add", "--", "README.md")
        try git(root, "-c", "user.name=Casey Developer", "-c", "user.email=12345+casey@users.noreply.github.com",
                "commit", "-m", "Rename the file", "-m", "Explain the rename.\nKeep this second line.")
        let revision = try git(root, "rev-parse", "HEAD")
        try commit(root, file: "active.txt", contents: "Newer commit\n", message: "Stay on this revision")
        let active = try git(root, "rev-parse", "HEAD")
        let details = try Repository.open(root).commitDetails(revision)
        #expect(details.subject == "Rename the file")
        #expect(details.body == "Explain the rename.\nKeep this second line.")
        #expect(details.author.name == "Casey Developer")
        #expect(details.author.initials == "CD")
        #expect(details.author.githubAvatarURL?.absoluteString == "https://avatars.githubusercontent.com/u/12345?s=80")
        #expect(details.authoredAt != nil)
        #expect(details.parents == [parent])
        #expect(details.changedFiles.map(\.kind) == [.modified, .renamed])
        #expect(details.changedFiles.last?.path == "new\nname.txt")
        #expect(details.changedFiles.last?.previousPath == "old name.txt")
        #expect(try git(root, "rev-parse", "HEAD") == active)
    }
}

@Test func rootAndMergeCommitDetailsUseFirstParentAndLocalAuthorFallback() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let initial = try repo.commitDetails(git(root, "rev-parse", "HEAD"))
        #expect(initial.parents.isEmpty)
        #expect(initial.body.isEmpty)
        #expect(initial.author.githubAvatarURL == nil)
        #expect(initial.changedFiles.map(\.kind) == [.added])
        try git(root, "switch", "-c", "side")
        try commit(root, file: "side.txt", contents: "Side\n", message: "Add side")
        try git(root, "switch", "main")
        try commit(root, file: "main.txt", contents: "Main\n", message: "Add main")
        try git(root, "merge", "--no-ff", "side", "-m", "Merge side")
        let merge = try repo.commitDetails(git(root, "rev-parse", "HEAD"))
        #expect(merge.parents.count == 2)
        #expect(merge.changedFiles.map(\.path) == ["side.txt"])
    }
}

@Test func switchingProtectsConflictingEditsAndPreservesNonconflictingEdits() throws {
    try withRepository { root in
        try git(root, "switch", "-c", "feature/safe")
        try commit(root, file: "README.md", contents: "Branch content\n", message: "Update readme")
        try git(root, "switch", "main")
        let file = root.appending(path: "README.md")
        let repo = try Repository.open(root)
        try "Local work\n".write(to: file, atomically: true, encoding: .utf8)
        #expect(throws: GitFailure.self) { try repo.switchBranch(to: "feature/safe") }
        #expect(try repo.snapshot().currentBranch == "main")
        #expect(try String(contentsOf: file, encoding: .utf8) == "Local work\n")
        try "Base\n".write(to: file, atomically: true, encoding: .utf8)
        let untracked = root.appending(path: "notes.txt")
        try "Keep this\n".write(to: untracked, atomically: true, encoding: .utf8)
        try repo.switchBranch(to: "feature/safe")
        #expect(try repo.snapshot().currentBranch == "feature/safe")
        #expect(try String(contentsOf: untracked, encoding: .utf8) == "Keep this\n")
    }
}

@Test func commitCheckoutDetachesHeadAtTheExactRevision() throws {
    try withRepository { root in
        let original = try git(root, "rev-parse", "HEAD")
        try commit(root, file: "README.md", contents: "Updated\n", message: "Update readme")
        let mainTip = try git(root, "rev-parse", "HEAD")
        let repo = try Repository.open(root)
        let file = root.appending(path: "README.md")
        try "Conflicting edits\n".write(to: file, atomically: true, encoding: .utf8)
        #expect(throws: GitFailure.self) { try repo.checkoutCommit(original) }
        #expect(try repo.snapshot().currentBranch == "main")
        #expect(try String(contentsOf: file, encoding: .utf8) == "Conflicting edits\n")
        try "Updated\n".write(to: file, atomically: true, encoding: .utf8)
        try repo.checkoutCommit(original)
        #expect(try git(root, "rev-parse", "HEAD") == original)
        #expect(try repo.snapshot().currentBranch == nil)
        #expect(try git(root, "rev-parse", "refs/heads/main") == mainTip)
        #expect(throws: GitFailure.self) { try repo.checkoutCommit("main") }
    }
}

@Test func detachedHeadAndUnbornReposStayUsable() throws {
    try withRepository { root in
        try git(root, "switch", "--detach")
        let snapshot = try Repository.open(root).snapshot()
        #expect(snapshot.currentBranch == nil)
        #expect(snapshot.rows.count == 1)
        let empty = root.appending(path: "unborn")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        try git(empty, "init", "-b", "first")
        try "First file\n".write(to: empty.appending(path: "first.txt"), atomically: true, encoding: .utf8)
        let unborn = try Repository.open(empty).snapshot()
        #expect(unborn.currentBranch == "first")
        #expect(unborn.rows.isEmpty)
        #expect(unborn.changedFileCount == 1)
    }
}

@Test func workingTreeCountIncludesIndexWorktreeAndUntrackedFilesOnce() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        #expect(try repo.snapshot().changedFileCount == 0)
        try commit(root, file: "old name", contents: "Rename me\n", message: "Add rename fixture")
        try commit(root, file: ".gitignore", contents: "ignored.txt\n", message: "Ignore local file")
        let readme = root.appending(path: "README.md")
        try "Staged change\n".write(to: readme, atomically: true, encoding: .utf8)
        try git(root, "add", "--", "README.md")
        try "More edits\n".write(to: readme, atomically: true, encoding: .utf8)
        try git(root, "mv", "--", "old name", "renamed name")
        try "Untracked\n".write(to: root.appending(path: "new\nfile.txt"), atomically: true, encoding: .utf8)
        try "Ignored\n".write(to: root.appending(path: "ignored.txt"), atomically: true, encoding: .utf8)
        #expect(try repo.snapshot().changedFileCount == 3)
        try git(root, "add", "-A")
        try git(root, "commit", "-m", "Commit working tree changes")
        #expect(try repo.snapshot().changedFileCount == 0)
    }
}

@Test func stagesLiteralFilesAndCommitsOnlyTheIndexWithTitleAndBody() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let readme = root.appending(path: "README.md")
        let filename = ":(literal)file\nname.swift"
        try "Staged version\n".write(to: readme, atomically: true, encoding: .utf8)
        try git(root, "add", "--", "README.md")
        try "Unstaged version\n".write(to: readme, atomically: true, encoding: .utf8)
        try "New file\n".write(to: root.appending(path: filename), atomically: true, encoding: .utf8)
        let before = try repo.snapshot()
        let dirtyReadme = try #require(before.workingTree.first { $0.path == "README.md" })
        #expect(dirtyReadme.isStaged && dirtyReadme.canStage)
        let newFile = try #require(before.workingTree.first { $0.path == filename })
        #expect(!newFile.isStaged && newFile.canStage)
        try repo.stage(newFile)
        #expect(try repo.snapshot().workingTree.first { $0.path == filename }?.isStaged == true)
        try repo.commit(title: "Update docs", description: "First paragraph.\n\nSecond paragraph.")
        #expect(try git(root, "log", "-1", "--format=%s%n%b") == "Update docs\nFirst paragraph.\n\nSecond paragraph.")
        #expect(try git(root, "show", "HEAD:README.md") == "Staged version")
        #expect(try git(root, "show", "HEAD:\(filename)") == "New file")
        #expect(try String(contentsOf: readme, encoding: .utf8) == "Unstaged version\n")
        #expect(try repo.snapshot().changedFileCount == 1)
    }
}

@Test func stagesAChangedRenameAndThenAllRemainingChanges() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        try git(root, "mv", "--", "README.md", "renamed.txt")
        try "Updated after staging rename\n".write(to: root.appending(path: "renamed.txt"), atomically: true, encoding: .utf8)
        try "New note\n".write(to: root.appending(path: "new.txt"), atomically: true, encoding: .utf8)
        let rename = try #require(repo.snapshot().workingTree.first { $0.path == "renamed.txt" })
        #expect(rename.previousPath == "README.md")
        #expect(rename.isStaged && rename.canStage)
        try repo.stage(rename)
        try repo.stageAll()
        let staged = try repo.snapshot()
        #expect(staged.workingTree.allSatisfy { $0.isStaged && !$0.canStage })
        #expect(throws: GitFailure.self) { try repo.commit(title: "  ", description: "A body needs a title.") }
        try repo.commit(title: "Collect updates", description: "")
        #expect(try repo.snapshot().workingTree.isEmpty)
        #expect(try git(root, "show", "HEAD:renamed.txt") == "Updated after staging rename")
        #expect(try git(root, "show", "HEAD:new.txt") == "New note")
    }
}

@Test func findsTerminalRepositoryPreferenceAndResolvesSubfolder() throws {
    try withRepository { root in
        let nested = root.appending(path: "nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let state = root.appending(path: "preferences/last-repo.json")
        let preference = RepositoryPreference(file: state)
        try preference.save(try Repository.open(nested).root)
        let expected = try git(root, "rev-parse", "--show-toplevel")
        #expect(preference.load()?.path == expected)
        try "bad json".write(to: state, atomically: true, encoding: .utf8)
        #expect(preference.load() == nil)
    }
}

private func withRepository(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "GitBar tests \(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.name", "GitBar test")
    try git(root, "config", "user.email", "gitbar@example.invalid")
    try commit(root, file: "README.md", contents: "Base\n", message: "Initial commit")
    try body(root)
}

private func commit(_ root: URL, file: String, contents: String, message: String) throws {
    try contents.write(to: root.appending(path: file), atomically: true, encoding: .utf8)
    try git(root, "add", "--", file)
    try git(root, "commit", "-m", message)
}

@discardableResult
private func git(_ root: URL, _ arguments: String...) throws -> String {
    let task = Process()
    let output = Pipe()
    task.executableURL = URL(filePath: "/usr/bin/git")
    task.arguments = ["-C", root.path] + arguments
    task.standardOutput = output
    task.standardError = output
    try task.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    guard task.terminationStatus == 0 else { throw TestGitError(text: text) }
    return text
}

private struct TestGitError: Error { let text: String }

@Test func batchUnstageKeepsWorkingFilesIncludingRenamesAndOddPaths() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        try git(root, "mv", "--", "README.md", "new name.txt")
        let unusual = " :(literal)é.txt"
        try "New file\n".write(to: root.appending(path: unusual), atomically: true, encoding: .utf8)
        let extra = try #require(repo.snapshot().workingTree.first { $0.path == unusual })
        try repo.stage([extra])
        let staged = try repo.snapshot().workingTree
        #expect(staged.count(where: \.isStaged) == 2)
        try repo.unstage(staged)
        #expect(try git(root, "diff", "--cached", "--name-only").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "README.md").path))
        #expect(try String(contentsOf: root.appending(path: "new name.txt"), encoding: .utf8) == "Base\n")
        #expect(try String(contentsOf: root.appending(path: unusual), encoding: .utf8) == "New file\n")
    }
}

@Test func unstageWorksInARepositoryWithoutCommits() throws {
    try withRepository { root in
        let unborn = root.appending(path: "unborn-stage")
        try FileManager.default.createDirectory(at: unborn, withIntermediateDirectories: true)
        try git(unborn, "init", "-b", "first")
        let repo = try Repository.open(unborn)
        let file = unborn.appending(path: "new.txt")
        try "Index contents\n".write(to: file, atomically: true, encoding: .utf8)
        try repo.stageAll()
        try "Edited separately\n".write(to: file, atomically: true, encoding: .utf8)
        let staged = try #require(repo.snapshot().workingTree.first)
        try repo.unstage([staged])
        let untracked = try #require(repo.snapshot().workingTree.first)
        #expect(!untracked.isStaged && untracked.canStage)
        #expect(try String(contentsOf: file, encoding: .utf8) == "Edited separately\n")
    }
}

@Test func stashRestoresIndexAndUntrackedFilesWithoutDroppingTheEntry() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let tracked = root.appending(path: "README.md")
        let untracked = root.appending(path: "local.txt")
        try "Staged contents\n".write(to: tracked, atomically: true, encoding: .utf8)
        try repo.stageAll()
        try "Working copy contents\n".write(to: tracked, atomically: true, encoding: .utf8)
        try "Local note\n".write(to: untracked, atomically: true, encoding: .utf8)
        try repo.stashChanges()
        #expect(try repo.snapshot().workingTree.isEmpty)
        let saved = try #require(repo.stashes().first)
        #expect(saved.reference == "stash@{0}")
        #expect(!saved.message.isEmpty)
        try repo.applyStash(saved)
        #expect(try git(root, "show", ":README.md") == "Staged contents")
        #expect(try String(contentsOf: tracked, encoding: .utf8) == "Working copy contents\n")
        #expect(try String(contentsOf: untracked, encoding: .utf8) == "Local note\n")
        #expect(try repo.stashes().map(\.id) == [saved.id])
    }
}

@Test func githubCommitLookupRequiresATrackingRefForTheMatchingRemote() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let published = try git(root, "rev-parse", "HEAD")
        try git(root, "remote", "add", "origin", "git@github.com:ExampleOrg/primary.git")
        try git(root, "remote", "add", "other", "https://github.com/ExampleOrg/mirror.git")
        try git(root, "remote", "add", "local", "https://github.com.invalid/ExampleOrg/fake.git")
        try git(root, "update-ref", "refs/remotes/local/main", published)
        #expect(try repo.githubCommit(published) == nil)
        try git(root, "update-ref", "refs/remotes/other/main", published)
        #expect(try repo.githubCommit(published)?.repository.name == "mirror")
        try git(root, "update-ref", "refs/remotes/origin/main", published)
        let publishedCommit = try repo.githubCommit(published)
        let lookup = try #require(publishedCommit)
        #expect(lookup.repository.name == "primary")
        #expect(lookup.sha == published)
        try commit(root, file: "private.txt", contents: "Local work\n", message: "Unpublished")
        #expect(try repo.githubCommit(git(root, "rev-parse", "HEAD")) == nil)
    }
}

@Test func poppingAnOlderStashRestoresItsFilesAndKeepsNewerEntries() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let tracked = root.appending(path: "README.md")
        let untracked = root.appending(path: "note.txt")
        try "Staged\n".write(to: tracked, atomically: true, encoding: .utf8)
        try repo.stageAll()
        try "Unstaged\n".write(to: tracked, atomically: true, encoding: .utf8)
        try "Note\n".write(to: untracked, atomically: true, encoding: .utf8)
        try repo.stashChanges()
        let originalList = try repo.stashes()
        let selected = try #require(originalList.first)

        try "New stash\n".write(to: tracked, atomically: true, encoding: .utf8)
        try repo.stashChanges()
        let newList = try repo.stashes()
        let newer = try #require(newList.first)
        #expect(newer.reference == selected.reference)

        try repo.popStash(selected)
        #expect(try git(root, "show", ":README.md") == "Staged")
        #expect(try String(contentsOf: tracked, encoding: .utf8) == "Unstaged\n")
        #expect(try String(contentsOf: untracked, encoding: .utf8) == "Note\n")
        #expect(try repo.stashes().map(\.objectID) == [newer.objectID])
    }
}

@Test func poppingAConflictingStashKeepsTheStashSaved() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        try "Stashed change\n".write(to: root.appending(path: "README.md"), atomically: true, encoding: .utf8)
        try repo.stashChanges()
        let stashList = try repo.stashes()
        let selected = try #require(stashList.first)
        try commit(root, file: "README.md", contents: "Conflicting change\n", message: "Update readme")
        #expect(throws: GitFailure.self) { try repo.popStash(selected) }
        #expect(try repo.stashes().map(\.objectID) == [selected.objectID])
    }
}

@Test func diffsKeepStagedAndUnstagedEditsSeparateAndPreviewUntrackedFiles() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let tracked = root.appending(path: "README.md")
        try "Staged\n".write(to: tracked, atomically: true, encoding: .utf8)
        try repo.stageAll()
        try "Unstaged\n".write(to: tracked, atomically: true, encoding: .utf8)
        try "New file\n".write(to: root.appending(path: ":(literal).txt"), atomically: true, encoding: .utf8)
        let changes = try repo.snapshot().workingTree
        let staged = try #require(changes.first { $0.path == "README.md" })
        let untracked = try #require(changes.first { $0.path == ":(literal).txt" })
        let patches = try repo.diff(for: staged)
        #expect(patches.map(\.title) == ["Staged", "Unstaged"])
        #expect(patches[0].patch.contains("+Staged"))
        #expect(!patches[0].patch.contains("+Unstaged"))
        #expect(patches[1].patch.contains("+Unstaged"))
        #expect(try repo.diff(for: untracked).first?.patch.contains("+New file") == true)
    }
}

@Test func commitDiffForRootCommitFiltersToTheSelectedPath() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let firstID = try git(root, "rev-parse", "HEAD")
        let details = try repo.commitDetails(firstID)
        let file = try #require(details.changedFiles.first)
        try "Later edit\n".write(to: root.appending(path: file.path), atomically: true, encoding: .utf8)
        let diff = try repo.diff(for: file, in: firstID)
        #expect(diff.first?.patch.contains("+Base") == true)
        #expect(diff.first?.patch.contains("Later edit") == false)
    }
}

@Test func fetchUpdatesUpstreamCountsWithoutChangingTheWorkingBranch() throws {
    try withRepository { root in
        let remote = root.appending(path: ".git/remote.git")
        try git(root, "init", "--bare", remote.path)
        try git(root, "remote", "add", "origin", remote.path)
        try git(root, "push", "-u", "origin", "main")
        let other = root.appending(path: ".git/other")
        try git(root, "clone", "-b", "main", remote.path, other.path)
        try git(other, "config", "user.name", "GitBar test")
        try git(other, "config", "user.email", "gitbar@example.invalid")
        try commit(other, file: "remote.txt", contents: "Remote change", message: "Update remote")
        try git(other, "push", "origin", "main")
        try commit(root, file: "local.txt", contents: "Local change", message: "Update locally")
        let repo = try Repository.open(root)
        let tip = try git(root, "rev-parse", "HEAD")
        #expect(try repo.snapshot().upstream?.behind == 0)

        try repo.fetch()
        let snapshot = try repo.snapshot()
        #expect(snapshot.upstream?.name == "origin/main")
        #expect(snapshot.upstream?.ahead == 1)
        #expect(snapshot.upstream?.behind == 1)
        #expect(try git(root, "rev-parse", "HEAD") == tip)
    }
}

@Test func publishPushAndPullUseTheCurrentUpstreamWithoutMergingDivergence() throws {
    try withRepository { root in
        let remote = root.appending(path: ".git/remote.git")
        try git(root, "init", "--bare", remote.path)
        try git(root, "remote", "add", "origin", remote.path)
        let repo = try Repository.open(root)
        try repo.push(branch: "main", publish: true)
        #expect(try repo.snapshot().remoteUpstream == "origin/main")
        let other = root.appending(path: ".git/other")
        try git(root, "clone", "-b", "main", remote.path, other.path)
        try git(other, "config", "user.name", "GitBar test")
        try git(other, "config", "user.email", "gitbar@example.invalid")

        try commit(root, file: "pushed.txt", contents: "Pushed", message: "Push this")
        try repo.push(branch: "main")
        try git(other, "pull", "--ff-only")
        try commit(other, file: "behind.txt", contents: "Fast-forward", message: "Pull this")
        try git(other, "push")
        try repo.pull(branch: "main")
        #expect(try git(root, "rev-parse", "HEAD") == git(other, "rev-parse", "HEAD"))

        try commit(root, file: "local.txt", contents: "Local", message: "Local work")
        try commit(other, file: "remote.txt", contents: "Remote", message: "Remote work")
        try git(other, "push")
        let before = try git(root, "rev-parse", "HEAD")
        #expect(throws: GitFailure.self) { try repo.pull(branch: "main") }
        #expect(throws: GitFailure.self) { try repo.push(branch: "main") }
        #expect(try git(root, "rev-parse", "HEAD") == before)
        #expect(try repo.snapshot().upstream?.behind == 1)
    }
}

@Test func createsAndChecksOutBranchAtTheSelectedCommitWithoutMovingTheOriginal() throws {
    try withRepository { root in
        let repo = try Repository.open(root)
        let base = try git(root, "rev-parse", "HEAD")
        try commit(root, file: "later.txt", contents: "Later", message: "Later")
        let tip = try git(root, "rev-parse", "HEAD")
        try repo.createBranch("feature/preview", at: base)
        #expect(try repo.snapshot().currentBranch == "feature/preview")
        #expect(try git(root, "rev-parse", "HEAD") == base)
        #expect(try git(root, "rev-parse", "main") == tip)
        #expect(throws: GitFailure.self) { try repo.createBranch("main", at: base) }
        #expect(try git(root, "rev-parse", "main") == tip)
    }
}

@Test func worktreeInspectionShowsIndependentChangesAndUpstreamWithoutSwitchingBranches() throws {
    try withRepository { root in
        let parent = root.appending(path: ".git")
        let feature = parent.appending(component: "agent checkout\nwith newline")
        let detached = parent.appending(path: "detached")
        try git(root, "worktree", "add", "-b", "agent/task", feature.path)
        try git(feature, "branch", "--set-upstream-to=main")
        try commit(feature, file: "agent.txt", contents: "Committed\n", message: "Agent work")
        try "Uncommitted agent changes\n".write(to: feature.appending(path: "agent.txt"), atomically: true, encoding: .utf8)
        try git(root, "worktree", "add", "--detach", detached.path, "HEAD")
        try git(root, "worktree", "lock", "--reason", "Testing", detached.path)

        let repo = try Repository.open(root)
        let trees = try repo.worktrees()
        let linked = try #require(trees.first { $0.branch == "agent/task" })
        let other = try #require(trees.first { $0.branch == nil })
        #expect(trees.count == 3)
        #expect(trees.first?.isCurrent == true)
        #expect(linked.path.lastPathComponent == feature.lastPathComponent)
        #expect(linked.upstream?.ahead == 1)
        #expect(linked.upstream?.behind == 0)
        #expect(other.isLocked)
        #expect(!other.head.isEmpty)
        let file = try #require(linked.files?.first)
        #expect(linked.files?.count == 1)
        #expect(try repo.worktreeDiff(for: file, in: linked).first?.patch.contains("+Uncommitted agent changes") == true)
        #expect(try repo.snapshot().currentBranch == "main")
        #expect(try repo.snapshot().workingTree.isEmpty)
    }
}

@Test func missingWorktreeDoesNotHideHealthyCheckouts() throws {
    try withRepository { root in
        let missing = root.appending(path: ".git/missing")
        try git(root, "worktree", "add", "--detach", missing.path, "HEAD")
        try FileManager.default.removeItem(at: missing)

        let trees = try Repository.open(root).worktrees()
        let unavailable = try #require(trees.first { !$0.isCurrent })
        #expect(trees.first(where: \.isCurrent)?.files?.isEmpty == true)
        #expect(unavailable.path.lastPathComponent == "missing")
        #expect(unavailable.files == nil)
        #expect(unavailable.error != nil)
    }
}

@Test func worktreeCleanupRemovesOnlyEligibleCheckoutsAndKeepsTheirBranches() throws {
    try withRepository { root in
        let parent = root.appending(path: ".git")
        let current = parent.appending(path: "current")
        let first = parent.appending(path: "first")
        let second = parent.appending(path: "second")
        let dirty = parent.appending(path: "dirty")
        let ignored = parent.appending(path: "ignored")
        let locked = parent.appending(path: "locked")
        let detached = parent.appending(path: "detached")
        try "*.local\n".write(to: root.appending(path: ".git/info/exclude"), atomically: true, encoding: .utf8)
        for path in [current, first, second, dirty, ignored, locked] {
            try git(root, "worktree", "add", "-b", path.lastPathComponent, path.path)
        }
        try commit(first, file: "keep.txt", contents: "Saved\n", message: "Keep this commit")
        let firstTip = try git(first, "rev-parse", "HEAD")
        try "unsaved".write(to: dirty.appending(path: "changes.txt"), atomically: true, encoding: .utf8)
        try "keep locally".write(to: ignored.appending(path: "secret.local"), atomically: true, encoding: .utf8)
        try git(root, "worktree", "lock", locked.path)
        try git(root, "worktree", "add", "--detach", detached.path, "HEAD")
        try commit(detached, file: "detached.txt", contents: "Only here\n", message: "Detached commit")

        let repo = try Repository.open(current)
        let trees = try repo.worktrees()
        #expect(Set(trees.filter { $0.removalBlocker == nil }.map { $0.path.lastPathComponent }) == ["first", "second"])

        let firstTree = try #require(trees.first { $0.branch == "first" })
        #expect(try repo.removeWorktrees([firstTree]).removedCount == 1)
        #expect(try git(root, "rev-parse", "first") == firstTip)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(FileManager.default.fileExists(atPath: second.path))

        let report = try repo.removeWorktrees(repo.worktrees())
        #expect(report.removedCount == 1)
        #expect(report.failures.count == 6)
        #expect(try git(root, "rev-parse", "second") == git(root, "rev-parse", "main"))
        for path in [root, current, dirty, ignored, locked, detached] {
            #expect(FileManager.default.fileExists(atPath: path.path))
        }
    }
}

@Test func worktreeCleanupRechecksChangesAfterTheUserSelectsIt() throws {
    try withRepository { root in
        let linked = root.appending(path: ".git/race")
        try git(root, "worktree", "add", "-b", "race", linked.path)
        let repo = try Repository.open(root)
        let tree = try #require(repo.worktrees().first { $0.branch == "race" })
        #expect(tree.removalBlocker == nil)
        try commit(linked, file: "new.txt", contents: "New commit\n", message: "Work after selection")
        let report = try repo.removeWorktrees([tree])
        #expect(report.removedCount == 0)
        #expect(report.failures.count == 1)
        #expect(FileManager.default.fileExists(atPath: linked.path))
    }
}

@Test func worktreeCleanupPreservesAnInProgressGitOperationAndCanRemoveSavedDetachedCheckout() throws {
    try withRepository { root in
        let bisect = root.appending(path: ".git/bisect")
        let detached = root.appending(path: ".git/saved")
        try git(root, "worktree", "add", "-b", "bisect", bisect.path)
        try git(root, "worktree", "add", "--detach", detached.path, "HEAD")
        try git(bisect, "bisect", "start")
        let repo = try Repository.open(root)
        let trees = try repo.worktrees()
        let active = try #require(trees.first { $0.branch == "bisect" })
        let saved = try #require(trees.first { $0.branch == nil })
        #expect(active.files?.isEmpty == true)
        #expect(active.removalBlocker == "A Git operation is in progress.")
        #expect(saved.removalBlocker == nil)
        let result = try repo.removeWorktrees([active, saved])
        #expect(result.removedCount == 1)
        #expect(result.failures.count == 1)
        #expect(FileManager.default.fileExists(atPath: bisect.path))
        #expect(!FileManager.default.fileExists(atPath: detached.path))
    }
}
