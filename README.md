# GitBar

GitBar is a native macOS 26 menu bar app for browsing a Git commit graph and switching local branches. The graph scrolls within a 280-point viewport and fades at the bottom when more history is available.

Click the branch icon in the menu bar to open GitBar. Use the folder button to choose a Git repository. Click a branch in the graph to check it out, or use **Branches** to find any local branch. Double-click a commit or its graph dot to check out that revision in detached HEAD. Click a branch label to return to a branch. Git protects conflicting uncommitted edits and reports why it refused a checkout.

When the working tree has changes, a dotted marker above the graph shows how many files are changed.


GitBar reuses the repository saved by Branchline. It reads up to 180 commits from the local branches and detached HEAD, refreshes when the popover opens, and runs no periodic background tasks.

## Build locally

Requires macOS 26, Xcode 26.2 or later, and Git from the Xcode command line tools. The project has no package dependencies. Open `Package.swift` in Xcode to edit the project.

```sh
swift test
./build-app.sh
open ".build/GitBar.app"
```

The script builds and ad-hoc signs a local application bundle. To quit the running menu bar app, open its ellipsis menu and choose **Quit GitBar**.
