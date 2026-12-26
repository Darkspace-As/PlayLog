import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension SimklSync {
    static func download(_ endpoint: Endpoint, token: String, clientID: String, since: String? = nil) async throws -> Data {
        let query = try request(endpoint: endpoint, token: token, clientID: clientID, since: since)
        do {
            let reply = try await FilmHTTP.send(query, maximum: endpoint.isLibrary ? 8_000_000 : 512_000)
            return try checked(reply, endpoint: endpoint)
        } catch FilmHTTP.Limit.exceeded where endpoint.isLibrary {
            throw SimklFailure.tooLarge
        }
    }

    static func checked(_ reply: FilmHTTP.Reply, endpoint: Endpoint) throws -> Data {
        struct Problem: Decodable { let error: String }
        if endpoint.isLibrary, reply.http.statusCode == 400, reply.data.count <= 65_536,
           let problem = try? JSONDecoder().decode(Problem.self, from: reply.data), problem.error == "max_items" {
            throw SimklFailure.tooLarge
        }
        if reply.http.statusCode == 403 { throw SimklFailure.scope }
        try SyncTransport.validate(reply.http)
        return reply.data
    }

    /// On a documented max_items response, split the affected endpoint
    /// alone. A single failing leaf invalidates the whole pull.
    static func pull(since: String?, activity: SimklActivity,
                     fetch: (Endpoint, String?) async throws -> Data) async throws -> (library: SimklReader.Library, parts: Int) {
        var work: [Endpoint] = [.items]
        var collected = [Category:[SimklReader.Item]]()
        var usedBytes = 0, rows = 0, count = 0
        var split = Set<Category>()
        var seen = Set<Int64>()
        while !work.isEmpty {
            try Task.checkCancellation()
            let next = work.removeFirst()
            let data: Data
            do {
                data = try await fetch(next, since)
                try Task.checkCancellation()
                guard data.count <= 8_000_000 else { throw SimklFailure.tooLarge }
            } catch SimklFailure.tooLarge {
                let children = next.subdivisions
                guard !children.isEmpty else { throw SimklFailure.tooLarge }
                if case .category(let category) = next { split.insert(category) }
                work.insert(contentsOf: children, at: 0)
                continue
            }
            usedBytes += data.count
            guard usedBytes <= 32_000_000 else { throw SimklFailure.tooLarge }
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String:Any],
                  object.allSatisfy({ Category(rawValue: $0.key) != nil && $0.value is [Any] }) else {
                throw SimklFailure.invalid
            }
            let library = try SimklReader.decode(data)
            let groups: [(Category, [SimklReader.Item]?)] = [
                (.movies, library.movies), (.shows, library.shows), (.anime, library.anime)
            ]
            var pageCount = 0
            for (kind, entries) in groups {
                guard let entries else { continue }
                switch next {
                case .state(let requested, let status):
                    guard requested == kind, entries.allSatisfy({ $0.status == status }) else { throw FilmError.conflict }
                case .category(let requested):
                    guard requested == kind else { throw FilmError.conflict }
                case .items: break
                default: throw FilmError.invalid
                }
                for entry in entries {
                    guard (kind == .movies ? entry.show == nil : entry.movie == nil) else { throw FilmError.conflict }
                    let title = kind == .movies ? entry.movie : entry.show
                    if let identity = title?.ids?.simkl, identity > 0, !seen.insert(identity).inserted {
                        throw FilmError.conflict
                    }
                }
                pageCount += entries.count
                rows += entries.count
                guard pageCount <= 20_000, rows <= 80_000 else { throw SimklFailure.tooLarge }
                collected[kind, default: []].append(contentsOf: entries)
            }
            count += 1
        }
        try Task.checkCancellation()
        if count > 1 {
            // {} is the documented empty response for an individual leaf.
            // An oversized parent cannot consistently resolve to no rows.
            guard rows > 0, split.allSatisfy({ collected[$0]?.isEmpty == false }) else {
                throw FilmError.conflict
            }
            guard try await decodeActivity(fetch(.activity, nil)) == activity else { throw FilmError.conflict }
            try Task.checkCancellation()
        }
        return (SimklReader.Library(movies: collected[.movies], shows: collected[.shows], anime: collected[.anime]), count)
    }
}
