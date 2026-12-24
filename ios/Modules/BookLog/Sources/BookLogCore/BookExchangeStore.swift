import Foundation

private extension BookExchangeKind {
    var table: String {
        switch self {
        case .work: return "works_v5"
        case .edition: return "editions_v5"
        case .round: return "runs_v5"
        case .entry: return "manual_entries_v5"
        case .position: return "positions_v9"
        case .note: return "personal_notes_v6"
        case .favorite: return "favorites_v9"
        }
    }

    var primary: String {
        switch self {
        case .position: return "run_id"
        case .favorite: return "work_id"
        default: return "id"
        }
    }

    // Local works only. Even user notes attached to source identities are
    // excluded so that no receiving device needs to infer a source mapping.
    var query: String { query(keysOnly: false) }
    func query(keysOnly: Bool) -> String {
        let selected = ([primary] + (keysOnly ? [] : columns)).map { "x." + $0 }.joined(separator: ",")
        let base = "SELECT \(selected) FROM \(table) x "
        let work = "JOIN works_v5 w ON w.account=x.account AND w.id="
        let edition = "JOIN editions_v5 e ON e.account=x.account AND e.id="
        let run = "JOIN runs_v5 r ON r.account=x.account AND r.id=x.run_id "
        let end = " WHERE x.account=? AND w.source_book_id IS NULL"
        switch self {
        case .work: return base + "WHERE x.account=? AND x.source_book_id IS NULL"
        case .edition: return base + work + "x.work_id" + end + " AND x.source_book_id IS NULL"
        case .note, .favorite: return base + work + "x.work_id" + end
        case .round, .entry, .position:
            let parent = self == .round ? "x" : "r"
            return base + (self == .round ? "" : run) + edition + parent + ".edition_id " +
                work + "e.work_id" + end + " AND e.source_book_id IS NULL"
        }
    }
}

extension ReedenStore {
    private func checkExchange(_ account: String) throws {
        try Task.checkCancellation()
        if archivePath != ":memory:" {
            guard let exchangeIdentity,
                  let current = try? BookBackgroundGrant.identity(of: URL(fileURLWithPath: archivePath)),
                  current == exchangeIdentity else { throw BookExchangeError.stale }
        }
        guard !account.isEmpty, !account.contains("\0"), account.utf8.count <= 512 else {
            throw BookExchangeError.invalidFile
        }
        guard try rows("SELECT 1 FROM source_holds_v8 LIMIT 1", [], { _ in true }).isEmpty else {
            throw BookExchangeError.held
        }
    }

    func withExchange<Value>(_ account: String, writing: Bool = false, cloud: BookCloudLease? = nil,
                             _ action: () throws -> Value) throws -> Value {
        try exec(writing ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            try checkExchange(account)
            let value = try action()
            try checkExchange(account)
            if let cloud, writing {
                try cloud.location.withSelectionLocked {
                    try cloud.check()
                    try exec("COMMIT")
                }
            } else {
                try exec(writing ? "COMMIT" : "ROLLBACK")
            }
            return value
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func exchangeCursor(_ account: String) throws -> ExchangeCursor? {
        guard let data = try receipt(account: account, resource: ExchangeCursor.resource) else { return nil }
        guard data.utf8.count <= BookExchangeFile.maximumBytes,
              let value = try? JSONDecoder().decode(ExchangeCursor.self, from: Data(data.utf8)),
              (1...1_000_000).contains(value.turn), (0...value.turn).contains(value.cloudCopies ?? 0),
              (0...BookExchangeFile.maximumRows).contains(value.deferredNotes ?? 0),
              value.stamps.count <= BookExchangeFile.maximumRows
        else { throw BookExchangeError.invalidFile }
        return value
    }

    func saveExchange(_ cursor: ExchangeCursor, account: String) throws {
        let data = try BookExchangeFile.encode(cursor)
        guard data.count <= BookExchangeFile.maximumBytes else { throw BookExchangeError.tooLarge }
        try removeStagedExchange(account)
        try exec("""
            INSERT INTO sync_receipts(account,resource,etag) VALUES(?,?,?)
            ON CONFLICT(account,resource) DO UPDATE SET etag=excluded.etag
            """, [account, ExchangeCursor.resource, String(decoding: data, as: UTF8.self)])
    }

    func exchangeEvent(_ code: String, account: String, inserted: Int = 0, updated: Int = 0,
                               conflicts: Int = 0) throws {
        try exec("INSERT INTO diagnostics(account,code,inserted,updated,conflicts) VALUES(?,?,?,?,?)",
                 [account, code, String(inserted), String(updated), String(conflicts)])
        try exec("DELETE FROM diagnostics WHERE account=? AND id NOT IN (SELECT id FROM diagnostics WHERE account=? ORDER BY id DESC LIMIT 100)",
                 [account, account])
    }

    public func exchangeStatus(account: String) throws -> BookExchangeStatus? {
        try withExchange(account) { try exchangeCursor(account)?.status }
    }

    public func disconnectExchange(account: String, expected: UUID) throws {
        try withExchange(account, writing: true) {
            guard let current = try exchangeCursor(account), current.token == expected else { throw BookExchangeError.stale }
            // Store only a local fingerprint of the retired random pair ID.
            // Portable snapshots already remove every receipt before export.
            try exec("INSERT OR IGNORE INTO sync_receipts(account,resource,etag) VALUES(?,?,?)",
                     [account, try ExchangeCursor.retired(current.pair), "retired"])
            try exec("DELETE FROM sync_receipts WHERE account=? AND resource=?", [account, ExchangeCursor.resource])
            try removeStagedExchange(account)
            try exchangeEvent("EXCHANGE_RESET", account: account)
        }
    }

    /// Retry and post-encryption validation only need the identities promised
    /// in this packet. Keep all original joins and account/source predicates.
    private func localExchangeRows(_ account: String, restricting keys: [String]? = nil,
                                   excludingNotes: Bool = false) throws -> [String: ExchangeRecord] {
        var records: [String: ExchangeRecord] = [:]
        var wanted: [BookExchangeKind: [String]] = [:]
        if let keys {
            guard keys.count <= BookExchangeFile.maximumRows, Set(keys).count == keys.count else {
                throw BookExchangeError.invalidFile
            }
            for key in keys {
                guard let bar = key.firstIndex(of: "|"), let kind = BookExchangeKind(rawValue: String(key[..<bar]))
                else { throw BookExchangeError.invalidFile }
                wanted[kind, default: []].append(String(key[key.index(after: bar)...]))
            }
        }
        let dates = ExchangeDateValidation()
        var bytes = 0
        for kind in BookExchangeKind.allCases {
            if excludingNotes && kind == .note { continue }
            let count = kind.columns.count
            let ids = wanted[kind] ?? []
            if keys != nil && ids.isEmpty { continue }
            let batchSize = 256
            for start in stride(from: 0, to: max(1, ids.count), by: batchSize) {
                try Task.checkCancellation()
                var sql = kind.query
                var args: [String?] = [account]
                if keys != nil {
                    let batch = ids[start..<min(start + batchSize, ids.count)]
                    sql += " AND x.\(kind.primary) IN (" + Array(repeating: "?", count: batch.count).joined(separator: ",") + ")"
                    args += batch.map { $0 }
                }
                let _: [Void] = try rows(sql, args) { s in
                    if records.count.isMultiple(of: 128) { try Task.checkCancellation() }
                    guard let id = str(s, 0) else { throw BookExchangeError.invalidHistory }
                    let fields = (0..<count).map { str(s, Int32($0 + 1)) }
                    bytes += fields.reduce(id.utf8.count) { $0 + ($1?.utf8.count ?? 0) }
                    guard records.count < BookExchangeFile.maximumRows, bytes <= BookExchangeFile.maximumBytes * 2
                    else { throw BookExchangeError.tooLarge }
                    let record = ExchangeRecord(kind: kind, id: id, fields: fields)
                    try record.validate(dates: dates)
                    guard records.updateValue(record, forKey: record.key) == nil else { throw BookExchangeError.invalidHistory }
                }
            }
        }
        return records
    }

    /// Keep the same account/source joins while avoiding a second in-memory copy
    /// of every note body. Identity is still required to detect local deletions.
    private func localNoteKeys(_ account: String, alongside count: Int) throws -> Set<String> {
        var keys = Set<String>()
        let _: [Void] = try rows(BookExchangeKind.note.query(keysOnly: true), [account]) { row in
            if keys.count.isMultiple(of: 128) { try Task.checkCancellation() }
            guard keys.count + count < BookExchangeFile.maximumRows else { throw BookExchangeError.tooLarge }
            guard let id = str(row, 0), UUID(uuidString: id)?.uuidString == id,
                  keys.insert("note|" + id).inserted else { throw BookExchangeError.invalidHistory }
        }
        return keys
    }

    private func visitNotes(_ account: String, _ visit: (ExchangeRecord) throws -> Void) throws {
        let dates = ExchangeDateValidation()
        let kind = BookExchangeKind.note
        let _: [Void] = try rows(kind.query + " ORDER BY x.id", [account]) { row in
            try Task.checkCancellation()
            guard let id = str(row, 0) else { throw BookExchangeError.invalidHistory }
            let fields = kind.columns.indices.map { str(row, Int32($0 + 1)) }
            let record = ExchangeRecord(kind: kind, id: id, fields: fields)
            try record.validate(dates: dates)
            try visit(record)
        }
    }

    /// Preparing a file is read-only. Only a successful save in the system
    /// picker can advance the sender's turn.
    public func prepareExchangeExport(account: String, resend: Bool = false) throws -> BookExchangeDraft {
        try prepareExchangeExport(account: account, resend: resend, acknowledging: nil)
    }

    /// The peer sent a valid empty turn. It contains no business writes and
    /// cannot alter the common base. Reserve its reply in one local transaction
    /// after a single projection, retaining the stored checkpoint for the CAS.
    func prepareExchangeExport(account: String, resend: Bool, acknowledging ack: ExchangePacket?) throws -> BookExchangeDraft {
        try withExchange(account) {
            let stored = try exchangeCursor(account)
            let origin: ExchangeCursor?
            if let ack {
                guard !resend, let stored, stored.sent, ack.changes.isEmpty, stored.pair == ack.pair,
                      ack.turn == stored.turn + 1, ack.replyTo == stored.token, ack.token != stored.token
                else { throw BookExchangeError.unexpectedTurn }
                origin = ExchangeCursor(pair: ack.pair, turn: ack.turn, token: ack.token, sent: false,
                                        stamps: stored.stamps, cloudCopies: stored.cloudCopies)
                try validateExchangeHistory(account)
            } else {
                origin = stored
            }
            guard (origin?.sent == true) == resend else { throw BookExchangeError.unexpectedTurn }
            let checkpoint = try importCheckpoint(account: account)
            let records = try localExchangeRows(account, restricting: resend ? origin?.sentKeys : nil, excludingNotes: !resend)
            if resend, let origin {
                guard let keys = origin.sentKeys else { throw BookExchangeError.cannotResend }
                var changes: [ExchangeRecord] = []
                for key in keys {
                    try Task.checkCancellation()
                    guard try records[key]?.stamp() == origin.stamps[key] else { throw BookExchangeError.cannotResend }
                    if let row = records[key] { changes.append(row) }
                    else { changes.append(try .tombstone(key)) }
                }
                let packet = ExchangePacket(pair: origin.pair, turn: origin.turn, token: origin.token,
                                            replyTo: origin.replyTo, changes: changes)
                return BookExchangeDraft(id: origin.token, turn: origin.turn, count: changes.count,
                    deletions: changes.filter { $0.fields == nil }.count, data: try BookExchangeFile.pack(packet),
                    cursor: origin, previous: origin.token, checkpoint: checkpoint)
            }
            let base = origin?.stamps ?? [:]
            let noteKeys = try localNoteKeys(account, alongside: records.count)
            var stamps = base, changes: [ExchangeRecord] = []
            var deletions = 0, deferredNotes = 0
            let turn = (origin?.turn ?? 0) + 1
            guard turn <= 1_000_000 else { throw BookExchangeError.tooLarge }
            let pair = origin?.pair ?? UUID(), token = UUID()
            let empty = ExchangePacket(pair: pair, turn: turn, token: token, replyTo: origin?.token, changes: [])
            var bytes = try BookExchangeFile.pack(empty).count
            // The array brackets already exist in the empty packet. Account for
            // exactly one comma per additional row and canonical JSON escaping.
            func append(_ row: ExchangeRecord) throws -> Bool {
                guard changes.count < BookExchangeFile.maximumRows else { return false }
                let size = try BookExchangeFile.encode(row).count + (changes.isEmpty ? 0 : 1)
                guard size <= BookExchangeFile.maximumBytes - bytes else { return false }
                changes.append(row)
                bytes += size
                return true
            }
            // History and tombstones are indivisible. Never hide a pending
            // deletion from the cloud guard by pushing it to a later batch.
            for key in Set(records.keys).union(base.keys).subtracting(noteKeys).sorted() {
                try Task.checkCancellation()
                if let row = records[key] {
                    let stamp = try row.stamp()
                    if stamp != base[key] {
                        guard try append(row) else { throw BookExchangeError.tooLarge }
                    }
                    stamps[key] = stamp
                } else {
                    guard try append(.tombstone(key)) else { throw BookExchangeError.tooLarge }
                    stamps[key] = nil
                    deletions += 1
                }
            }
            // All work parents are already shared or included above. Stream notes
            // in stable order and only advance the baseline of transmitted rows.
            try visitNotes(account) { row in
                let key = row.key, stamp = try row.stamp()
                guard stamp != base[key] else { return }
                if try append(row) { stamps[key] = stamp }
                else { deferredNotes += 1 }
            }
            guard !changes.isEmpty || deferredNotes == 0 else { throw BookExchangeError.tooLarge }
            changes.sort { $0.key < $1.key }
            let cursor = ExchangeCursor(pair: pair, turn: turn, token: token, sent: true, stamps: stamps,
                                        sentKeys: changes.map(\.key), replyTo: origin?.token, cloudCopies: origin?.cloudCopies,
                                        deferredNotes: deferredNotes > 0 ? deferredNotes : nil)
            guard try BookExchangeFile.encode(cursor).count <= BookExchangeFile.maximumBytes else {
                throw BookExchangeError.tooLarge
            }
            let packet = ExchangePacket(pair: cursor.pair, turn: turn, token: cursor.token, replyTo: origin?.token, changes: changes)
            return BookExchangeDraft(id: cursor.token, turn: turn, count: changes.count, deletions: deletions,
                data: try BookExchangeFile.pack(packet), cursor: cursor, previous: stored?.token, checkpoint: checkpoint)
        }
    }

    func requireCurrentDraft(_ draft: BookExchangeDraft, account: String) throws {
        guard try importCheckpoint(account: account) == draft.checkpoint,
              try exchangeCursor(account)?.token == draft.previous else { throw BookExchangeError.stale }
    }

    /// Check again after password entry and encryption, before presenting Files.
    /// Confirmation rechecks the same state atomically with the cursor write.
    public func validateExchangeExport(_ draft: BookExchangeDraft, account: String) throws {
        try withExchange(account) { try requireCurrentDraft(draft, account: account) }
    }

    public func confirmExchangeExport(_ draft: BookExchangeDraft, account: String) throws {
        try withExchange(account, writing: true) {
            try requireCurrentDraft(draft, account: account)
            if draft.previous == draft.id { return }
            if let marker = try stagedExchange(account) {
                guard marker.id == draft.id, marker.previous == draft.previous,
                      try BookExchangeFile.fingerprint(draft.data) == marker.packetStamp else { throw BookExchangeError.stale }
            }
            var cursor = draft.cursor
            cursor.manualEpoch = UUID()
            try saveExchange(cursor, account: account)
            try exchangeEvent("EXCHANGE_SENT", account: account)
        }
    }

    public func previewExchange(_ data: Data, account: String) throws -> BookExchangePreview {
        try previewExchange(data, account: account, manualReview: false)
    }

    /// Only the foreground comparison screen opts into identity resolution.
    /// The cloud worker always uses the strict preview above.
    public func reviewParallelExchange(_ data: Data, account: String) throws -> BookExchangePreview {
        try previewExchange(data, account: account, manualReview: true)
    }

    private func previewExchange(_ data: Data, account: String, manualReview: Bool) throws -> BookExchangePreview {
        try previewValidatedPacket(BookExchangeFile.unpack(data), data: data, account: account, manualReview: manualReview)
    }

    func previewValidatedPacket(_ packet: ExchangePacket, data: Data, account: String,
                                manualReview: Bool) throws -> BookExchangePreview {
        try withExchange(account) {
            let origin = try exchangeCursor(account)
            if let origin {
                guard packet.pair == origin.pair else { throw BookExchangeError.wrongPair }
                guard packet.token != origin.token, packet.turn > origin.turn else { throw BookExchangeError.repeatedFile }
                guard origin.sent, packet.turn == origin.turn + 1, packet.replyTo == origin.token else {
                    throw BookExchangeError.unexpectedTurn
                }
            } else {
                guard packet.turn == 1 else { throw BookExchangeError.wrongPair }
                guard try receipt(account: account, resource: ExchangeCursor.retired(packet.pair)) == nil else {
                    throw BookExchangeError.repeatedFile
                }
            }
            let checkpoint = try importCheckpoint(account: account)
            var local = try localExchangeRows(account, excludingNotes: true)
            let noteKeys = try localNoteKeys(account, alongside: local.count)
            // Only notes compared in this preview need their original bodies.
            let compared = packet.changes.filter { $0.kind == .note }.map(\.key)
            let notes = try localExchangeRows(account, restricting: compared)
            local.merge(notes) { original, _ in original }
            let base = origin?.stamps ?? [:]
            var next = base
            let incoming = Dictionary(uniqueKeysWithValues: packet.changes.map { ($0.key, $0) })
            var roundIDs: [String: String] = [:]
            // Parallel starts on different devices can assign the same number
            // to distinct UUIDs. A matching title or day cannot prove identity.
            for item in local.values where item.kind == .round {
                if let fields = item.fields, let edition = fields[0], let number = fields[1] {
                    roundIDs[edition + "/" + number] = item.id
                }
            }
            let matches = try manualReview ? ParallelRoundReview.matches(
                local: local, incoming: incoming, slots: roundIDs, base: base) : [:]
            // Compare the local bookmark with the incoming bookmark under the
            // prospective identity; unlike the round, neither side wins implicitly.
            for (peer, match) in matches {
                if let bookmark = local.removeValue(forKey: "position|" + match.localID) {
                    local["position|" + peer] = ExchangeRecord(kind: .position, id: peer, fields: bookmark.fields)
                }
                guard let fields = incoming["round|" + peer]?.fields,
                      let edition = fields[0], let number = fields[1] else { throw BookExchangeError.parallelRounds }
                roundIDs[edition + "/" + number] = peer
            }
            var differences: [BookExchangeDifference] = []
            var insertionKeys = Set<String>()
            var updated = 0, deleted = 0, unchanged = 0
            for record in packet.changes {
                try Task.checkCancellation()
                let key = record.key, current = local[key]
                let previous = base[key]
                if record.fields == nil && previous == nil { throw BookExchangeError.invalidFile }
                if let parent = record.parent {
                    guard base[parent] != nil || incoming[parent]?.fields != nil else { throw BookExchangeError.invalidHistory }
                    if let current, current.parent != parent { throw BookExchangeError.invalidHistory }
                }
                if record.kind == .round, let fields = record.fields, let edition = fields[0], let number = fields[1] {
                    let slot = edition + "/" + number
                    if let existing = roundIDs[slot], existing != record.id { throw BookExchangeError.parallelRounds }
                    roundIDs[slot] = record.id
                }
                if record.kind == .round, let previousFields = current?.fields, let fields = record.fields,
                   previousFields[1] != fields[1] || previousFields[2] != fields[2] { throw BookExchangeError.invalidHistory }
                next[key] = try record.stamp()
                if current == record || (record.fields == nil && current == nil) { unchanged += 1; continue }
                let alignment = record.kind == .round ? matches[record.id] : nil
                let needsChoice = try alignment != nil || record.fields == nil || current?.stamp() != previous
                if record.fields == nil { deleted += 1 }
                else if current == nil && alignment == nil { insertionKeys.insert(key) }
                else { updated += 1 }
                var parent = record.parent ?? current?.parent
                var title = ""
                for _ in 0..<4 {
                    guard let p = parent, let item = local[p] ?? incoming[p] else { break }
                    if let fields = item.fields {
                        var part: String?
                        switch item.kind {
                        case .work: part = fields[0]
                        case .edition: part = fields[1]
                        case .round: part = fields[1].map { "第 \($0) 轮" }
                        default: break
                        }
                        if let part { title = title.isEmpty ? part : part + " · " + title }
                    }
                    parent = item.parent
                }
                differences.append(.init(id: key, kind: record.kind, context: title,
                                         local: alignment?.localSummary ?? current?.display,
                                         incoming: alignment?.peerSummary ?? record.display, needsChoice: needsChoice,
                                         alignsRound: alignment != nil))
            }
            guard next.count <= BookExchangeFile.maximumRows else { throw BookExchangeError.tooLarge }
            let cursor = ExchangeCursor(pair: packet.pair, turn: packet.turn, token: packet.token, sent: false,
                                        stamps: next, cloudCopies: origin?.cloudCopies, packetStamp: try BookExchangeFile.fingerprint(data),
                                        deferredNotes: origin?.deferredNotes)
            return BookExchangePreview(turn: packet.turn, inserted: insertionKeys.count, updated: updated, deleted: deleted,
                unchanged: unchanged, differences: differences, changes: packet.changes,
                localRecordCount: local.count - notes.count + noteKeys.count, insertionKeys: insertionKeys,
                pendingLocalDeletion: base.keys.contains { local[$0] == nil && !noteKeys.contains($0) },
                roundAliases: matches.mapValues(\.localID), cursor: cursor, checkpoint: checkpoint)
        }
    }
}


extension ReedenStore {
    private func writeExchange(_ item: ExchangeRecord, account: String, replacing: Bool) throws {
        let kind = item.kind
        let predicate = " WHERE account=? AND \(kind.primary)=?"
        if let fields = item.fields {
            if replacing {
                guard !kind.columns.isEmpty else { throw BookExchangeError.invalidHistory }
                let set = kind.columns.map { $0 + "=?" }.joined(separator: ",")
                try exec("UPDATE \(kind.table) SET \(set)" + predicate, fields + [account, item.id])
            } else {
                // A local ID that is already occupied outside the permitted
                // projection must never turn a new record into an overwrite.
                let names = ["account", kind.primary] + kind.columns
                let values = Array(repeating: "?", count: names.count).joined(separator: ",")
                try exec("INSERT INTO \(kind.table)(\(names.joined(separator: ","))) VALUES(\(values))",
                         [account, item.id] + fields)
            }
        } else {
            guard replacing, kind.deletable else { throw BookExchangeError.invalidHistory }
            try exec("DELETE FROM \(kind.table)" + predicate, [account, item.id])
        }
    }

    private func validateExchangeHistory(_ account: String) throws {
        let invalid = [
            """
            SELECT 1 FROM runs_v5 r LEFT JOIN runs_v5 p ON p.account=r.account
              AND p.edition_id=r.edition_id AND p.number=r.number-1
            WHERE r.account=? AND r.number>1 AND (p.ended IS NULL OR r.started<p.ended) LIMIT 1
            """,
            """
            SELECT 1 FROM manual_entries_v5 e JOIN runs_v5 r ON r.account=e.account AND r.id=e.run_id
            WHERE e.account=? AND (e.day<r.started OR e.day>r.ended) LIMIT 1
            """,
            """
            SELECT 1 FROM manual_entries_v5 WHERE account=? GROUP BY day,zone HAVING SUM(seconds)>86400 LIMIT 1
            """
        ]
        for query in invalid {
            guard try rows(query, [account], { _ in true }).isEmpty else { throw BookExchangeError.invalidHistory }
        }
    }

    /// Writes are local only. Before the first mutation, create a selectable
    /// standalone copy using the existing online SQLite snapshot mechanism.
    public func commitExchange(_ preview: BookExchangePreview, account: String, location: BookArchiveLocation,
                               choices: [String: BookExchangeChoice], trustNewPair: Bool = false) throws -> BookExchangeResult {
        try commitExchange(preview, account: account, location: location, choices: choices,
                           trustNewPair: trustNewPair, cloud: nil)
    }

    func commitExchange(_ preview: BookExchangePreview, account: String, location: BookArchiveLocation,
                        choices: [String: BookExchangeChoice], trustNewPair: Bool,
                        cloud: BookCloudLease?,
                        capacity: BookCloudStorage.Capacity = { try BookCloudStorage.available($0) }) throws -> BookExchangeResult {
        try cloud?.check()
        try checkExchange(account)
        guard preview.turn > 1 || trustNewPair else { throw BookExchangeError.wrongPair }
        guard preview.roundAliases.isEmpty || cloud == nil,
              preview.roundAliases.keys.allSatisfy({ choices["round|" + $0] == .acceptPeer }),
              Set(choices.keys) == Set(preview.conflicts.map(\.id)),
              preview.conflicts.allSatisfy({ choices[$0.id] != .keepBothNotes || $0.canKeepBoth })
        else { throw BookExchangeError.unresolved }
        let file = URL(fileURLWithPath: archivePath).standardizedFileURL
        guard try location.activeURL().standardizedFileURL == file,
              try importCheckpoint(account: account) == preview.checkpoint else { throw BookExchangeError.stale }
        let differences = Dictionary(uniqueKeysWithValues: preview.differences.map { ($0.id, $0) })
        let actions = preview.changes.filter { differences[$0.key] != nil && choices[$0.key] != .keepLocal }
        // A peer can have a small baseline while this archive has many unsent
        // rows. Include those rows and any explicit "keep both" note copies so
        // the accepted turn cannot make the next reply impossible to project.
        var projected = preview.localRecordCount
        for action in actions {
            if action.fields == nil { projected -= 1 }
            else if preview.insertionKeys.contains(action.key) || choices[action.key] == .keepBothNotes {
                projected += 1
            }
        }
        guard (0...BookExchangeFile.maximumRows).contains(projected) else { throw BookExchangeError.tooLarge }
        var staging: URL?
        var published: URL?
        var committed = false
        defer {
            if let staging { try? FileManager.default.removeItem(at: staging) }
            if !committed, let published, (try? location.activeID()) != published.lastPathComponent {
                try? FileManager.default.removeItem(at: published)
            }
        }
        if !actions.isEmpty {
            if cloud == nil {
                try checkCloudStorage(incoming: BookExchangeFile.encode(preview.changes).count,
                                      preview: preview, available: capacity)
            }
            try location.prepareRecoveredDirectory()
            let folder = try BoundedLocalFile.privateFolder(in: location.original.deletingLastPathComponent())
            staging = folder
            _ = try exportSnapshot(directory: folder)
        }
        let result: BookExchangeResult = try withExchange(account, writing: true, cloud: cloud) {
            guard try importCheckpoint(account: account) == preview.checkpoint,
                  try location.activeURL().standardizedFileURL == file else { throw BookExchangeError.stale }
            if !preview.roundAliases.isEmpty {
                // Preserve both sets of child rows. Only unsent local UUIDs are
                // replaced, and only after the user confirms each relationship.
                try exec("PRAGMA defer_foreign_keys=ON")
                for (peer, previous) in preview.roundAliases {
                    try Task.checkCancellation()
                    try exec("UPDATE runs_v5 SET id=? WHERE account=? AND id=?", [peer, account, previous])
                    try exec("UPDATE manual_entries_v5 SET run_id=? WHERE account=? AND run_id=?", [peer, account, previous])
                    try exec("UPDATE positions_v9 SET run_id=? WHERE account=? AND run_id=?", [peer, account, previous])
                }
                guard try rows("PRAGMA foreign_key_check", [], { _ in true }).isEmpty else {
                    throw BookExchangeError.invalidHistory
                }
            }
            // The preview checkpoint was verified under BEGIN IMMEDIATE.
            // Writes only need to know which action keys are already local.
            let local = try localExchangeRows(account, restricting: actions.map(\.key))
            var copies = 0
            for kind in BookExchangeKind.allCases {
                let group = actions.filter { $0.kind == kind }
                // End the prior round before inserting a new active round.
                for replacing in [true, false] {
                    for item in group where (local[item.key] != nil) == replacing {
                        try Task.checkCancellation()
                        if choices[item.key] == .keepBothNotes, let original = local[item.key] {
                            try writeExchange(.init(kind: .note, id: UUID().uuidString, fields: original.fields),
                                              account: account, replacing: false)
                            copies += 1
                        }
                        try writeExchange(item, account: account, replacing: replacing)
                    }
                }
            }
            try validateExchangeHistory(account)
            var accepted = preview.cursor
            if let cloud {
                guard try exchangeCursor(account)?.manualEpoch == cloud.manualEpoch else { throw BookExchangeError.stale }
                accepted.manualEpoch = cloud.manualEpoch
                if staging != nil { accepted.cloudCopies = (accepted.cloudCopies ?? 0) + 1 }
            } else {
                accepted.manualEpoch = UUID()
            }
            try saveExchange(accepted, account: account)
            let inserted = actions.filter { local[$0.key] == nil }.count + copies
            let updated = actions.filter { local[$0.key] != nil && $0.fields != nil }.count
            try exchangeEvent("EXCHANGE_APPLIED", account: account, inserted: inserted, updated: updated,
                              conflicts: preview.conflicts.count)
            if let staging {
                let children = try FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
                guard children.count == 1, let child = children.first, UUID(uuidString: child.lastPathComponent) != nil else {
                    throw BookExchangeError.invalidHistory
                }
                let target = location.recoveredDirectory.appendingPathComponent(child.lastPathComponent, isDirectory: true)
                try FileManager.default.moveItem(at: child, to: target)
                published = target
            }
            guard try location.activeURL().standardizedFileURL == file else { throw BookExchangeError.stale }
            return .init(applied: actions.count, kept: differences.count - actions.count,
                         copied: copies, recoveryID: published?.lastPathComponent)
        }
        committed = true
        return result
    }
}
