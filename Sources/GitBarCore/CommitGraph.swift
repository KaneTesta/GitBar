public struct GraphTrack: Sendable {
    public let lane: Int
    public let color: Int
}

public struct GraphEdge: Sendable {
    public let from: Int
    public let to: Int
    public let color: Int
}

public struct GraphRow: Identifiable, Sendable {
    public let commit: Commit
    public let branches: [Branch]
    public let node: GraphTrack
    public let hasIncoming: Bool
    public let through: [GraphTrack]
    public let outgoing: [GraphEdge]
    public var id: String { commit.id }
}

struct CommitGraph {
    let rows: [GraphRow]
    let width: Int

    private struct Lane {
        let expectedCommit: String
        let color: Int
    }

    init(commits: [Commit], branches: [Branch], currentBranch: String?) {
        let tips = Dictionary(grouping: branches, by: \.tip)
        var lanes: [Lane?] = []
        var rows: [GraphRow] = []
        var maximumWidth = 1
        var nextColor = 0

        for commit in commits {
            let incoming = lanes.firstIndex { $0?.expectedCommit == commit.id }
            let index = incoming ?? Self.emptyLane(in: &lanes)
            let color: Int
            if let previousLane = lanes[index] {
                color = previousLane.color
            } else {
                color = nextColor
                nextColor += 1
            }
            let through = lanes.enumerated().compactMap { laneIndex, lane -> GraphTrack? in
                guard laneIndex != index, let lane else { return nil }
                return GraphTrack(lane: laneIndex, color: lane.color)
            }
            lanes[index] = nil

            var edges: [GraphEdge] = []
            for (offset, parent) in commit.parents.enumerated() {
                let target: Int
                let targetColor: Int
                if let existing = lanes.firstIndex(where: { $0?.expectedCommit == parent }),
                   let lane = lanes[existing] {
                    target = existing
                    targetColor = lane.color
                } else {
                    target = offset == 0 ? index : Self.emptyLane(in: &lanes)
                    targetColor = offset == 0 ? color : nextColor
                    if offset != 0 { nextColor += 1 }
                    lanes[target] = Lane(expectedCommit: parent, color: targetColor)
                }
                edges.append(GraphEdge(from: index, to: target, color: targetColor))
            }

            maximumWidth = max(maximumWidth, lanes.count)
            while let last = lanes.last, last == nil { lanes.removeLast() }
            let labels = tips[commit.id] ?? []
            let current = labels.filter { $0.name == currentBranch }
            let main = labels.filter { $0.name == "main" && $0.name != currentBranch }
            let others = labels.filter { $0.name != currentBranch && $0.name != "main" }
            rows.append(GraphRow(
                commit: commit, branches: current + main + others, node: GraphTrack(lane: index, color: color),
                hasIncoming: incoming != nil, through: through, outgoing: edges
            ))
        }
        self.rows = rows
        self.width = maximumWidth
    }

    private static func emptyLane(in lanes: inout [Lane?]) -> Int {
        if let free = lanes.firstIndex(where: { $0 == nil }) { return free }
        lanes.append(nil)
        return lanes.count - 1
    }
}
