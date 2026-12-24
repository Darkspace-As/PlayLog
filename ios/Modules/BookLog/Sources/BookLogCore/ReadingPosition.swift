import Foundation

public struct ReadingPosition: Equatable, Sendable {
    public let page: Int?
    public let chapter: String?
    public init(page: Int?, chapter: String?) throws {
        let title = chapter?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard page != nil || title != nil,
              page.map({ (1...10_000_000).contains($0) }) ?? true,
              title.map({ !$0.isEmpty && !$0.contains("\0") && $0.utf8.count <= 512 }) ?? true
        else { throw PersonalLibraryError.invalid }
        self.page = page
        self.chapter = title
    }
}

enum ReadingPositionSchema {
    static let ddl = """
    CREATE TABLE positions_v9(
        account TEXT NOT NULL,run_id TEXT NOT NULL,page INTEGER,chapter TEXT,
        PRIMARY KEY(account,run_id),FOREIGN KEY(account,run_id) REFERENCES runs_v5(account,id),
        CHECK(page IS NOT NULL OR chapter IS NOT NULL),
        CHECK(page IS NULL OR (typeof(page)='integer' AND page BETWEEN 1 AND 10000000)),
        CHECK(chapter IS NULL OR (typeof(chapter)='text' AND length(trim(chapter))>0 AND length(CAST(chapter AS BLOB))<=512 AND instr(chapter,char(0))=0))
    );
    CREATE TABLE favorites_v9(
        account TEXT NOT NULL,work_id TEXT NOT NULL,PRIMARY KEY(account,work_id),
        FOREIGN KEY(account,work_id) REFERENCES works_v5(account,id)
    );
    """
}

extension ReedenStore {
    public func position(account: String, runID: String) throws -> ReadingPosition? {
        try requireSourceAvailable(account: account)
        return try rows("SELECT page,chapter FROM positions_v9 WHERE account=? AND run_id=?", [account,runID]) { row in
            try ReadingPosition(page: int(row,0), chapter: str(row,1))
        }.first
    }

    /// A position is a bookmark for one explicit reading round. Never infer
    /// elapsed time, a percentage or completion from a page or chapter name.
    public func setPosition(account: String, runID: String, expected: ReadingPosition?, value: ReadingPosition?) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            guard try position(account: account, runID: runID) == expected else { throw RecordEditError.stale }
            let state = try rows("SELECT state FROM runs_v5 WHERE account=? AND id=?", [account,runID]) { str($0,0) }.first
            guard state == "active" else { throw PersonalLibraryError.closedRound }
            if let value {
                try exec("""
                    INSERT INTO positions_v9(account,run_id,page,chapter) VALUES(?,?,?,?)
                    ON CONFLICT(account,run_id) DO UPDATE SET page=excluded.page,chapter=excluded.chapter
                    """, [account,runID,value.page.map(String.init),value.chapter])
            } else {
                try exec("DELETE FROM positions_v9 WHERE account=? AND run_id=?", [account,runID])
            }
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    public func favorite(account: String, workID: String) throws -> Bool {
        try requireSourceAvailable(account: account)
        return try !rows("SELECT 1 FROM favorites_v9 WHERE account=? AND work_id=?", [account,workID]) { _ in true }.isEmpty
    }

    public func setFavorite(account: String, workID: String, enabled: Bool) throws {
        try requireSourceAvailable(account: account)
        guard try workByID(account: account, id: workID) != nil else { throw RecordEditError.missing }
        if enabled {
            try exec("INSERT OR IGNORE INTO favorites_v9(account,work_id) VALUES(?,?)", [account,workID])
        } else {
            try exec("DELETE FROM favorites_v9 WHERE account=? AND work_id=?", [account,workID])
        }
    }

    public func favorites(account: String, offset: Int = 0) throws -> [LibraryWork] {
        try requireSourceAvailable(account: account)
        guard offset >= 0 else { throw PersonalLibraryError.invalid }
        return try rows("""
            SELECT w.id,w.title,w.author,w.source_book_id FROM favorites_v9 f
            JOIN works_v5 w ON f.account=w.account AND f.work_id=w.id
            WHERE f.account=? ORDER BY w.title COLLATE NOCASE,w.id LIMIT 100 OFFSET ?
            """, [account,String(offset)]) { row in
            LibraryWork(id: str(row,0) ?? "", title: str(row,1) ?? "", author: str(row,2), sourceBookID: str(row,3))
        }
    }
}
