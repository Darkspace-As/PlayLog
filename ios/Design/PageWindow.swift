import Foundation

/// Tracks committed cursors only. A failed page can be retried without
/// disturbing the last good result. Repeated cursors terminate the series.
struct PageWindow<Cursor: Hashable> {
    private(set) var next: Cursor?
    private var consumed = Set<Cursor>()
    private var filteredPages = 0
    var paused: Bool { next != nil && filteredPages >= 2 }

    func canRequest(_ cursor: Cursor) -> Bool {
        !paused && next == cursor && !consumed.contains(cursor)
    }

    mutating func receive(_ cursor: Cursor, next candidate: Cursor?, added: Int, visibleGrowth: Bool = true) {
        consumed.insert(cursor)
        filteredPages = visibleGrowth ? 0 : filteredPages + 1
        guard added > 0, let candidate, !consumed.contains(candidate) else {
            next = nil
            return
        }
        next = candidate
    }

    mutating func filtersChanged() { filteredPages = 0 }
}

/// A late response must match both the most recent request and its live scope.
/// Keep private results from a previous account or server out of the current view.
struct ScopedRequest:Equatable {
    let scope:[String]
    let ticket=UUID()
    func accepts(_ latest:ScopedRequest?,scope live:[String]) -> Bool {
        latest==self && scope==live
    }
}
