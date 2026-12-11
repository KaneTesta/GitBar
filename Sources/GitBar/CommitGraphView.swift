import GitBarCore
import SwiftUI

private let graphRowLeadingInset: CGFloat = 6

struct CommitGraphView: View {
    let snapshot: RepositorySnapshot
    let busy: Bool
    let checkout: (String) -> Void
    let checkoutCommit: (Commit) -> Void
    let inspectCommit: (Commit) -> Void
    let newBranch: (Commit) -> Void
    let selectedCommitID: String?
    let showBranches: () -> Void
    let inspectWorkingTree: () -> Void
    @State private var hasMoreBelow = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let viewportHeight: CGFloat = 280
    private var laneWidth: CGFloat { min(120, max(31, 19 + CGFloat(snapshot.laneCount) * 14)) }
    private var showsPendingChanges: Bool { snapshot.changedFileCount > 0 }
    private let pendingRowHeight: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            if showsPendingChanges {
                Button(action: inspectWorkingTree) {
                    PendingChangesRow(count: snapshot.changedFileCount, laneWidth: laneWidth)
                        .frame(height: pendingRowHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .help("Open staging and commit")
                .accessibilityIdentifier("uncommitted-changes")
            }
            if snapshot.rows.isEmpty {
                Text("No commits yet")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                history
            }
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 14))
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityLabel("Commit graph")
        .accessibilityIdentifier("commit-graph")
    }

    private var history: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(snapshot.rows) { row in
                    CommitRow(
                        row: row, laneCount: snapshot.laneCount, laneWidth: laneWidth,
                        currentBranch: snapshot.currentBranch, busy: busy, checkout: checkout,
                        checkoutCommit: checkoutCommit, inspectCommit: inspectCommit, newBranch: newBranch,
                        selected: selectedCommitID == row.id, showBranches: showBranches
                    )
                }
            }
            .padding(.bottom, 3)
        }
        .scrollIndicators(.hidden)
        .frame(height: viewportHeight - (showsPendingChanges ? pendingRowHeight : 0))
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY + 3 < geometry.contentSize.height
        } action: { _, more in
            hasMoreBelow = more
        }
        .mask(alignment: .top) {
            if hasMoreBelow && !reduceTransparency {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 42)
                }
            } else {
                Color.black
            }
        }
    }
}

private struct PendingChangesRow: View {
    let count: Int
    let laneWidth: CGFloat
    @State private var hovered = false

    private var fileCount: String { "\(count) \(count == 1 ? "file" : "files")" }

    var body: some View {
        HStack(spacing: 1) {
            Circle()
                .strokeBorder(.teal, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1, 2.5]))
                .frame(width: 13, height: 13)
                .padding(.leading, 2.5)
                .frame(width: laneWidth, alignment: .leading)
            Text("Uncommitted changes")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(fileCount)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.teal.opacity(0.13), in: Capsule())
                .padding(.trailing, 10)
        }
        .padding(.leading, graphRowLeadingInset)
        .frame(maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 10)
                    .fill(.teal.opacity(hovered ? 0.14 : 0.075))
                .padding(3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Uncommitted changes, \(fileCount)")
        .onHover { hovered = $0 }
    }
}

private struct CommitRow: View {
    let row: GraphRow
    let laneCount: Int
    let laneWidth: CGFloat
    let currentBranch: String?
    let busy: Bool
    let checkout: (String) -> Void
    let checkoutCommit: (Commit) -> Void
    let inspectCommit: (Commit) -> Void
    let newBranch: (Commit) -> Void
    let selected: Bool
    let showBranches: () -> Void
    @State private var hovered = false

    private var isCurrent: Bool { row.branches.contains { $0.name == currentBranch } }
    private var height: CGFloat { row.branches.isEmpty ? 40 : 62 }

    var body: some View {
        HStack(spacing: 1) {
            LaneDrawing(row: row, laneCount: laneCount, current: isCurrent)
                .frame(width: laneWidth, height: height)
                .contentShape(.rect)
                .gesture(commitClicks)
                .pointerStyle(.link)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if !row.branches.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(row.branches.prefix(2)) { branch in
                            BranchPill(
                                name: branch.name, active: branch.name == currentBranch,
                                tint: LaneDrawing.color(row.node.color)
                            ) { checkout(branch.name) }
                            .disabled(busy || branch.name == currentBranch)
                        }
                        if row.branches.count > 2 {
                            Button("+\(row.branches.count - 2)", action: showBranches)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .buttonStyle(.glass)
                                .controlSize(.mini)
                                .accessibilityLabel("Show all branches")
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text(row.commit.subject.isEmpty ? "Untitled commit" : row.commit.subject)
                        .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.commit.shortID)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, row.branches.isEmpty ? 9 : 2)
                .contentShape(.rect)
                .gesture(commitClicks)
                .pointerStyle(.link)
                .help("\(row.commit.subject) · \(row.commit.relativeDate)\nClick for details. Double-click to check out this revision.")
                .contextMenu {
                    Button("Show Commit Details") { inspectCommit(row.commit) }
                    Button("New Branch Here…") { newBranch(row.commit) }
                        .disabled(busy)
                    Button("Check Out Commit (Detached HEAD)", action: switchToCommit)
                        .disabled(busy)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: Text("Show commit details")) { inspectCommit(row.commit) }
                .accessibilityAction(named: Text("Check out commit in detached HEAD"), switchToCommit)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            .padding(.trailing, 10)
        }
        .padding(.leading, graphRowLeadingInset)
        .frame(height: height)
        .background {
            if selected || isCurrent || hovered {
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.15)
                          : isCurrent ? Color.teal.opacity(0.095) : Color.primary.opacity(0.04))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
            }
        }
        .onHover { hovered = $0 }
    }

    private var commitClicks: some Gesture {
        TapGesture(count: 2).exclusively(before: TapGesture()).onEnded { click in
            switch click {
            case .first: switchToCommit()
            case .second: inspectCommit(row.commit)
            }
        }
    }

    private func switchToCommit() {
        guard !busy else { return }
        checkoutCommit(row.commit)
    }
}

private struct BranchPill: View {
    let name: String
    let active: Bool
    let tint: Color
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    private var isMain: Bool { name == "main" }
    private var badgeTint: Color { active ? .teal : isMain ? .orange : tint }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isMain ? "crown.fill" : active ? "checkmark" : "arrow.triangle.branch")
                    .font(.system(size: isMain ? 10 : 8, weight: .semibold))
                    .foregroundStyle(isMain ? Color.orange : .primary)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isMain && active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 7)
            .frame(minHeight: 22)
            .background(badgeTint.opacity(isEnabled && hovered ? 0.24 : 0.12), in: Capsule())
            .overlay { Capsule().strokeBorder(badgeTint.opacity(0.25), lineWidth: 0.7) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: isMain, vertical: false)
        .pointerStyle(isEnabled ? .link : .default)
        .onHover { hovered = $0 }
        .help(active ? "\(name) (current branch)" : "Check out \(name)")
        .accessibilityLabel(active ? "\(name), current branch" : "Check out \(name)")
        .accessibilityIdentifier("branch-\(name)")
    }
}

private struct LaneDrawing: View {
    let row: GraphRow
    let laneCount: Int
    let current: Bool

    nonisolated static let palette: [Color] = [
        .teal, .indigo, .orange, .blue, .pink, .mint, .purple
    ]

    nonisolated static func color(_ index: Int) -> Color { palette[index % palette.count] }

    var body: some View {
        Canvas { graphics, size in
            let spacing = min(14, (size.width - 18) / CGFloat(max(1, laneCount - 1)))
            func x(_ lane: Int) -> CGFloat { 9 + CGFloat(lane) * spacing }
            let y = size.height / 2
            let node = x(row.node.lane)
            func vertical(_ x: CGFloat, from start: CGFloat, to end: CGFloat, color: Int) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: start))
                path.addLine(to: CGPoint(x: x, y: end))
                graphics.stroke(path, with: .color(Self.color(color).opacity(0.76)), lineWidth: 1.6)
            }
            for track in row.through {
                vertical(x(track.lane), from: 0, to: size.height, color: track.color)
            }
            if row.hasIncoming {
                vertical(node, from: 0, to: y, color: row.node.color)
            }
            for edge in row.outgoing {
                let target = x(edge.to)
                var line = Path()
                line.move(to: CGPoint(x: node, y: y))
                line.addCurve(to: CGPoint(x: target, y: size.height),
                              control1: CGPoint(x: node, y: y + y * 0.58),
                              control2: CGPoint(x: target, y: y + y * 0.42))
                graphics.stroke(line, with: .color(Self.color(edge.color).opacity(0.84)),
                                style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            let tint = Self.color(row.node.color)
            let radius = max(2, min(current ? 4.5 : 3.4, spacing * 0.41))
            if current || !row.branches.isEmpty {
                let halo = radius + 2.2
                graphics.fill(Path(ellipseIn: CGRect(x: node - halo, y: y - halo, width: halo * 2, height: halo * 2)),
                              with: .color(tint.opacity(0.20)))
            }
            graphics.fill(Path(ellipseIn: CGRect(x: node - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                          with: .color(tint))
        }
    }
}
