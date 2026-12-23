import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A Deckle server's library, as the web app sees it (`/api/library`).
public protocol LibraryRemote: Sendable {
    func info() async throws -> ServerInfo
    func tree(_ path: String) async throws -> [RemoteNode]
    func list(_ path: String) async throws -> [RemoteFile]
    func stat(_ path: String) async throws -> RemoteStat?
    func read(_ path: String) async throws -> (data: Data, modified: Int64)?
    /// Writes only if the file still has the modification time `expecting`
    /// (0: only if it doesn't exist). `nil` writes whatever is there.
    func write(_ path: String, _ data: Data, expecting: Int64?) async throws -> Int64
    func makeFolder(_ path: String) async throws
    func move(_ from: String, to: String) async throws
    func remove(_ path: String, recursive: Bool) async throws
}

public enum RemoteError: Error, Equatable {
    /// No answer: no network, or the server is down. Everything waits and is tried again.
    case offline(String)
    case needsPassword
    case wrongPassword
    case tooManyAttempts
    case notFound
    /// Something is already there.
    case exists
    /// A conditional write found a different version.
    case changed
    case tooLarge
    case notDeckle
    /// The server has no library to share (DECKLE_SERVER_LIBRARY is off).
    case noLibrary
    case server(Int, String)

    /// Whether trying later could help, as opposed to the server refusing this particular thing.
    var isTemporary: Bool {
        switch self {
        case .offline, .needsPassword, .wrongPassword, .tooManyAttempts, .notDeckle, .noLibrary: return true
        case .server(let status, _): return status >= 500 || status == 403 || status == 408 || status == 429
        default: return false
        }
    }
}

extension RemoteError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .offline(let why): return why
        case .needsPassword: return "This server needs its password again."
        case .wrongPassword: return "That password isn't right."
        case .tooManyAttempts: return "Too many attempts. Try again in a few minutes."
        case .notFound: return "It's no longer on the server."
        case .exists: return "Something with that name is already there."
        case .changed: return "It changed on the server."
        case .tooLarge: return "It's larger than the server accepts."
        case .notDeckle: return "There's no Deckle server at that address."
        case .noLibrary: return "This Deckle server doesn't share a library. Set DECKLE_SERVER_LIBRARY=true on it."
        case .server(_, let message): return message
        }
    }
}

public struct ServerInfo: Decodable, Sendable {
    public let enabled: Bool
    public let name: String
    public let authRequired: Bool
    public let authenticated: Bool
    public let projectsDir: String?
}

public struct RemoteNode: Decodable, Sendable {
    let kind: String
    let id: String
    let updatedAt: Int64?
    let size: Int?
    let children: [RemoteNode]?
}

public struct RemoteFile: Decodable, Sendable {
    let name: String
    let kind: String
    let lastModified: Int64?
}

public struct RemoteStat: Decodable, Sendable {
    let kind: String
    let lastModified: Int64?
}

public final class DeckleServer: LibraryRemote, @unchecked Sendable {
    public let address: URL
    private let session: URLSession
    private let client: String
    private let password: String?
    private let lock = NSLock()
    private var cookie: String?

    /// - Parameter client: names this device, so the server can tell the
    ///   person's other open apps about a write without telling this one.
    public init(address: URL, password: String?, client: String = "ios-\(UUID().uuidString)") {
        self.address = address
        self.password = password
        self.client = client
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        // The session cookie is handled here, so nothing is left to how the
        // system treats a SameSite cookie outside a browser.
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: config)
    }

    /// What a person types, as an address: "notes.local:8080" works, and
    /// anything after the host is kept in case Deckle sits in a subfolder.
    public static func address(from typed: String) -> URL? {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty || s.contains(where: \.isWhitespace) { return nil }
        if s.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) == nil {
            let host = s.prefix { $0 != ":" && $0 != "/" }
            // A bare name, an IP address or a .local name is a machine at home,
            // which rarely has a certificate. Anything else should be HTTPS.
            let isHome = !host.contains(".") || host.hasSuffix(".local") || host.allSatisfy { $0.isNumber || $0 == "." }
            s = (isHome ? "http://" : "https://") + s
        }
        guard let url = URL(string: s), ["http", "https"].contains(url.scheme ?? ""), url.host?.isEmpty == false else { return nil }
        return url
    }

    // MARK: Requests

    private func url(_ endpoint: String, _ query: [(String, String)]) -> URL {
        // URLComponents leaves "+" and "&"-adjacent characters alone in a query; the server decodes "+" as a space.
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~/")
        let q = query.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }.joined(separator: "&")
        return URL(string: address.absoluteString + endpoint + (q.isEmpty ? "" : "?\(q)"))!
    }

    private func request(_ method: String, _ endpoint: String, _ query: [(String, String)]) -> URLRequest {
        var r = URLRequest(url: url(endpoint, query))
        r.httpMethod = method
        r.setValue("1", forHTTPHeaderField: "X-Deckle-App")
        r.setValue(client, forHTTPHeaderField: "X-Deckle-Client")
        if let cookie = lock.withLock({ cookie }) { r.setValue(cookie, forHTTPHeaderField: "Cookie") }
        return r
    }

    private func transfer(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: r)
            guard let http = response as? HTTPURLResponse else { throw RemoteError.notDeckle }
            return (data, http)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw RemoteError.offline(Self.explain(error))
        }
    }

    private static func explain(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed: return "You're offline."
        case .cannotFindHost, .dnsLookupFailed: return "Can't find that server. Check the address, or your VPN."
        case .timedOut: return "The server didn't answer in time."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return "A secure connection couldn't be made. Check the server's certificate."
        default: return "Can't reach the server."
        }
    }

    private func send(_ method: String, _ endpoint: String, _ query: [(String, String)] = [], body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        func attempt() async throws -> (Data, HTTPURLResponse) {
            var r = request(method, endpoint, query)
            if let body {
                r.httpBody = body
                r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                // A large file on a slow connection is not a stalled one.
                r.timeoutInterval = 20 + Double(body.count) / 50_000
            }
            return try await transfer(r)
        }
        var (data, http) = try await attempt()
        // Sessions end when they expire or the server restarts. Sign in again and carry on.
        if http.statusCode == 401 {
            try await signIn()
            (data, http) = try await attempt()
        }
        try Self.check(data, http)
        return (data, http)
    }

    private static func check(_ data: Data, _ http: HTTPURLResponse) throws {
        switch http.statusCode {
        case 200..<300: return
        case 401: throw RemoteError.needsPassword
        case 404: throw RemoteError.notFound
        case 409: throw RemoteError.exists
        case 412: throw RemoteError.changed
        case 413: throw RemoteError.tooLarge
        case let status:
            let message = JSONValue.parse(data)?["error"]?.string ?? "The server had a problem (\(status))."
            throw RemoteError.server(status, message)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw RemoteError.notDeckle }
    }

    // MARK: Signing in

    public func signIn() async throws {
        guard let password else { throw RemoteError.needsPassword }
        var r = request("POST", "/api/server-library/login", [])
        r.httpBody = JSONValue.object(["password": .string(password)]).data()
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (_, http) = try await transfer(r)
        switch http.statusCode {
        case 200:
            if let set = http.value(forHTTPHeaderField: "Set-Cookie"), let pair = set.split(separator: ";").first {
                lock.withLock { cookie = String(pair) }
            }
        case 401: throw RemoteError.wrongPassword
        case 429: throw RemoteError.tooManyAttempts
        default: throw RemoteError.notDeckle
        }
    }

    public func signOut() async {
        _ = try? await transfer(request("POST", "/api/server-library/logout", []))
        lock.withLock { cookie = nil }
    }

    /// Checks the address and password, and says what is there.
    public func info() async throws -> ServerInfo {
        func ask() async throws -> ServerInfo {
            let (data, http) = try await transfer(request("GET", "/api/server-library", []))
            guard http.statusCode == 200 else {
                throw http.statusCode >= 500 ? RemoteError.server(http.statusCode, "The server had a problem (\(http.statusCode)).") : .notDeckle
            }
            return try decode(ServerInfo.self, data)
        }
        let info = try await ask()
        guard info.enabled else { throw RemoteError.noLibrary }
        if info.authenticated { return info }
        try await signIn()
        return try await ask()
    }

    // MARK: Library

    private struct Tree: Decodable { let tree: [RemoteNode] }
    private struct Listing: Decodable { let entries: [RemoteFile] }
    private struct Written: Decodable { let lastModified: Int64 }

    public func tree(_ path: String) async throws -> [RemoteNode] {
        try decode(Tree.self, await send("GET", "/api/library/tree", [("path", path)]).0).tree
    }

    public func list(_ path: String) async throws -> [RemoteFile] {
        do { return try decode(Listing.self, await send("GET", "/api/library/list", [("path", path)]).0).entries }
        catch RemoteError.notFound { return [] }
    }

    public func stat(_ path: String) async throws -> RemoteStat? {
        do { return try decode(RemoteStat.self, await send("GET", "/api/library/stat", [("path", path)]).0) }
        catch RemoteError.notFound { return nil }
    }

    public func read(_ path: String) async throws -> (data: Data, modified: Int64)? {
        do {
            let (data, http) = try await send("GET", "/api/library/file", [("path", path)])
            guard let modified = http.value(forHTTPHeaderField: "X-Last-Modified").flatMap(Int64.init) else { throw RemoteError.notDeckle }
            return (data, modified)
        } catch RemoteError.notFound { return nil }
    }

    public func write(_ path: String, _ data: Data, expecting: Int64?) async throws -> Int64 {
        var query = [("path", path)]
        if let expecting {
            // Servers before 4.2 ignore the condition, so look first as well.
            guard (try await stat(path)?.lastModified ?? 0) == expecting else { throw RemoteError.changed }
            query.append(("ifLastModified", String(expecting)))
        }
        return try decode(Written.self, await send("PUT", "/api/library/file", query, body: data).0).lastModified
    }

    public func makeFolder(_ path: String) async throws {
        _ = try await send("POST", "/api/library/dir", [("path", path)])
    }

    public func move(_ from: String, to: String) async throws {
        _ = try await send("POST", "/api/library/move", [("path", from), ("to", to)])
    }

    public func remove(_ path: String, recursive: Bool) async throws {
        do { _ = try await send("DELETE", "/api/library/entry", [("path", path)] + (recursive ? [("recursive", "1")] : [])) }
        catch RemoteError.notFound {}
    }

    #if canImport(Darwin)
    /// Follows the server's live stream, calling `onChange` whenever an agent or
    /// another device changes the library. Returns when the stream ends.
    public func follow(_ onChange: @escaping @Sendable () async -> Void) async throws {
        var r = request("GET", "/api/library/events", [])
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        // The server sends a heartbeat every 25 seconds.
        r.timeoutInterval = 90
        let (bytes, response) = try await session.bytes(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RemoteError.offline("No live updates.") }
        for try await line in bytes.lines where line.hasPrefix("event: ") { await onChange() }
    }
    #endif
}
