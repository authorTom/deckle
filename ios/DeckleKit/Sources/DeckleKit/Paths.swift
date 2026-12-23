import Foundation

/// Library paths: relative to the library's root, "/" between folders, as the
/// web app and server write them. The naming rules mirror `src/fs/library.ts`.
public enum Paths {
    public static func name(_ path: String) -> String {
        path.lastIndex(of: "/").map { String(path[path.index(after: $0)...]) } ?? path
    }

    public static func folder(_ path: String) -> String {
        path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
    }

    public static func join(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : name.isEmpty ? folder : "\(folder)/\(name)"
    }

    public static func isNote(_ path: String) -> Bool { path.lowercased().hasSuffix(".md") }

    /// A note is known by its name without ".md", any other file by all of it.
    public static func title(_ path: String) -> String {
        let n = name(path)
        return isNote(n) ? String(n.dropLast(3)) : n
    }

    /// "report.final.pdf" → ("report.final", ".pdf").
    static func split(_ name: String) -> (stem: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot > name.startIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }

    /// Lower case, without the dot.
    public static func ext(_ path: String) -> String {
        String(split(name(path)).ext.dropFirst()).lowercased()
    }

    /// Every folder above a path, outermost first.
    public static func ancestors(_ path: String) -> [String] {
        let parts = path.split(separator: "/").dropLast()
        return parts.indices.map { parts[...$0].joined(separator: "/") }
    }

    public static func isInside(_ path: String, _ folder: String) -> Bool { path.hasPrefix(folder + "/") }

    /// Moves a path along with the folder it is in.
    static func rebase(_ path: String, from: String, to: String) -> String {
        path == from ? to : isInside(path, from) ? to + path.dropFirst(from.count) : path
    }

    /// A name a person typed, made safe for every file system Deckle runs on.
    public static func clean(_ name: String, or fallback: String) -> String {
        let illegal = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        var s = String(String.UnicodeScalarView(name.unicodeScalars.filter { !illegal.contains($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading dot would hide it from the library.
        while s.hasPrefix(".") { s.removeFirst() }
        // Names are limited to 255 bytes; leave room for a suffix and extension.
        while s.utf8.count > 200 { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? fallback : s
    }

    /// "report.pdf", or "report 1.pdf", "report 2.pdf"… when that is taken.
    static func unique(_ path: String, isFolder: Bool = false, taken: (String) -> Bool) -> String {
        guard taken(path) else { return path }
        let parent = folder(path)
        let (stem, ext) = isFolder ? (name(path), "") : split(name(path))
        var n = 1
        while taken(join(parent, "\(stem) \(n)\(ext)")) { n += 1 }
        return join(parent, "\(stem) \(n)\(ext)")
    }

    // MARK: Attachments

    /// Files added to a note go in an Attachments folder beside it.
    public static func attachments(for note: String) -> String { join(folder(note), "Attachments") }

    public static func attachmentName(_ name: String, now: Date = Date()) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|#[]").union(.controlCharacters)
        let safe = name.components(separatedBy: unsafe).joined(separator: "-")
        return clean(safe, or: "Attachment \(Days.stamp(now).replacingOccurrences(of: ":", with: ""))")
    }

    /// How a note's Markdown points at a file: relative to the note when it can be.
    public static func source(for file: String, from note: String) -> String {
        let here = folder(note)
        let relative = here.isEmpty ? file : isInside(file, here) ? String(file.dropFirst(here.count + 1)) : "/" + file
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "()")
        return relative.addingPercentEncoding(withAllowedCharacters: allowed) ?? relative
    }

    /// The library path an image or link in a note points at, or nil when it is a web address.
    public static func resolve(source: String, from note: String) -> String? {
        let bare = String(source.prefix { $0 != "?" && $0 != "#" })
        let path = bare.removingPercentEncoding ?? bare
        if path.isEmpty || path.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil { return nil }
        var parts = path.hasPrefix("/") ? [] : folder(note).split(separator: "/").map(String.init)
        for part in path.split(separator: "/") where part != "." {
            if part == ".." {
                if parts.isEmpty { return nil }
                parts.removeLast()
            } else {
                parts.append(String(part))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }
}
