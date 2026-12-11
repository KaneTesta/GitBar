# GitBar

GitBar is a native macOS 26 menu bar app for browsing a Git commit graph and switching local branches. The graph scrolls within a 280-point viewport and fades at the bottom when more history is available.

Click the branch icon in the menu bar to open GitBar. Click the repository name to switch between saved repositories or open a local folder. Click a branch in the graph to check it out, or use **Branches** to find any local branch. Click a commit to expand its author, message, and changed files in the right sidebar. Use its close button to collapse the view. Double-click a commit or its graph dot to check out that revision in detached HEAD. Click a branch label to return to a branch. Git protects conflicting uncommitted edits and reports why it refused a checkout.

When the working tree has changes, the dotted row above the graph shows the file count. Click it to stage files with **+** or unstage them with **−**. Cmd-click file rows to select several and use the toolbar controls. **Stage All** stages every changed file. **Commit** records the staged changes with your title and optional description. **Stash** saves staged, unstaged, and untracked changes. In **Stashes** in the ellipsis menu, choose **Apply** to restore changes and keep the stash, or **Pop** to remove it after a successful restore.


GitBar remembers the repositories you open and restores the last selection on launch. It also imports the repository saved by Branchline. It reads up to 180 commits from the local branches and detached HEAD, refreshes when the popover opens, and runs no periodic background tasks.

## Review and sync changes

Click a file in the commit or working-tree sidebar to open its diff in a floating window. Use Escape to close it. For a file with both staged and unstaged changes, switch between the two in the window header. Right-click a commit and choose **New Branch Here…** to create and check out a branch at that commit.

Use **Fetch** in the ellipsis menu to update the current branch’s ahead/behind counts. **Push** sends the branch to its configured upstream, and **Publish Branch** sets up tracking on origin. **Pull** only fast-forwards. If both sides have new commits, GitBar leaves your branch in place.

**Pull Requests** in the ellipsis menu groups open GitHub PRs when one targets the head branch of another PR in the list. Each stack starts with its base PR and labels the parent of each dependent PR. Turn on **Show merged** to include recently merged PRs. Each row shows the reported check status and flags known review or merge blockers. Use the refresh button to update the list and checks, or click a PR to see the details and logs in GitHub. The list uses your GitHub CLI sign-in.

**Worktrees** in the ellipsis menu discovers the current checkout and linked worktrees. Each row shows the branch or detached commit, changed-file count, and ahead/behind counts when tracking is available. Expand a row to see its path and open a changed file’s diff without switching branches or leaving your current checkout. Use the refresh button after making changes elsewhere.

Expand a worktree and choose **Remove…** to clean it up individually. **Clean Up All…** removes every eligible linked worktree in the selected repository after one confirmation. Cleanup keeps branches and skips the primary and current checkouts, locked worktrees, worktrees with modified tracked files, untracked files, or ignored files, and worktrees with ongoing Git operations or detached commits without a saved reference.

## Live agents

Choose **Agents** in the ellipsis menu to see active local chats for the repository, including its linked worktrees. Each row shows a chat name and a pulsing dot, blue for Codex or orange for Claude Code. Reduce Motion keeps the dot steady. When agents are active, a button next to the ellipsis shows a dot and chat count for each provider. Click it to open the same sidebar. Counts refresh while the popover is open. Click a Codex chat name to open that chat in the desktop app. Use **Hook Setup Help** at the bottom of the sidebar to find the provider setup guides.

The Claude integration uses the local `claude agents --json` command. GitBar looks for the Claude Code CLI on your path, in standard install locations, and in Claude Desktop’s bundled Code installation. The Codex integration reads local chat metadata, writer locks, and turn events. It depends on Codex’s on-disk format and can show a turn as active while it waits for a response that the local log doesn't report. Remote chats and general Claude chats are outside the scope of this view. GitBar does not install agent hooks or send session data over the network.

## Clone from GitHub

Open the repository dropdown and choose **Clone from GitHub**. Sign in with `gh auth login --hostname github.com` to browse repositories your account can access. You can also enter `owner/repository` or paste a GitHub URL, including a public repo without signing in. Select a result and choose the parent folder for the checkout. GitBar opens the cloned repository and remembers it in the dropdown.

## GitHub avatars

GitBar looks up the author of a selected commit when that commit is reachable from a local tracking branch for a `github.com` remote. Public repositories work without signing in. For private repositories, install the GitHub CLI and sign in using `gh auth login --hostname github.com` with an account that can read the repository.

GitBar uses the CLI's existing credentials and sends the remote repository name and commit hash for the lookup. Local author email addresses, file paths, and commit messages stay out of the request. GitBar caches avatar images on disk for up to 24 hours, including across app restarts. The sidebar uses initials when an avatar is unavailable.

## Build locally

Requires macOS 26, Xcode 26.2 or later, and Git from the Xcode command line tools. The project has no package dependencies. Open `Package.swift` in Xcode to edit the project.

```sh
swift test
./build-app.sh
open ".build/GitBar.app"
```

For a test build, use `./build-app.sh --verify`. It builds, checks the signature, and removes the temporary app on exit, including after a failed check. To run a UI check before cleanup, append its command. The script passes the temporary app path as the command's last argument.

The script builds and signs a local application bundle. It uses ad-hoc signing by default. If macOS keeps asking for folder access after rebuilds, sign successive builds with the same Apple Development or Developer ID Application identity.

```sh
security find-identity -v -p codesigning
GITBAR_SIGN_IDENTITY="<your signing identity>" ./build-app.sh
```

macOS manages folder access approval. You may need to approve access once when switching from an ad-hoc build to a certificate-signed build.

To quit GitBar, open its ellipsis menu and choose **Quit GitBar**.
