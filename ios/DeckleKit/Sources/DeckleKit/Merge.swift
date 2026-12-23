import Foundation

/// Combining a change made here with one made elsewhere.
public enum Merge {
    // MARK: JSON records

    /// Three-way merge for tasks, bookmarks and the review queue. The same rules
    /// as `src/lib/merge3.ts`, tested against the same cases; change them
    /// together. `nil` stands for "not there".
    public static func json(base: JSONValue?, mine: JSONValue?, theirs: JSONValue?) -> JSONValue? {
        if mine == theirs || base == theirs { return mine }
        if base == mine { return theirs }
        // Changed on one side, removed on the other: keep the change.
        guard let mine else { return theirs }
        guard let theirs else { return mine }

        if case .array(let m) = mine, case .array(let t) = theirs {
            let b = base?.array ?? []
            if [b, m, t].allSatisfy(areRecords) { return .array(records(b, m, t)) }
            if [b, m, t].allSatisfy(areScalars) { return .array(scalars(b, m, t)) }
            return mine
        }
        if case .object(let m) = mine, case .object(let t) = theirs {
            let b = base?.object ?? [:]
            var out: [String: JSONValue] = [:]
            for key in Set(t.keys).union(m.keys) {
                out[key] = json(base: b[key], mine: m[key], theirs: t[key])
            }
            return .object(out)
        }
        return mine
    }

    private static func areRecords(_ list: [JSONValue]) -> Bool {
        list.allSatisfy { $0["id"]?.string != nil }
    }

    private static func areScalars(_ list: [JSONValue]) -> Bool {
        list.allSatisfy { $0.array == nil && $0.object == nil }
    }

    private static func records(_ base: [JSONValue], _ mine: [JSONValue], _ theirs: [JSONValue]) -> [JSONValue] {
        func index(_ list: [JSONValue]) -> [String: JSONValue] {
            Dictionary(list.map { ($0["id"]!.string!, $0) }, uniquingKeysWith: { _, last in last })
        }
        let b = index(base), m = index(mine), t = index(theirs)
        var seen = Set<String>()
        // Their order, then whatever is only here.
        return (theirs + mine).compactMap { item in
            let id = item["id"]!.string!
            guard seen.insert(id).inserted else { return nil }
            return json(base: b[id], mine: m[id], theirs: t[id])
        }
    }

    private static func scalars(_ base: [JSONValue], _ mine: [JSONValue], _ theirs: [JSONValue]) -> [JSONValue] {
        let removed = base.filter { !mine.contains($0) }
        let added = mine.filter { !base.contains($0) && !theirs.contains($0) }
        return theirs.filter { !removed.contains($0) } + added
    }

    // MARK: Note text

    /// Merge two edits of the same note line by line, or `nil` when they changed
    /// the same lines and a person has to choose. Lines added in the same place
    /// on both sides are both kept.
    public static func text(base: String, mine: String, theirs: String) -> String? {
        if mine == theirs || base == theirs { return mine }
        if base == mine { return theirs }
        let b = lines(base), m = lines(mine), t = lines(theirs)
        let inMine = matches(from: b, to: m), inTheirs = matches(from: b, to: t)

        var out: [String] = []
        var i = 0, j = 0, k = 0
        while i < b.count || j < m.count || k < t.count {
            if i < b.count, inMine[i] == j, inTheirs[i] == k {
                out.append(b[i])
                i += 1; j += 1; k += 1
                continue
            }
            // The next line both sides kept ends the changed stretch.
            let next = (i..<b.count).first { inMine[$0] != nil && inTheirs[$0] != nil } ?? b.count
            let endMine = next < b.count ? inMine[next]! : m.count
            let endTheirs = next < b.count ? inTheirs[next]! : t.count
            let was = Array(b[i..<next]), here = Array(m[j..<endMine]), there = Array(t[k..<endTheirs])
            if here == there || there == was { out += here }
            else if here == was { out += there }
            else if was.isEmpty { out += there + here }
            else { return nil }
            i = next; j = endMine; k = endTheirs
        }
        return out.joined(separator: "\n")
    }

    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// For each line of `from`, where it ended up in `to`, if it is still there.
    static func matches(from: [String], to: [String]) -> [Int?] {
        let difference = to.difference(from: from)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var out = [Int?](repeating: nil, count: from.count)
        var target = 0
        for i in from.indices where !removed.contains(i) {
            while inserted.contains(target) { target += 1 }
            out[i] = target
            target += 1
        }
        return out
    }
}

/// One line of a before-and-after comparison.
public struct DiffLine: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case same, added, removed }
    public let id: Int
    public let kind: Kind
    public let text: String

    public static func compare(_ before: String, _ after: String) -> [DiffLine] {
        let a = Merge.lines(before), b = Merge.lines(after)
        let kept = Merge.matches(from: a, to: b)
        var out: [DiffLine] = []
        func add(_ kind: Kind, _ text: String) { out.append(DiffLine(id: out.count, kind: kind, text: text)) }
        var j = 0
        for (i, line) in a.enumerated() {
            guard let target = kept[i] else { add(.removed, line); continue }
            while j < target { add(.added, b[j]); j += 1 }
            add(.same, line)
            j += 1
        }
        while j < b.count { add(.added, b[j]); j += 1 }
        return out
    }
}
