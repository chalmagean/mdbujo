import AppKit
import SwiftUI

/// One window: either a journal, or the welcome screen to pick one.
struct JournalWindow: View {
    @Binding var path: String?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let path {
                JournalView(root: URL(fileURLWithPath: path))
                    .background(JournalWindowTracker(path: path))
                    .id(path)
            } else {
                WelcomeView { root in path = root.path }
            }
        }
        .themedWindow()
        .onAppear {
            // The launch window already shows the backmost journal open at quit (the window
            // group's default value); the others open after it, each landing in front
            for other in WindowSession.takeRemainingLaunchPaths() {
                openWindow(id: "journal", value: Optional(other))
            }
        }
    }
}

struct JournalView: View {
    @StateObject private var model: JournalModel
    @Environment(\.controlActiveState) private var controlActiveState
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id
    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    init(root: URL) {
        _model = StateObject(wrappedValue: JournalModel(root: root))
    }

    var body: some View {
        let theme = Theme.named(themeID)
        NavigationSplitView {
            SidebarView(model: model)
                .themed(.sidebar)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 520)
        } detail: {
            EditorView(model: model)
                .frame(minWidth: 420)
                .toolbar { toolbar }
        }
        .tint(Color(theme.accent))
        // The window behind the toolbar and around the columns takes the page colour
        .containerBackground(theme.isSystem ? AnyShapeStyle(.windowBackground) : AnyShapeStyle(Color(theme.background)),
                             for: .window)
        .navigationTitle(model.name)
        .navigationSubtitle(model.page.title)
        .focusedSceneObject(model)
        .sheet(item: $model.pendingSchedule) { pending in
            ScheduleSheet(model: model, pending: pending)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onReceive(ticker) { _ in model.tick() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.tick()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            model.flush()
        }
        .onDisappear { model.flush() }
        // The journal window you're in becomes the default target for quick capture
        .onChange(of: controlActiveState, initial: true) { _, state in
            if state == .key { RecentJournals.add(model.store.root) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.goToDay(offset: -1) } label: { Label("Previous Day", systemImage: "chevron.left") }
                .help("Previous day (⌥⌘←)")
            Button { model.goToday() } label: { Text("Today") }
                .help("Today (⌘T)")
            Button { model.goToDay(offset: 1) } label: { Label("Next Day", systemImage: "chevron.right") }
                .help("Next day (⌥⌘→)")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.revealInFinder() } label: { Label("Show in Finder", systemImage: "folder") }
                .help("Show this page in Finder")
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @ObservedObject var model: JournalModel
    @State private var newCollectionName = ""
    @State private var renaming: String?
    @State private var renameText = ""
    @State private var deleting: String?
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        Group {
            if !model.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                searchResults
            } else if model.isShowingWaiting {
                waitingList
            } else {
                index
            }
        }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search journal")
        .safeAreaInset(edge: .bottom) { calendar }
        .alert("New Collection", isPresented: $model.isCreatingCollection) {
            TextField("Name", text: $newCollectionName)
            Button("Create") { model.createCollection(named: newCollectionName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A collection is a page for a topic, like “Ideas” or “Reading list”.")
        }
        .alert("Rename Collection", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let renaming { model.renameCollection(renaming, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deleting ?? "")”?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Collection", role: .destructive) { if let deleting { model.deleteCollection(deleting) } }
        } message: {
            Text("The Markdown file will be deleted.")
        }
        .onChange(of: model.isCreatingCollection) { _, creating in
            if creating { newCollectionName = "" }
        }
    }

    private var selection: Binding<Page?> {
        Binding(get: { model.page }, set: { if let page = $0, page != model.page { model.open(page) } })
    }

    private var index: some View {
        List(selection: selection) {
            Section {
                row("Today", systemImage: "sun.max", page: .daily(model.today),
                    count: model.todayTaskCount)
                    .help(taskCountHelp(model.todayTaskCount, on: "today"))
                row("Monthly Log", systemImage: "calendar", page: .monthly(model.today.yearMonth),
                    count: model.monthTaskCount)
                    .help(taskCountHelp(model.monthTaskCount, on: "in this month's log"))
                row("Future Log", systemImage: "calendar.badge.clock", page: .future)
                Button { model.isShowingWaiting = true } label: {
                    HStack {
                        Label("Waiting", systemImage: "hourglass")
                        Spacer()
                        if model.waitingCount > 0 {
                            Text("\(model.waitingCount)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Everything you're waiting on others for (~)")
            }

            Section {
                ForEach(model.collections, id: \.self) { name in
                    row(name, systemImage: "doc.text", page: .collection(name))
                        .contextMenu {
                            Button("Rename…") { renameText = name; renaming = name }
                            Button("Delete…", role: .destructive) { deleting = name }
                        }
                }
                Button {
                    newCollectionName = ""
                    model.isCreatingCollection = true
                } label: {
                    Label("New Collection", systemImage: "plus")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } header: {
                Text("Collections")
            }

            if !model.people.isEmpty {
                Section("People") {
                    ForEach(model.people, id: \.self) { person in
                        Button { model.showMentions(of: person.name) } label: {
                            HStack {
                                Label(person.name, systemImage: "person")
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Everything that mentions \(person.name)")
                    }
                }
            }

            Section("Daily Log") {
                ForEach(groupedDays, id: \.month) { group in
                    DisclosureGroup {
                        ForEach(group.days, id: \.self) { day in
                            dayRow(day).tag(Page.daily(day))
                        }
                    } label: {
                        // A collapsed month still shows that it has tasks left to migrate
                        HStack {
                            Text(group.month.title)
                            Spacer()
                            let open = group.days.reduce(0) { $0 + (model.openTaskCounts[$1] ?? 0) }
                            if open > 0 { OpenTasksPill(count: open) }
                        }
                    }
                }
            }

            let pastMonths = model.months.filter { $0 != model.today.yearMonth }
            if !pastMonths.isEmpty {
                Section("Monthly Logs") {
                    ForEach(pastMonths, id: \.self) { month in
                        row(month.title, systemImage: "calendar", page: .monthly(month))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ title: String, systemImage: String, page: Page, count: Int = 0) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .tag(page)
    }

    private func taskCountHelp(_ count: Int, on place: String) -> String {
        count == 1 ? "1 open task \(place)" : "\(count) open tasks \(place)"
    }

    private func dayRow(_ day: Day) -> some View {
        HStack {
            Text(day.shortTitle)
            Spacer()
            if day > model.today {
                Image(systemName: "clock").foregroundStyle(.secondary).font(.caption)
            }
            if let open = model.openTaskCounts[day] {
                OpenTasksPill(count: open)
            }
        }
    }

    private var groupedDays: [(month: YearMonth, days: [Day])] {
        let groups = Dictionary(grouping: model.days, by: \.yearMonth)
        return groups.keys.sorted(by: >).map { (month: $0, days: groups[$0]!.sorted(by: >)) }
    }

    private var searchResults: some View {
        List {
            if model.searchResults.isEmpty {
                Text("No matches").foregroundStyle(.secondary)
            }
            if model.searchedPerson != nil {
                // Mentions of a person: one section per page that mentions them
                ForEach(hitsByPage, id: \.page) { group in
                    Section(group.page.title) {
                        ForEach(group.hits, id: \.self) { hit in
                            hitButton(hit, showsPage: false)
                        }
                    }
                }
            } else {
                ForEach(model.searchResults, id: \.self) { hit in
                    hitButton(hit, showsPage: true)
                }
            }
        }
        .listStyle(.sidebar)
    }

    /// Open waiting entries, a section per person; clicking one opens its page at that line.
    private var waitingList: some View {
        List {
            Section {
                if model.waiting.isEmpty {
                    Text("Nothing to wait for. Mark an entry with ~ (⌘4) when it's in someone else's hands.")
                        .foregroundStyle(.secondary)
                        // Sidebar rows truncate to one line by default; let the hint wrap
                        .lineLimit(nil)
                        .lineSpacing(3)
                        .padding(.vertical, 4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                // The whole "< Waiting" row is the back button, not just the chevron glyph
                Button { model.isShowingWaiting = false } label: {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Waiting")
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back to the pages")
            }

            ForEach(model.waiting, id: \.person) { group in
                Section {
                    ForEach(group.entries, id: \.self) { hit in
                        hitButton(hit, showsPage: false)
                    }
                } header: {
                    if let person = group.person {
                        Button { model.showMentions(of: person) } label: {
                            Label(person, systemImage: "person")
                        }
                        .buttonStyle(.plain)
                        .help("Everything that mentions \(person)")
                    } else {
                        Text("No one mentioned")
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    /// Search results grouped by page, pages in search order.
    private var hitsByPage: [(page: Page, hits: [SearchHit])] {
        var groups: [(page: Page, hits: [SearchHit])] = []
        for hit in model.searchResults {
            if groups.last?.page == hit.page {
                groups[groups.count - 1].hits.append(hit)
            } else {
                groups.append((page: hit.page, hits: [hit]))
            }
        }
        return groups
    }

    private func hitButton(_ hit: SearchHit, showsPage: Bool) -> some View {
        Button {
            model.open(hit.page, revealing: hit.lineIndex)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.line.trimmingCharacters(in: .whitespaces))
                    .lineLimit(2)
                if showsPage {
                    Text(hit.page.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A month calendar for jumping to any day; it fills the sidebar's width.
    private var calendar: some View {
        VStack(spacing: 0) {
            Divider()
            MonthCalendarView(today: model.today,
                              selected: model.currentDay,
                              daysWithPages: Set(model.days),
                              daysWithOpenTasks: Set(model.openTaskCounts.keys)) { day in
                if model.page != .daily(day) { model.open(.daily(day)) }
            }
            .padding(12)
        }
        .background(calendarBackground)
    }

    /// The bar material under System; the sidebar colour under any other theme.
    private var calendarBackground: AnyShapeStyle {
        let theme = Theme.named(themeID)
        return theme.isSystem ? AnyShapeStyle(.bar) : AnyShapeStyle(Color(theme.sidebar))
    }
}

/// A red count of tasks still to migrate.
struct OpenTasksPill: View {
    let count: Int
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        Text("\(count)")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color(Theme.named(themeID).priority)))
            .help(count == 1 ? "1 task to migrate" : "\(count) tasks to migrate")
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    let onOpen: (URL) -> Void
    @State private var recents = RecentJournals.all

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("• × > < ○ –")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("MDBujo")
                    .font(.largeTitle.bold())
                Text("A bullet journal in plain Markdown files.")
                    .foregroundStyle(.secondary)
            }

            Button {
                if let root = RecentJournals.chooseFolder() { onOpen(root) }
            } label: {
                Label("Open Journal Folder…", systemImage: "folder")
                    .padding(.horizontal, 8)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)

            Text("Pick the folder to keep the journal in.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent").font(.headline)
                    ForEach(recents, id: \.self) { root in
                        Button { onOpen(root) } label: {
                            HStack {
                                Image(systemName: "book.closed")
                                VStack(alignment: .leading) {
                                    Text(JournalModel.displayName(for: root))
                                    Text(root.path).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Remove from Recents") {
                                RecentJournals.remove(root)
                                recents = RecentJournals.all
                            }
                        }
                    }
                }
                .frame(maxWidth: 420)
            }
        }
        .padding(40)
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity)
        .themed()
    }
}

// MARK: - Scheduling

struct ScheduleSheet: View {
    @ObservedObject var model: JournalModel
    let pending: PendingSchedule

    enum Kind: String, CaseIterable { case day = "Day", month = "Month" }
    @State private var kind: Kind = .day
    @State private var date = Date().addingTimeInterval(86_400)
    @State private var month: YearMonth?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Schedule").font(.title2.bold())
            VStack(alignment: .leading, spacing: 4) {
                ForEach(pending.lines, id: \.self) { Text($0).lineLimit(1) }
            }
            .foregroundStyle(.secondary)

            Picker("", selection: $kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if kind == .day {
                DatePicker("Day", selection: $date, in: Date().addingTimeInterval(86_400)..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
            } else {
                Picker("Month", selection: $month) {
                    ForEach(upcomingMonths, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                Text("This month goes to the monthly log; later months go to the future log.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.pendingSchedule = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Schedule") { model.confirmSchedule(pending, to: target) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 340)
        .themed()
        .onAppear { month = upcomingMonths.dropFirst().first }
    }

    private var upcomingMonths: [YearMonth] {
        (0..<18).map { model.today.yearMonth.adding(months: $0) }
    }

    private var target: ScheduleTarget {
        switch kind {
        case .day: return .day(Day(date: date))
        case .month: return .month(month ?? model.today.yearMonth.adding(months: 1))
        }
    }
}
