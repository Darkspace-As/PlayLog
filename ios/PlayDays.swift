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

/// Calendar structure has no SwiftUI dependency; preserve actual day boundaries,
/// Monday-first alignment and leap years instead of relying on List cell layout.
struct ActivityMonth {
    let days: [PlayDay]
    let leading: Int
    var weekCount: Int { (leading + days.count + 6) / 7 }
    init(rows:[Session],selected:Date,calendar:Calendar = .current) {
        guard let interval=calendar.dateInterval(of:.month,for:selected),
              let range=calendar.range(of:.day,in:.month,for:selected) else {
            days=[];leading=0;return
        }
        leading=(calendar.component(.weekday,from:interval.start)+5)%7
        days=daily(rows,count:range.count,ending:interval.end.addingTimeInterval(-1),calendar:calendar)
    }
    func day(at index:Int)->PlayDay? {
        let offset=index-leading
        return days.indices.contains(offset) ? days[offset] : nil
    }
}


/// The monthly recap uses real, clipped intervals, not cumulative platform
/// minutes. Day totals use the same union algorithm as the annual report.
struct MonthlyPlaySnapshot {
    let days:[PlayDay]
    let sessions:[Session]
    let calendar:Calendar
    var seconds:Int {days.reduce(0){$0+$1.seconds}}
    var active:Int {days.filter{$0.seconds>0}.count}
    var peakDay:PlayDay? {
        days.filter{$0.seconds>0}.sorted{
            $0.seconds==$1.seconds ? $0.id<$1.id:$0.seconds>$1.seconds
        }.first
    }
    init(rows:[Session],selected:Date,calendar:Calendar = .current) {
        self.calendar=calendar
        guard let interval=calendar.dateInterval(of:.month,for:selected),
              let range=calendar.range(of:.day,in:.month,for:selected) else {
            days=[];sessions=[];return
        }
        days=daily(rows,count:range.count,ending:interval.end.addingTimeInterval(-1),calendar:calendar)
        sessions=Self.clipped(rows,start:interval.start,end:interval.end)
    }
    func sessions(on day:Date)->[Session] {
        let start=calendar.startOfDay(for:day)
        guard days.contains(where:{$0.id==start}),
              let end=calendar.date(byAdding:.day,value:1,to:start) else{return []}
        return Self.clipped(sessions,start:start,end:end)
    }
    private static func clipped(_ rows:[Session],start:Date,end:Date)->[Session] {
        let lower=Int(start.timeIntervalSince1970),upper=Int(end.timeIntervalSince1970)
        return rows.filter(\.countsAsPlay).compactMap { row -> Session? in
            var value=row
            value.start=max(lower,row.start);value.end=min(upper,row.end)
            return value.end>value.start ? value:nil
        }.sorted{$0.start==$1.start ? $0.id<$1.id:$0.start>$1.start}
    }
}
