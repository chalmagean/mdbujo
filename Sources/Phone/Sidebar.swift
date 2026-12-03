import SwiftUI

/// The journal's pages, in the panel that slides in from the left.
struct Sidebar: View {
    @ObservedObject var journal: PhoneJournal
    let open: (Page) -> Void
    let chooseFolder: () -> Void
    let openSettings: () -> Void

    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id
    private var theme: Theme { Theme.named(themeID) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    logs
                    calendar
                    section("Collections", journal.index.collections.map(Page.collection), icon: "doc.text")
                    section("Past Months", pastMonths.map(Page.monthly), icon: "calendar")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            footer
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        HStack(spacing: 12) {
            Text(journal.name.prefix(1).uppercased())
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(Color(theme.onAccent))
                .frame(width: 40, height: 40)
                .background(Color(theme.accent).gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(journal.name).font(.headline)
                Text(journal.location).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    /// Whether the open page has reached iCloud, and the way to the settings and other journals.
    private var footer: some View {
        HStack {
            Label(journal.upload.label, systemImage: uploadIcon)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer()
            footerButton("Open Another Journal", icon: "folder", action: chooseFolder)
            footerButton("Appearance", icon: "textformat.size", action: openSettings)
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
    }

    private func footerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
        }
    }

    private var uploadIcon: String {
        switch journal.upload {
        case .uploaded: return "checkmark.icloud"
        case .waiting, .uploading: return "icloud.and.arrow.up"
        case .notSaved: return "icloud"
        case .notInICloud: return "icloud.slash"
        case .failed: return "exclamationmark.icloud"
        }
    }

    // MARK: - Pages

    private var logs: some View {
        VStack(spacing: 2) {
            row("Today", icon: "sun.max.fill", tint: theme.event, page: .daily(journal.today), count: journal.index.todayTasks)
            row("Monthly Log", icon: "calendar", tint: theme.priority, page: .monthly(journal.today.yearMonth),
                count: journal.index.monthTasks)
            row("Future Log", icon: "calendar.badge.clock", tint: theme.migrated, page: .future)
        }
    }

    private var calendar: some View {
        MonthCalendarView(today: journal.today, selected: openDay, daysWithPages: Set(journal.index.days),
                          daysWithOpenTasks: Set(journal.index.openTasks.keys)) { open(.daily($0)) }
            .padding(14)
            .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var openDay: Day? {
        if case .daily(let day) = journal.page { return day }
        return nil
    }

    private var pastMonths: [YearMonth] {
        journal.index.months.filter { $0 != journal.today.yearMonth }
    }

    @ViewBuilder
    private func section(_ title: String, _ pages: [Page], icon: String) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(pages, id: \.self) { row($0.title, icon: icon, tint: theme.secondaryText, page: $0) }
            }
        }
    }

    private func row(_ title: String, icon: String, tint: UIColor, page: Page, count: Int = 0) -> some View {
        let isOpen = page == journal.page
        return Button { open(page) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color(isOpen ? theme.accent : tint))
                    .frame(width: 26)
                Text(title)
                    .fontWeight(isOpen ? .semibold : .regular)
                    .foregroundStyle(Color(theme.text))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if count > 0 {
                    Text("\(count)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(count == 1 ? "1 open task" : "\(count) open tasks")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color(theme.accent).opacity(isOpen ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
