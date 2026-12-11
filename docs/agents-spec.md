# GitBar live agents

## Objective

Let someone working in GitBar see which local coding chats are actively working on the selected repository. Treat linked worktrees as part of the same repository. Treat idle chats as inactive. Exclude chats waiting for user input when the provider exposes that state.

## Interface

- Add **Agents** to the ellipsis menu next to **Pull Requests**. Open and dismiss it using the existing sidebar pattern.
- Each row shows the chat name and a small steady dot. Use blue for Codex and orange for Claude Code. VoiceOver identifies the provider.
- Use the provider's chat name where available and a short provider-specific fallback for unnamed chats. Keep transcripts, prompts, paths, and actions out of the rows.
- Check on open and refresh every 15 seconds while the sidebar is visible. No checks run for a header badge. Show an empty state when there are no active chats. If a provider is unavailable, indicate that separately so the empty list does not imply its chats are idle.

## Local integrations

- Use `claude agents --json` to discover Claude Code sessions and show sessions whose reported state indicates active work.
- The local Codex desktop installation did not expose the app server control socket. Use held Codex writer locks and local state database metadata to locate chats in the selected repository and its worktrees. Read those chats’ local event logs to verify their turns are unfinished. This fallback depends on the installed Codex version and may still show a turn waiting for approval. Never infer a live turn solely from a recent chat or a saved title.
- Resolve the session's working directory to its Git repository, including subdirectories and linked worktrees. Exclude unrelated repositories and deduplicate by provider and session identity.

## Project structure and style

Keep session discovery and repository matching in `Sources/GitBarCore`, with SwiftUI presentation in `Sources/GitBar`. Follow the existing sidebar selection through `BrowserModel` and `StatusPanelController`. Use Swift's typed, immutable result values at the UI boundary, for example:

```swift
struct AgentSession: Identifiable {
    let id: String
    let provider: AgentProvider
    let name: String
}
```

## Verification

- Run `swift test` with fixtures for active, idle, waiting, and malformed provider records. Cover linked worktrees, unrelated repositories, and one provider missing while the other still works.
- Run `./build-app.sh --verify` to verify the native app build.
- Verify sidebar opening, repository switching, both dot colors, and session removal after a turn ends. Check real sessions for each provider where available and record any unverified case.

## Boundaries

Keep discovery local and read-only. Do not add dependencies, modify provider configuration, launch agent work, or send titles or transcripts over the network. If Codex needs opt-in setup, document it and keep installation outside GitBar's normal operation. Preserve the existing changes to Worktrees and Pull Requests.
