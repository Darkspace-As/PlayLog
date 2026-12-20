import SwiftUI

struct PlayDay: Identifiable {
    let id: Date
    let seconds: Int
}

func daily(_ rows: [Session], count: Int, ending: Date = .now) -> [PlayDay] {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: ending)
    let ordered = rows.sorted { $0.start < $1.start }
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

struct WeeklySummary: View {
    let rows: [Session]
    let message: String
    var body: some View {
        let days = daily(rows,count:7)
        let peak = max(1,days.map(\.seconds).max() ?? 1)
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("今日游玩").font(.subheadline.bold())
                Spacer()
                Text(message).font(.caption).lineLimit(1)
            }
            Text(duration(rows,since:Int(Calendar.current.startOfDay(for:.now).timeIntervalSince1970)))
                .font(.system(size:34,weight:.bold,design:.rounded)).minimumScaleFactor(0.65).lineLimit(1)
            HStack(alignment:.bottom,spacing:10) {
                ForEach(days) { day in
                    VStack(spacing:6) {
                        Capsule().fill(Calendar.current.isDateInToday(day.id) ? Color.mint : Color.white.opacity(0.43))
                            .frame(height:5+54*CGFloat(day.seconds)/CGFloat(peak))
                        Text(day.id,format:.dateTime.weekday(.narrow)).font(.caption)
                    }.accessibilityLabel("\(day.id.formatted(date:.abbreviated,time:.omitted))，\(day.seconds/60) 分钟")
                }
            }
        }.padding(.vertical,10).foregroundStyle(.white)
    }
}

struct ActivityCalendar: View {
    let rows: [Session]
    @Binding var selected: Date
    var body: some View {
        let cal = Calendar.current
        let interval = cal.dateInterval(of:.month,for:selected)!
        let last = interval.end.addingTimeInterval(-1)
        let days = daily(rows,count:cal.component(.day,from:last),ending:last)
        let sum = days.reduce(0) { $0+$1.seconds }
        VStack(alignment:.leading,spacing:14) {
            DatePicker("查看日期",selection:$selected,in:...Date.now,displayedComponents:.date)
            Text("本月 \(sum/3600) 小时 \(sum%3600/60) 分 · \(days.filter{$0.seconds>0}.count) 天活跃").bold()
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:7)) {
                ForEach(Array("一二三四五六日"),id:\.self) { Text(String($0)).font(.caption).foregroundStyle(.secondary) }
                ForEach(0..<((cal.component(.weekday,from:interval.start)+5)%7),id:\.self) { _ in Color.clear }
                ForEach(days) { day in
                    Button { selected = day.id } label: {
                        Text(String(cal.component(.day,from:day.id))).font(.caption.bold())
                            .frame(maxWidth:.infinity,minHeight:32)
                            .background(Color.indigo.opacity(day.seconds == 0 ? 0.05 : min(0.55,0.15+Double(day.seconds)/36000)),in:.rect(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).stroke(cal.isDate(day.id,inSameDayAs:selected) ? Color.indigo : .clear,lineWidth:2))
                    }.buttonStyle(.plain).disabled(day.id > .now)
                }
            }
        }.padding(.vertical,8)
    }
}
