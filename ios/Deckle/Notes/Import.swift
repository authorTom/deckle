import Compression
import Foundation
import DeckleKit

/// Reads what the person picked: files as they are, folders with everything in
/// them, and ZIPs unpacked. Hidden files stay behind.
enum Import {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func read(_ urls: [URL], unpacking: Bool = true) throws -> [ImportFile] {
        try urls.flatMap { url -> [ImportFile] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return try folder(url) }
            let data = try Data(contentsOf: url)
            if unpacking, url.pathExtension.lowercased() == "zip" { return try unzip(data) }
            return [ImportFile(path: url.lastPathComponent, data: data)]
        }
    }

    private static func folder(_ url: URL) throws -> [ImportFile] {
        let root = url.resolvingSymlinksInPath().path + "/"
        let found = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        var files: [ImportFile] = []
        while let file = found?.nextObject() as? URL {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let path = file.resolvingSymlinksInPath().path
            guard path.hasPrefix(root) else { continue }
            files.append(ImportFile(path: url.lastPathComponent + "/" + path.dropFirst(root.count), data: try Data(contentsOf: file)))
        }
        return files
    }

    // MARK: ZIP

    /// More than this unpacked is a mistake, or a trick.
    private static let limit = 500_000_000

    static func unzip(_ zip: Data) throws -> [ImportFile] {
        let bytes = [UInt8](zip)
        let broken = Failure(errorDescription: "That ZIP couldn't be read.")
        func number(_ at: Int, _ count: Int) throws -> Int {
            guard at >= 0, at + count <= bytes.count else { throw broken }
            return (0..<count).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
        }
        // The directory is found from its marker near the end of the file.
        guard bytes.count >= 22,
              let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1)
                .first(where: { bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B && bytes[$0 + 2] == 5 && bytes[$0 + 3] == 6 })
        else { throw broken }

        var files: [ImportFile] = []
        var total = 0
        var at = try number(end + 16, 4)
        for _ in 0..<(try number(end + 10, 2)) {
            guard try number(at, 4) == 0x0201_4B50 else { throw broken }
            let flags = try number(at + 8, 2), method = try number(at + 10, 2)
            let packed = try number(at + 20, 4), size = try number(at + 24, 4)
            let nameLength = try number(at + 28, 2), extra = try number(at + 30, 2), comment = try number(at + 32, 2)
            let header = try number(at + 42, 4)
            guard at + 46 + nameLength <= bytes.count else { throw broken }
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            at += 46 + nameLength + extra + comment

            let parts = name.split(separator: "/")
            if name.hasSuffix("/") || parts.isEmpty || parts.contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }) { continue }
            if flags & 1 != 0 { throw Failure(errorDescription: "That ZIP has a password on it. Unpack it first, then import the folder.") }
            total += size
            if total > limit { throw Failure(errorDescription: "That ZIP is too big to import here. Try the web app.") }

            let start = header + 30 + (try number(header + 26, 2)) + (try number(header + 28, 2))
            guard start + packed <= bytes.count else { throw broken }
            let body = Array(bytes[start..<(start + packed)])
            let data: Data
            switch method {
            case 0: data = Data(body)
            case 8:
                var out = [UInt8](repeating: 0, count: max(size, 1))
                let written = compression_decode_buffer(&out, out.count, body, body.count, nil, COMPRESSION_ZLIB)
                guard written == size else { throw broken }
                data = Data(out.prefix(size))
            default: throw broken
            }
            files.append(ImportFile(path: name, data: data))
        }
        return files
    }
}
