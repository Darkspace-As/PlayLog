import Foundation

struct PlayDay: Identifiable {
    let id: Date
    let seconds: Int
}

/// Merge once, then sweep calendar boundaries. An annual report no longer
/// scans every historical session for each of its 365 or 366 days.
func daily(_ rows: [Session], count: Int, ending: Date = .now, calendar: Calendar = .current) -> [PlayDay] {
    guard count > 0 else { return [] }
    let today = calendar.startOfDay(for: ending)
    guard let first=calendar.date(byAdding:.day,value:1-count,to:today),
          let last=calendar.date(byAdding:.day,value:1,to:today) else {return []}
    let lower=Int(first.timeIntervalSince1970),upper=Int(last.timeIntervalSince1970)
    let ordered=rows.filter{$0.countsAsPlay && $0.end>lower && $0.start<upper}.sorted{$0.start<$1.start}
    var intervals=[(start:Int,end:Int)]()
    for row in ordered {
        let start=max(lower,row.start),end=min(upper,row.end)
        if let previous=intervals.last, start<=previous.end {
            intervals[intervals.count-1].end=max(previous.end,end)
        }else{intervals.append((start,end))}
    }
    var cursor=0
    return (1-count...0).compactMap { offset -> PlayDay? in
        guard let day=calendar.date(byAdding:.day,value:offset,to:today),
              let next=calendar.date(byAdding:.day,value:1,to:day) else {return nil}
        let start=Int(day.timeIntervalSince1970),stop=Int(next.timeIntervalSince1970)
        while cursor<intervals.count && intervals[cursor].end<=start {cursor+=1}
        var seconds=0,i=cursor
        while i<intervals.count && intervals[i].start<stop {
            let item=intervals[i]
            seconds+=max(0,min(stop,item.end)-max(start,item.start))
            if item.end>stop {break}
            i+=1
        }
        cursor=i
        return PlayDay(id:day,seconds:seconds)
    }
}
