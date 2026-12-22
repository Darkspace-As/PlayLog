import Foundation

struct PlayDay: Identifiable {
    let id: Date
    let seconds: Int
}

func daily(_ rows: [Session], count: Int, ending: Date = .now, calendar: Calendar = .current) -> [PlayDay] {
    guard count > 0 else { return [] }
    let today = calendar.startOfDay(for: ending)
    let ordered = rows.filter(\.countsAsPlay).sorted { $0.start < $1.start }
    return (1-count...0).compactMap { offset -> PlayDay? in
        guard let date = calendar.date(byAdding:.day,value:offset,to:today),
              let next = calendar.date(byAdding:.day,value:1,to:date) else { return nil }
        var boundary = Int(date.timeIntervalSince1970)
        let stop = Int(next.timeIntervalSince1970)
        var seconds = 0
        for item in ordered where item.end > boundary && item.start < stop {
            seconds += max(0,min(stop,item.end)-max(boundary,item.start))
            boundary = max(boundary,item.end)
        }
        return PlayDay(id:date,seconds:seconds)
    }
}

