import SwiftUI

/// The journal's pages, in the panel that slides in from the left.
struct Sidebar: View {
    @ObservedObject var journal: PhoneJournal
    let open: (Page) -> Void
    let show: (PhoneJournal.Listing) -> Void
    let chooseFolder: () -> Void
    let openSettings: () -> Void

    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id
    private var theme: Theme { Theme.named(themeID) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VStack(spacing: 16) {
                        searchField
                        logs
                    }
                    calendar
                    collections
                    people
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

    /// Looks like a search field; tapping it opens the search screen.
    private var searchField: some View {
        Button { show(.search("")) } label: {
            Label("Search", systemImage: "magnifyingglass")
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var logs: some View {
        VStack(spacing: 0) {
            row("Today", icon: "sun.max.fill", tint: theme.event, page: .daily(journal.today), count: journal.index.todayTasks)
            row("Monthly Log", icon: "calendar", tint: theme.priority, page: .monthly(journal.today.yearMonth),
                count: journal.index.monthTasks)
            row("Future Log", icon: "calendar.badge.clock", tint: theme.migrated, page: .future)
            row("Waiting", icon: "hourglass", tint: theme.tag, count: journal.index.waiting, softTint: .teal) {
                show(.waiting)
            }
        }
    }

    /// Each collection, with a soft count of its open tasks as a gentle reminder.
    @ViewBuilder
    private var collections: some View {
        if !journal.index.collections.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading("Collections")
                ForEach(journal.index.collections, id: \.self) { name in
                    let page = Page.collection(name)
                    row(page.title, icon: "doc.text", tint: theme.secondaryText, isOpen: page == journal.page,
                        count: journal.index.collectionTasks[name] ?? 0, softTint: .indigo) { open(page) }
                }
            }
        }
    }

    private var calendar: some View {
        MonthCalendarView(today: journal.today, selected: openDay, daysWithPages: Set(journal.index.days),
                          daysWithOpenTasks: Set(journal.index.openTasks.keys)) { open(.daily($0)) }
            .padding(8)
            .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var openDay: Day? {
        if case .daily(let day) = journal.page { return day }
        return nil
    }

    private var pastMonths: [YearMonth] {
        journal.index.months.filter { $0 != journal.today.yearMonth }
    }

    /// Everyone mentioned with an @; a name lists the lines that mention them.
    @ViewBuilder
    private var people: some View {
        if !journal.index.people.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading("People")
                ForEach(journal.index.people, id: \.self) { person in
                    row(person.name, icon: "person", tint: theme.secondaryText) { show(.search(Mentions.written(person.name))) }
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func section(_ title: String, _ pages: [Page], icon: String) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading(title)
                ForEach(pages, id: \.self) { row($0.title, icon: icon, tint: theme.secondaryText, page: $0) }
            }
        }
    }

    private func row(_ title: String, icon: String, tint: UIColor, page: Page, count: Int = 0) -> some View {
        row(title, icon: icon, tint: tint, isOpen: page == journal.page, count: count) { open(page) }
    }

    /// `softTint` shows the count as a soft tinted pill, a reminder rather than an alarm.
    private func row(_ title: String, icon: String, tint: UIColor, isOpen: Bool = false, count: Int = 0,
                     softTint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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
                        .font(softTint == nil ? .subheadline : .footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(softTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                        .padding(.horizontal, softTint == nil ? 0 : 8)
                        .padding(.vertical, softTint == nil ? 0 : 2)
                        .background(Capsule().fill((softTint ?? .clear).opacity(0.16)))
                        .accessibilityLabel(count == 1 ? "1 open task" : "\(count) open tasks")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(Color(theme.accent).opacity(isOpen ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
