# GitBar hook setup

## Objective

Let someone connect local Codex or Claude Code to GitBar from the Agents sidebar. Preserve the existing detection for anyone who skips setup. Use hook events to improve live status when they are available, including when an agent is waiting for approval.

## Onboarding

1. Choose **Set Up Hooks…** at the bottom of Agents. Show separate rows for Codex and Claude Code so either provider can be connected independently.
2. On **Install**, show the destination settings file and what the GitBar helper will receive. After confirmation, add only GitBar-owned entries and leave other hooks and settings in place. Running setup again must repair missing entries without adding duplicates.
3. For Codex, direct the user to **Settings → Hooks** to review and trust the new commands. For Claude Code, explain workspace trust if it is blocking hooks. Show **Waiting for first event** until GitBar actually receives one.
4. Ask the user to start a turn in the selected repo. Show **Connected** once GitBar has received a valid event from that provider. **Disconnect** removes only the provider's GitBar entries and clears the related local status.

## Behavior

- Register the smallest set of provider events needed to show working, waiting, and stopped. Include interruption and session-end events where the installed provider supports them.
- Pass only provider, session ID, working directory, event, and time from the helper to GitBar. The helper discards prompts, tool inputs, and transcripts. Keep transport local and restrict access to the current user.
- Keep the helper quick and advisory. If GitBar is unavailable, the hook must let the agent continue without waiting for the app or changing an agent decision.
- Match hook sessions to the same repository and linked worktrees as the existing discovery. Combine hook data and discovery using provider and session identity so a chat counts once. Ignore stale hook state and fall back to discovery where appropriate.
- Display a useful error for invalid, inaccessible, or managed settings without overwriting them. If Codex requires trust or Claude requires workspace trust, leave that decision to the provider.

## Project structure and style

Keep configuration parsing, ownership and merging rules, event types, and repository matching in `Sources/GitBarCore`. Keep install, trust, verification, and disconnect controls in SwiftUI under `Sources/GitBar`. Package the local helper with GitBar and keep its installed path stable across updates. Use typed status at the UI boundary, for example:

```swift
enum HookConnectionState {
    case notInstalled
    case waitingForEvent
    case connected
    case unavailable
}
```

## Boundaries

Always preview which provider settings will change and require its existing trust flow. Do not automatically install on first launch, modify project or managed policy, bypass trust, or send anything over the network. The initial scope is the local desktop installation and default user-level configs, including the documented provider config directory override when available.

## Verification

- Run `swift test` with temporary provider configs and fake events. Cover missing, existing, malformed, and read-only configs, repeated install, provider-specific disconnect, dropping sensitive fields, and duplicate or out-of-order events.
- Run `./build-app.sh --verify` to verify the signed app and bundled helper.
- On macOS, test each provider with a real approved local hook. Check that the count rises when a turn starts, updates when it pauses or ends, and never double-counts the existing discovery. Verify that closing GitBar does not block a turn.
