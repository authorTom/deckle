import Foundation

/// `[[Note]]` links, resolved as the web app does (`src/lib/wikilinks.ts`).
public enum Wikilinks {
    public struct Link: Equatable, Sendable {
        public let target: String
        public let label: String?
        public let range: Range<String.Index>
    }

    private static let pattern = try! NSRegularExpression(pattern: #"\[\[([^\]|\n]+)(?:\|([^\]\n]+))?\]\]"#)

    public static func links(in text: String) -> [Link] {
        guard text.contains("[[") else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let whole = Range(m.range, in: text), let target = Range(m.range(at: 1), in: text) else { return nil }
            return Link(target: text[target].trimmingCharacters(in: .whitespaces),
                        label: Range(m.range(at: 2), in: text).map { String(text[$0]) },
                        range: whole)
        }
    }

    private static func normal(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }
    private static func bare(_ s: String) -> String { s.lowercased().hasSuffix(".md") ? String(s.dropLast(3)) : s }

    /// The library, arranged for looking up link targets.
    public struct Resolver {
        private var byPath: [String: String] = [:]
        private var byTitle: [String: [String]] = [:]

        public init(paths: [String]) {
            for path in paths {
                let key = normal(bare(path))
                if byPath[key] == nil { byPath[key] = path }
                byTitle[normal(Paths.title(path)), default: []].append(path)
            }
        }

        /// An exact path first, then a title in the linking note's own folder, then any title.
        public func path(for target: String, from note: String? = nil) -> String? {
            let wanted = normal(bare(target))
            if wanted.isEmpty { return nil }
            if let exact = byPath[wanted] { return exact }
            let titled = byTitle[wanted] ?? []
            if let note, !Paths.folder(note).isEmpty,
               let near = titled.first(where: { Paths.folder($0) == Paths.folder(note) }) { return near }
            return titled.first
        }

        /// What to write between the brackets to link to `path`: its title,
        /// unless that would lead somewhere else.
        public func target(for path: String, from note: String?) -> String {
            let title = Paths.title(path)
            return self.path(for: title, from: note) == path ? title : bare(path)
        }
    }
}
