import SwiftUI

struct AgentHookHelp: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Agent hooks")
                    .font(.system(size: 13, weight: .semibold))
                Text("GitBar detects local agents automatically. This version does not install hooks or receive hook events.")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Codex").fontWeight(.semibold)
                    Text("User hooks live in ~/.codex/hooks.json by default. Review and trust a new hook in Codex under Settings → Hooks.")
                    Link("Codex hook setup", destination: URL(string: "https://learn.chatgpt.com/docs/hooks")!)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Claude Code").fontWeight(.semibold)
                    Text("User hooks live in ~/.claude/settings.json. The Claude Code guide shows how to add and test a hook.")
                    Link("Claude Code hook setup", destination: URL(string: "https://code.claude.com/docs/en/hooks-guide")!)
                }
            }
            .font(.system(size: 11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
    }
}
