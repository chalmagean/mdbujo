import AppKit
import Combine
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
    @FocusState private var isSearchFocused: Bool
    private let ticker = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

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
            Group {
                switch model.listing {
                case .waiting:
                    ListingView(model: model, page: .waiting(model.waiting))
                case .search:
                    ListingView(model: model, page: .search(model.searchText, hits: model.searchResults))
                case nil where model.isUnavailable:
                    ContentUnavailableView("Can't read this page yet", systemImage: "icloud.and.arrow.down",
                                           description: Text("If the journal is in iCloud, it opens once it's downloaded."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case nil:
                    EditorView(model: model)
                }
            }
            .frame(minWidth: 420)
            .toolbar { toolbar }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search journal")
        .searchFocused($isSearchFocused)
        .onChange(of: model.isSearchFocused) { _, focused in isSearchFocused = focused }
        .onChange(of: isSearchFocused) { _, focused in model.isSearchFocused = focused }
        .tint(Color(theme.accent))
        // The window behind the toolbar and around the columns takes the page colour
        .containerBackground(theme.isSystem ? AnyShapeStyle(.windowBackground) : AnyShapeStyle(Color(theme.background)),
                             for: .window)
        // The journal's name heads the sidebar, so the title bar stays empty; the window keeps
        // the name for the Window menu
        .navigationTitle(model.name)
        .toolbar(removing: .title)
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
        // Without a title to fill the toolbar, the search field would sit right beside the buttons
        ToolbarSpacer(.flexible)
    }
}

// MARK: - Listings

/// Lines from across the journal (waiting entries, search results) shown as a read-only page,
/// styled like every other page. Clicking a line opens its page there; clicking an @mention
/// lists everything about that person; a "→ date" opens that page.
struct ListingView: NSViewRepresentable {
    @ObservedObject var model: JournalModel
    let page: ListingPage

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let (scrollView, textView) = BujoTextView.makePage()
        textView.isEditable = false
        textView.delegate = context.coordinator
        context.coordinator.textView = textView
        context.coordinator.show(page)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.model = model
        if page != context.coordinator.shown { context.coordinator.show(page) }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var model: JournalModel
        weak var textView: BujoTextView?
        private(set) var shown: ListingPage?

        init(model: JournalModel) {
            self.model = model
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(appearanceSettingsChanged),
                                                   name: .appearanceSettingsChanged, object: nil)
        }

        @objc private func appearanceSettingsChanged() {
            textView?.appearanceSettingsChanged()
        }

        /// Puts the page's text in the view, styled, with each entry line opening its source.
        @MainActor
        func show(_ page: ListingPage) {
            guard let textView, let storage = textView.textStorage else { return }
            shown = page
            storage.setAttributedString(NSAttributedString(string: page.text, attributes: Styler.baseAttributes))
            Styler.styleAll(storage)
            textView.lineActions = page.entries.mapValues { hit in
                { [weak self] in self?.model.open(hit.page, revealing: hit.lineIndex) }
            }
        }

        /// Links work as in the editor: an @mention lists the person, a "→ date" opens that page.
        @MainActor
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL else { return false }
            switch url.scheme {
            case Styler.personScheme:
                model.showMentions(of: Styler.target(of: url))
            case Styler.scheduleTargetScheme:
                guard let target = ScheduleTarget(label: Styler.target(of: url)) else { return false }
                model.open(target)
            default:
                return false
            }
            return true
        }
    }
}

// MARK: - Sidebar

/// A row the sidebar can highlight: a page, or the Waiting list.
enum SidebarItem: Hashable {
    case page(Page)
    case waiting
    /// A person's mentions, by their name's key (see `Mentions.key`).
    case person(String)
}

struct SidebarView: View {
    @ObservedObject var model: JournalModel
    @State private var newCollectionName = ""
    @State private var renaming: String?
    @State private var renameText = ""
    @State private var deleting: String?
    /// Months open in the Daily Log; all start collapsed.
    @State private var expandedMonths: Set<YearMonth> = []
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        index
        .safeAreaInset(edge: .top, spacing: 0) { journalName }
        .safeAreaInset(edge: .bottom) { calendar }
        .alert("New Collection", isPresented: $model.isCreatingCollection) {
            TextField("Name", text: $newCollectionName)
            Button("Create") { model.createCollection(named: newCollectionName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A page for any topic: a list, notes, or an explanation of a concept.")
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

    /// What the sidebar highlights: the open page, or the listing shown in its place
    /// (nothing for a search that isn't a person's mentions).
    private var selection: Binding<SidebarItem?> {
        Binding(
            get: {
                switch model.listing {
                case .waiting: return .waiting
                case .search: return model.searchedPerson.map { .person(Mentions.key($0)) }
                case nil: return .page(model.page)
                }
            },
            set: { item in
                switch item {
                case .waiting:
                    if model.listing != .waiting { model.showWaiting() }
                case .person(let key):
                    guard let person = model.people.first(where: { Mentions.key($0.name) == key }) else { return }
                    model.showMentions(of: person.name)
                case .page(let page):
                    // Picking the page that's open under a listing still has to bring it back
                    if page != model.page || model.listing != nil { model.open(page) }
                case nil:
                    break
                }
            })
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
                row("Waiting", systemImage: "hourglass", item: .waiting, count: model.waitingCount,
                    tint: .teal)
                    .help("Everything you're waiting on others for (~)")
            }

            Section {
                ForEach(model.collections, id: \.self) { name in
                    row(name, systemImage: "doc.text", page: .collection(name),
                        count: model.collectionTaskCounts[name] ?? 0, tint: .indigo)
                        .help(taskCountHelp(model.collectionTaskCounts[name] ?? 0, on: "in \(name)"))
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
                        row(person.name, systemImage: "person", item: .person(Mentions.key(person.name)))
                            .help("Everything that mentions \(person.name)")
                    }
                }
            }

            Section("Daily Log") {
                ForEach(groupedDays, id: \.month) { group in
                    monthRow(group.month, days: group.days)
                    if expandedMonths.contains(group.month) {
                        ForEach(group.days, id: \.self) { day in
                            dayRow(day).tag(SidebarItem.page(.daily(day)))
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
        row(title, systemImage: systemImage, item: .page(page), count: count)
    }

    private func row(_ title: String, systemImage: String, page: Page, count: Int = 0, tint: Color) -> some View {
        row(title, systemImage: systemImage, item: .page(page), count: count, tint: tint)
    }

    /// A row whose count shows as a soft tinted pill (a gentle reminder) when `tint` is given.
    private func row(_ title: String, systemImage: String, item: SidebarItem, count: Int = 0,
                     tint: Color? = nil) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            if count > 0, let tint {
                SoftCountPill(count: count, tint: tint)
            } else if count > 0 {
                Text("\(count)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .tag(item)
    }

    private func taskCountHelp(_ count: Int, on place: String) -> String {
        count == 1 ? "1 open task \(place)" : "\(count) open tasks \(place)"
    }

    /// A month in the Daily Log: its chevron sits in the icon column like every other row's icon.
    /// A collapsed month still shows that it has tasks left to migrate.
    private func monthRow(_ month: YearMonth, days: [Day]) -> some View {
        let isExpanded = expandedMonths.contains(month)
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                if isExpanded { expandedMonths.remove(month) } else { expandedMonths.insert(month) }
            }
        } label: {
            HStack {
                Label(month.title, systemImage: isExpanded ? "chevron.down" : "chevron.right")
                Spacer()
                let open = days.reduce(0) { $0 + (model.openTaskCounts[$1] ?? 0) }
                if open > 0 { OpenTasksPill(count: open) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func dayRow(_ day: Day) -> some View {
        HStack {
            // An invisible icon, so the day lines up under its month's name
            Label { Text(day.shortTitle) } icon: { Image(systemName: "chevron.right").hidden() }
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

    /// The journal's name, heading the sidebar; hovering shows the folder it lives in.
    private var journalName: some View {
        Text(model.name)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .help(model.store.root.path)
    }

    /// A month calendar for jumping to any day; it fills the sidebar's width.
    private var calendar: some View {
        VStack(spacing: 0) {
            Divider()
            MonthCalendarView(today: model.today,
                              selected: model.currentDay,
                              daysWithPages: Set(model.days),
                              daysWithOpenTasks: Set(model.openTaskCounts.keys)) { day in
                if model.page != .daily(day) || model.listing != nil { model.open(.daily(day)) }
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

/// A quiet reminder count: a soft tint behind tinted digits, never the red of tasks to migrate.
struct SoftCountPill: View {
    let count: Int
    let tint: Color

    var body: some View {
        Text("\(count)")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(tint.opacity(0.16)))
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    let onOpen: (URL) -> Void
    @State private var recents = RecentJournals.all

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("□ × > < ○ –")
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
