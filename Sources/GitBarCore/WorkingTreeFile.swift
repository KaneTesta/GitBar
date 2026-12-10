import Foundation

public struct WorkingTreeFile: Identifiable, Sendable {
    private let pathData: Data
    private let previousPathData: Data?
    private let indexCode: UInt8
    private let worktreeCode: UInt8
    public let isConflicted: Bool

    public var id: Data { pathData }
    public var path: String { String(decoding: pathData, as: UTF8.self) }
    public var previousPath: String? { previousPathData.map { String(decoding: $0, as: UTF8.self) } }
    public var isStaged: Bool { indexCode != UInt8(ascii: ".") && !isConflicted }
    var isUntracked: Bool { worktreeCode == UInt8(ascii: "?") }
    public var canStage: Bool { worktreeCode != UInt8(ascii: ".") }
    public var kind: CommitFile.Kind {
        if worktreeCode == UInt8(ascii: "?") { return .added }
        let flag = canStage ? worktreeCode : indexCode
        return CommitFile.Kind(code: Character(UnicodeScalar(flag)))
    }

    private init(path: Data, previousPath: Data? = nil, status: Data, isConflicted: Bool = false) {
        pathData = path
        previousPathData = previousPath
        indexCode = status.first ?? UInt8(ascii: ".")
        worktreeCode = status.last ?? UInt8(ascii: ".")
        self.isConflicted = isConflicted
    }

    var stagingPathspecs: Data {
        pathspecs(includingSource: worktreeCode == UInt8(ascii: "R"))
    }

    var unstagingPathspecs: Data {
        pathspecs(includingSource: indexCode == UInt8(ascii: "R"))
    }

    private func pathspecs(includingSource: Bool) -> Data {
        var paths = pathData
        paths.append(0)
        if includingSource, let previousPathData {
            paths.append(previousPathData)
            paths.append(0)
        }
        return paths
    }

    static func parse(_ status: Data) -> [Self] {
        var records = status.split(separator: 0).makeIterator()
        var changes: [Self] = []
        while let record = records.next() {
            let fieldCount: Int
            switch record.first {
            case UInt8(ascii: "?"):
                changes.append(Self(path: record.dropFirst(2), status: Data(".?".utf8)))
                continue
            case UInt8(ascii: "1"): fieldCount = 9
            case UInt8(ascii: "2"): fieldCount = 10
            case UInt8(ascii: "u"): fieldCount = 11
            default: continue
            }
            let fields = record.split(separator: UInt8(ascii: " "), maxSplits: fieldCount - 1)
            // Porcelain v2 appends a separate source path for rename and copy records.
            let previousPath = fieldCount == 10 ? records.next().map { Data($0) } : nil
            guard fields.count == fieldCount, let path = fields.last else { continue }
            changes.append(Self(path: path, previousPath: previousPath, status: fields[1], isConflicted: fieldCount == 11))
        }
        return changes
    }
}
