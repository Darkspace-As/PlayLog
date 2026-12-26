#if CHECK_HOST_BACKUP
import Foundation
import BookLogCore
import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Exercise the production synchronizer with no network or personal credentials.
/// Check every request, including the first one made by the restored database.
private actor FixtureDAV: DAVTransport {
    private let fixture: Data
    private let tag: String
    private let header: String
    private var remaining = [false, true, false, false, true]

    init(fixture: Data, tag: String, user: String, password: String) {
        self.fixture = fixture
        self.tag = tag
        self.header = "Basic " + Data((user + ":" + password).utf8).base64EncodedString()
    }

    func send(_ request: URLRequest) throws -> DAVResponse {
        guard request.url?.absoluteString == "https://example.invalid/synthetic/test.red",
              request.httpMethod == "GET",
              request.value(forHTTPHeaderField: "Authorization") == header,
              let conditional = remaining.first,
              request.value(forHTTPHeaderField: "If-None-Match") == (conditional ? tag : nil)
        else { throw Failure.wrongRecord }
        remaining.removeFirst()
        return DAVResponse(status: conditional ? 304 : 200, etag: tag, data: conditional ? Data() : fixture)
    }

    var finished: Bool { remaining.isEmpty }
}

enum Incremental {
    static func run(dir: URL, fixture: Data) async throws {
        let profile = UUID(), alias = profile.uuidString, connection = UUID()
        let password = UUID().uuidString, tag = "\"\(UUID().uuidString)\""
        let client = FixtureDAV(fixture: fixture, tag: tag, user: alias, password: password)
        let credentials = try DAVCredentials(username: alias, password: password)
        let endpoint = try WebDAVReadOnly(root: URL(string: "https://example.invalid/synthetic/")!)
        let db = try ReedenStore(path: dir.appendingPathComponent("sync-books.sqlite").path)
        let films = try FilmStore(url: dir.appendingPathComponent("sync-film.sqlite"))
        let item = try CatalogItem(source: .tmdbMovie, externalID: "42", title: "Synthetic Novel", kind: .movie)
        let movie = try await films.save(item: item, status: .planned, profile: profile)
        let history = Data(#"[{"id":42,"type":"movie","movie":{"ids":{"trakt":1,"tmdb":42}}}]"#.utf8)
        let sync = BackupSynchronizer(store: db, transport: client)
        func read(_ service: BackupSynchronizer, scope: UUID) async throws -> BackupSyncResult {
            try await service.synchronize(dav: endpoint, segments: ["test.red"], account: alias,
                                          credentials: credentials, receiptScope: scope)
        }

        // Identical title, profile, and connection ID cannot conflate a watch with a read.
        async let imported = films.importTraktHistory(history, profile: profile, connection: connection)
        let first = try await read(sync, scope: connection)
        let observed = try await imported
        guard case .imported(let initial) = first, initial.inserted == 5, observed == [.inserted],
              case .notModified = try await read(sync, scope: connection),
              case .imported(let again) = try await read(sync, scope: UUID()), again.duplicate == 5,
              try await films.importTraktHistory(history, profile: profile, connection: connection) == [.repeated]
        else { throw Failure.wrongRecord }

        // Personal records travel independently of the same profile's DAV and Trakt identities.
        let created = try await db.createWork(account: alias, title: "Synthetic Novel")
        let peerDir = dir.appendingPathComponent("SecondDevice", isDirectory: true)
        try FileManager.default.createDirectory(at: peerDir, withIntermediateDirectories: false)
        let peerLocation = BookArchiveLocation(original: peerDir.appendingPathComponent("books.sqlite"))
        let peer = try ReedenStore(path: peerLocation.original.path)
        let draft = try await db.prepareExchangeExport(account: alias)
        guard draft.count == 1 else { throw Failure.wrongRecord }
        try await db.confirmExchangeExport(draft, account: alias)
        func transfer(_ data: Data) throws -> Data {
            #if CHECK_BACKUP_LOCK
            let adapter = HostFileProtection.bookFiles
            guard adapter.validPassword(password) else { throw Failure.modifiedSnapshot }
            let locked = try adapter.seal(data, password)
            guard locked.count == data.count + 60, adapter.recognizes(locked),
                  !HostFileProtection.gameFiles.recognizes(locked),
                  (try? BackupLock.open(locked, password: password)) == nil,
                  (try? BackupLock.open(locked, password: password + "wrong", for: .bookExchange)) == nil
            else { throw Failure.modifiedSnapshot }
            return try adapter.open(locked, password)
            #else
            return data
            #endif
        }
        let preview = try await peer.previewExchange(transfer(draft.data), account: alias)
        let applied = try await peer.commitExchange(preview, account: alias, location: peerLocation,
                                                     choices: [:], trustNewPair: true)
        guard applied.applied == 1, applied.recoveryID != nil else { throw Failure.wrongRecord }
        try await peer.setFavorite(account: alias, workID: created.id, enabled: true)
        let reply = try await peer.prepareExchangeExport(account: alias)
        try await peer.confirmExchangeExport(reply, account: alias)
        let replyPreview = try await db.previewExchange(transfer(reply.data), account: alias)
        let local = BookArchiveLocation(original: dir.appendingPathComponent("sync-books.sqlite"))
        async let duplicate = films.importTraktHistory(history, profile: profile, connection: connection)
        let result = try await db.commitExchange(replyPreview, account: alias, location: local, choices: [:])
        guard try await duplicate == [.repeated], reply.count == 1, result.applied == 1,
              try await db.favorites(account: alias).map(\.id) == [created.id],
              try await db.prepareExchangeExport(account: alias).count == 0 else { throw Failure.wrongRecord }
        for packet in [draft.data, reply.data] {
            for sentinel in [alias, password, tag, connection.uuidString] {
                guard packet.range(of: Data(sentinel.utf8)) == nil else { throw Failure.modifiedSnapshot }
            }
        }

        let backup = try await db.exportPortableBackup(directory: dir)
        let raw = try PortableBackup.unpack(backup, directory: dir)
        let stage = try await db.stageRecovery(from: raw, directory: dir)
        let restored = try ReedenStore(path: stage.path)
        let restoredSync = BackupSynchronizer(store: restored, transport: client)
        let filmBackup = dir.appendingPathComponent("sync-film-export.sqlite")
        try await films.backup(to: filmBackup)
        for url in [backup, raw, filmBackup] {
            let bytes = try Data(contentsOf: url)
            for sentinel in [tag, password, draft.id.uuidString, reply.id.uuidString, "example.invalid/synthetic/test.red"] {
                guard bytes.range(of: Data(sentinel.utf8)) == nil else { throw Failure.modifiedSnapshot }
            }
        }
        guard try await restored.exchangeStatus(account: alias) == nil,
              try await db.exchangeStatus(account: alias)?.token == reply.id,
              try await restored.favorites(account: alias).map(\.id) == [created.id] else {
            throw Failure.modifiedSnapshot
        }
        print("PASS: BookLog return delta alongside Trakt replay, recovery retains favorites without pairing identity")
        // The restored archive keeps data but must not inherit a conditional request.
        guard case .imported(let repeated) = try await read(restoredSync, scope: connection),
              repeated.duplicate == 5,
              case .notModified = try await read(restoredSync, scope: connection),
              await client.finished else { throw Failure.wrongRecord }
        let entries = try await films.events(profile: profile)
        let summary = try await restored.summary(account: alias)
        guard entries.count == 1, entries.first?.target.work == movie.id,
              entries.first?.watchedAt == nil, entries.first?.observedSeconds == nil,
              summary.books == 1, summary.days == 1, summary.seconds == 3600,
              try await restored.summary(account: UUID().uuidString).books == 0,
              try await films.events(profile: UUID()).isEmpty else { throw Failure.wrongRecord }
        print("PASS: concurrent DAV and Trakt replay, conditional receipts, connection change and isolated restores")
    }
}
#endif
