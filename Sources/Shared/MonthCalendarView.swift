import SwiftUI

/// A month calendar that fills its width: day cells grow with the sidebar.
/// Shows today, the open day, which days already have a page, and which still have tasks to migrate.
struct MonthCalendarView: View {
    let today: Day
    let selected: Day?
    let daysWithPages: Set<Day>
    let daysWithOpenTasks: Set<Day>
    let onSelect: (Day) -> Void

    @State private var month: YearMonth

    init(today: Day, selected: Day?, daysWithPages: Set<Day>, daysWithOpenTasks: Set<Day>,
         onSelect: @escaping (Day) -> Void) {
        self.today = today
        self.selected = selected
        self.daysWithPages = daysWithPages
        self.daysWithOpenTasks = daysWithOpenTasks
        self.onSelect = onSelect
        _month = State(initialValue: (selected ?? today).yearMonth)
    }

    private let firstWeekday = Calendar.current.firstWeekday
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        VStack(spacing: 8) {
            header
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(weekdayLabels, id: \.self) { label in
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(0..<month.leadingBlankDays(firstWeekday: firstWeekday), id: \.self) { _ in
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
                ForEach(month.days, id: \.self) { day in
                    Button { onSelect(day) } label: {
                        DayCell(day: day,
                                isToday: day == today,
                                isSelected: day == selected,
                                hasPage: daysWithPages.contains(day),
                                hasOpenTasks: daysWithOpenTasks.contains(day))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        // Follow the open day into other months (e.g. after Previous/Next Day)
        .onChange(of: selected) { _, day in
            if let day, day.yearMonth != month { month = day.yearMonth }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(month.title)
                .font(.headline)
            Spacer()
            Button { month = month.adding(months: -1) } label: { Image(systemName: "chevron.left") }
                .help("Previous month")
            Button("Today") {
                month = today.yearMonth
                onSelect(today)
            }
            .help("Go to today")
            Button { month = month.adding(months: 1) } label: { Image(systemName: "chevron.right") }
                .help("Next month")
        }
        .buttonStyle(.borderless)
    }

    /// "Mo Tu We…" starting on the user's first day of the week.
    private var weekdayLabels: [String] {
        let symbols = Calendar.current.veryShortWeekdaySymbols.count == 7
            ? Calendar.current.shortWeekdaySymbols.map { String($0.prefix(2)) }
            : ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
        let start = firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }
}

private struct DayCell: View {
    let day: Day
    let isToday: Bool
    let isSelected: Bool
    let hasPage: Bool
    let hasOpenTasks: Bool

    @State private var isHovered = false
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        let theme = Theme.named(themeID)
        let accent = Color(theme.accent)
        let onAccent = Color(theme.onAccent)
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            ZStack {
                // Open day: filled; hover: faint
                Circle()
                    .fill(isSelected ? AnyShapeStyle(accent) : AnyShapeStyle(.primary.opacity(isHovered ? 0.08 : 0)))
                // Today: a ring
                if isToday && !isSelected {
                    Circle().strokeBorder(accent, lineWidth: 1.5)
                }
                Text("\(day.day)")
                    // Grows a little with the cell, but stays at normal text size on wide sidebars
                    .font(.system(size: min(14, max(11, size * 0.38)), weight: isToday || isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? AnyShapeStyle(onAccent) : isToday ? AnyShapeStyle(accent) : AnyShapeStyle(.primary))
                let mark = min(5, max(3, size * 0.09))
                if hasOpenTasks {
                    // Tasks left to migrate: a red pill
                    Capsule()
                        .fill(Color(theme.priority))
                        .overlay(Capsule().strokeBorder(onAccent, lineWidth: isSelected ? 1 : 0))
                        .frame(width: mark * 3, height: mark + 1)
                        .offset(y: min(14, size * 0.3))
                } else if hasPage {
                    // Days that already have a page get a dot
                    Circle()
                        .fill(isSelected ? AnyShapeStyle(onAccent) : AnyShapeStyle(.secondary))
                        .frame(width: mark, height: mark)
                        .offset(y: min(14, size * 0.3))
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}
