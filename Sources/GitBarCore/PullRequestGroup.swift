public struct PullRequestGroup: Identifiable, Sendable {
    public struct Row: Identifiable, Sendable {
        public let pull: PullRequest
        public let parentNumber: Int?
        public var id: Int { pull.number }
    }

    public let rows: [Row]
    public var id: Int { rows[0].id }

    public static func group(_ pulls: [PullRequest]) -> [Self] {
        let candidates = Dictionary(grouping: pulls.filter {
            $0.state == "OPEN" && $0.isCrossRepository == false
        }, by: \.headRefName)
        var parentByNumber: [Int: Int] = [:]
        var children: [Int: [PullRequest]] = [:]
        for pull in pulls where pull.state == "OPEN" {
            guard let matches = candidates[pull.baseRefName], matches.count == 1,
                  let parent = matches.first, parent.number != pull.number else { continue }
            parentByNumber[pull.number] = parent.number
            children[parent.number, default: []].append(pull)
        }

        let positions = Dictionary(uniqueKeysWithValues: pulls.enumerated().map { ($1.number, $0) })
        var visited: Set<Int> = []
        var groups: [(position: Int, group: Self)] = []
        for root in pulls where parentByNumber[root.number] == nil {
            var rows: [Row] = []
            var remaining = [root]
            var position = positions[root.number] ?? 0
            while let pull = remaining.popLast(), visited.insert(pull.number).inserted {
                rows.append(Row(pull: pull, parentNumber: parentByNumber[pull.number]))
                position = min(position, positions[pull.number] ?? position)
                remaining.append(contentsOf: (children[pull.number] ?? []).reversed())
            }
            groups.append((position, Self(rows: rows)))
        }
        // Cyclic or inconsistent dependencies have no root. Keep each PR visible.
        for pull in pulls where !visited.contains(pull.number) {
            groups.append((positions[pull.number] ?? 0, Self(rows: [Row(pull: pull, parentNumber: nil)])))
        }
        return groups.sorted { $0.position < $1.position }.map(\.group)
    }
}
