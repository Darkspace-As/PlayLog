#if os(iOS)
import SwiftUI
import BookLogCore

/// Calendar cells use symbols in addition to color. The accessible text size
/// alternative keeps complete daily values visible without shrinking labels.
struct ReadingCalendarGrid: View {
    let month: ReadingCalendarMonth
    let firstWeekday: Int
    let selected: String?
    let choose: (String) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    private var headings: [String] {
        let symbols = Calendar(identifier: .gregorian).veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + firstWeekday - 1) % 7] }
    }

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 10) {
                ForEach(month.days.filter(\.hasRecords)) { day in
                    Button { choose(day.id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(day.id).font(.headline)
                            Text(summary(day)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(day.id == selected ? .isSelected : [])
                }
                if !month.days.contains(where: \.hasRecords) {
                    Text("本月暂无记录").foregroundStyle(.secondary)
                }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(headings.enumerated()), id: \.offset) { _, label in
                    Text(label).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                ForEach(0..<month.leadingDays, id: \.self) { _ in
                    Color.clear.frame(height: 44).accessibilityHidden(true)
                }
                ForEach(month.days) { day in
                    Button { choose(day.id) } label: {
                        VStack(spacing: 4) {
                            Text(String(day.number)).font(.body.monospacedDigit())
                                .fontWeight(day.id == selected ? .bold : .regular)
                            HStack(spacing: 3) {
                                if day.sourceSeconds != nil {
                                    Circle().fill(.tint).frame(width: 6, height: 6)
                                }
                                if day.manualSeconds != nil {
                                    RoundedRectangle(cornerRadius: 1).fill(.secondary).frame(width: 6, height: 6)
                                }
                                if day.completedRounds > 0 {
                                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                                }
                            }.frame(height: 10)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if day.id == selected {
                                RoundedRectangle(cornerRadius: 10).fill(.tint.opacity(0.16))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.id)
                    .accessibilityValue(summary(day))
                    .accessibilityIdentifier("book.calendar.day.\(day.id)")
                    .accessibilityAddTraits(day.id == selected ? .isSelected : [])
                }
            }
            HStack(spacing: 14) {
                Label("Reeden", systemImage: "circle.fill")
                Label("手工", systemImage: "square.fill")
                Label("读完", systemImage: "checkmark")
            }
            .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    private func summary(_ day: ReadingCalendarDay) -> String {
        var values = [String]()
        if let seconds = day.sourceSeconds { values.append("Reeden \(seconds) 秒") }
        if let seconds = day.manualSeconds { values.append("手工 \(seconds) 秒") }
        if day.completedRounds > 0 { values.append("读完 \(day.completedRounds) 次") }
        return values.isEmpty ? "暂无记录" : values.joined(separator: "，")
    }
}
#endif
