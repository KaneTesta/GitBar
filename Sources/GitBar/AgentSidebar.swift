import GitBarCore
import SwiftUI

struct AgentSidebar: View {
    let activity: BrowserModel.AgentActivity
    let close: () -> Void
    @State private var showingHookHelp = false
    @State private var hoveredCodexChat: AgentSession.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: close) {
                Text("Agents").font(.system(size: 12, weight: .semibold))
                Spacer()
            }
            Divider().opacity(0.55)

            VStack(alignment: .leading, spacing: 0) {
                if showingHookHelp {
                    AgentHookHelp()
                } else {
                    switch activity {
                    case .loaded(let result):
                        if result.sessions.isEmpty {
                            ContentUnavailableView(
                                result.unavailable.count == 2 ? "Agents unavailable" : "No active agents",
                                systemImage: "bolt.horizontal.circle"
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 2) {
                                    ForEach(result.sessions) { session in
                                        if let url = session.codexChatURL {
                                            Link(destination: url) {
                                                sessionLabel(session)
                                                    .background(
                                                        .primary.opacity(hoveredCodexChat == session.id ? 0.10 : 0),
                                                        in: .rect(cornerRadius: 6)
                                                    )
                                            }
                                            .pointerStyle(.link)
                                            .onHover { isHovering in
                                                if isHovering {
                                                    hoveredCodexChat = session.id
                                                } else if hoveredCodexChat == session.id {
                                                    hoveredCodexChat = nil
                                                }
                                            }
                                            .help("Open \(session.name) in Codex")
                                            .accessibilityLabel("Open \(session.name) in Codex")
                                            .accessibilityValue("Active")
                                        } else {
                                            sessionLabel(session)
                                                .help(session.name)
                                                .accessibilityElement(children: .ignore)
                                                .accessibilityLabel(session.name)
                                                .accessibilityValue("\(session.provider.name), active")
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                            }
                        }

                        if !result.unavailable.isEmpty {
                            let providers = result.unavailable.map(\.name).joined(separator: ", ")
                            Divider().opacity(0.55)
                            Label("\(providers) unavailable", systemImage: "info.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(10)
                        }
                    case .unavailable:
                        ContentUnavailableView("Agents unavailable", systemImage: "exclamationmark.circle")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .loading:
                        ProgressView("Loading agents…")
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().opacity(0.55)
            Button {
                showingHookHelp.toggle()
                hoveredCodexChat = nil
            } label: {
                Label(
                    showingHookHelp ? "Back to Agents" : "Hook Setup Help",
                    systemImage: showingHookHelp ? "chevron.left" : "questionmark.circle"
                )
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
    }

    private func sessionLabel(_ session: AgentSession) -> some View {
        HStack(spacing: 8) {
            AgentLiveDot(provider: session.provider)
            Text(session.name)
                .font(.system(size: 12))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

private struct AgentLiveDot: View {
    let provider: AgentProvider

    var body: some View {
        Circle()
            .fill(provider == .codex ? Color.blue : Color.orange)
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }
}
