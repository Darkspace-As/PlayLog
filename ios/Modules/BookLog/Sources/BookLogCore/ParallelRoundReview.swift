import Foundation

/// No automatic mapping. Only present a choice when the edition is shared,
/// neither identity has ever been exchanged and the two histories can coexist.
struct ParallelRoundReview {
    let localID: String
    let localSummary: String
    let peerSummary: String

    private struct Activity {
        var days: Set<String> = []
        var count = 0
        var seconds = 0
        func summary(_ round: ExchangeRecord) -> String {
            let period = [days.min(), days.max()].compactMap { $0 }
            let dates = days.count > 1 ? period.joined(separator: " 至 ") : (days.first ?? "无时长记录")
            return "\(round.display ?? "")\n\(dates) · \(count) 条，\(seconds) 秒"
        }
    }

    static func matches(local: [String: ExchangeRecord], incoming: [String: ExchangeRecord],
                        slots: [String: String], base: [String: String]) throws -> [String: Self] {
        var pairs: [String: String] = [:]
        var seen = Set<String>()
        for row in incoming.values where row.kind == .round {
            try Task.checkCancellation()
            guard let fields = row.fields, let edition = fields[0], let number = fields[1] else {
                throw BookExchangeError.invalidHistory
            }
            let slot = edition + "/" + number
            guard seen.insert(slot).inserted else { throw BookExchangeError.parallelRounds }
            guard let previous = slots[slot], previous != row.id else { continue }
            let editionKey = "edition|" + edition
            guard base[editionKey] != nil, try local[editionKey]?.stamp() == base[editionKey],
                  incoming[editionKey] == nil,
                  base[row.key] == nil, base["round|" + previous] == nil,
                  base["position|" + previous] == nil, base["position|" + row.id] == nil,
                  local[row.key] == nil, incoming["round|" + previous] == nil,
                  local["round|" + previous]?.fields == fields else { throw BookExchangeError.parallelRounds }
            pairs[row.id] = previous
        }
        guard !pairs.isEmpty else { return [:] }
        let old = Set(pairs.values)
        var ours: [String: Activity] = [:], theirs: [String: Activity] = [:]
        for side in [local, incoming].enumerated() {
            for row in side.element.values where row.kind == .entry {
                try Task.checkCancellation()
                guard let f = row.fields, let run = f[0], let day = f[1], let text = f[3], let seconds = Int(text)
                else { continue }
                if side.offset == 1 && old.contains(run) { throw BookExchangeError.parallelRounds }
                guard side.offset == 0 ? old.contains(run) : pairs[run] != nil else { continue }
                guard base[row.key] == nil, side.offset == 0 ? incoming[row.key] == nil : local[row.key] == nil
                else { throw BookExchangeError.parallelRounds }
                if side.offset == 0 {
                    ours[run, default: Activity()].days.insert(day)
                    ours[run, default: Activity()].count += 1
                    ours[run, default: Activity()].seconds += seconds
                } else {
                    theirs[run, default: Activity()].days.insert(day)
                    theirs[run, default: Activity()].count += 1
                    theirs[run, default: Activity()].seconds += seconds
                }
            }
        }
        var result: [String: Self] = [:]
        for (peer, previous) in pairs {
            let left = ours[previous] ?? Activity(), right = theirs[peer] ?? Activity()
            guard left.days.isDisjoint(with: right.days),
                  incoming["position|" + previous] == nil,
                  let round = incoming["round|" + peer] else { throw BookExchangeError.parallelRounds }
            result[peer] = .init(localID: previous, localSummary: left.summary(round), peerSummary: right.summary(round))
        }
        return result
    }
}
