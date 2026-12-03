import SwiftUI

/// One page of the journal, edited in place, with the sidebar sliding in over it.
struct JournalScreen: View {
    @ObservedObject var journal: PhoneJournal
    let chooseFolder: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var isSidebarOpen = false
    @State private var isChoosingLook = false
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id
    /// How far a finger has dragged the sidebar.
    @GestureState private var drag: CGFloat = 0

    private let sidebarWidth: CGFloat = 320
    private var theme: Theme { Theme.named(themeID) }

    /// How much of the sidebar shows.
    private var revealed: CGFloat {
        min(max((isSidebarOpen ? sidebarWidth : 0) + drag, 0), sidebarWidth)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            NavigationStack {
                content
                    .background(Color(theme.background).ignoresSafeArea())
                    .navigationTitle(journal.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { toolbar }
                    .navigationDestination(item: $journal.listing) { listing in
                        switch listing {
                        case .search(let query): SearchScreen(journal: journal, query: query)
                        case .waiting: WaitingScreen(journal: journal)
                        }
                    }
            }
            .accessibilityHidden(isSidebarOpen)

            // Swiping in from the edge opens the sidebar; over a listing it goes back
            Color.clear
                .frame(width: 16)
                .contentShape(Rectangle())
                .gesture(sidebarDrag)
                .allowsHitTesting(journal.listing == nil)
                .accessibilityHidden(true)

            Color.black
                .opacity(0.3 * revealed / sidebarWidth)
                .ignoresSafeArea()
                .allowsHitTesting(isSidebarOpen)
                .onTapGesture { isSidebarOpen = false }
                .gesture(sidebarDrag)
                .accessibilityHidden(true)

            sidebar
        }
        .animation(.snappy(duration: 0.28), value: revealed)
        .sheet(isPresented: $isChoosingLook) { AppearanceScreen() }
        .alert("Something went wrong", isPresented: isPresent($journal.errorMessage)) {
            Button("OK") {}
        } message: {
            Text(journal.errorMessage ?? "")
        }
        // Saves on the way out, and keeps up with other devices while on screen
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                await journal.save()
                return
            }
            while !Task.isCancelled {
                await journal.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        Sidebar(journal: journal) { page in
            isSidebarOpen = false
            if page != journal.page { journal.open(page) }
        } show: { listing in
            isSidebarOpen = false
            journal.listing = listing
        } chooseFolder: {
            isSidebarOpen = false
            chooseFolder()
        } openSettings: {
            isSidebarOpen = false
            isChoosingLook = true
        }
        .frame(width: sidebarWidth)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 28,
                                   topTrailingRadius: 28, style: .continuous)
                .fill(Color(theme.sidebar))
                .shadow(color: .black.opacity(revealed > 0 ? 0.2 : 0), radius: 20)
                .ignoresSafeArea()
        }
        .offset(x: revealed - sidebarWidth)
        .simultaneousGesture(sidebarDrag)
        .accessibilityHidden(!isSidebarOpen)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { isSidebarOpen = false }
    }

    private var sidebarDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in
                // Scrolling the list up and down mustn't move the sidebar
                if abs(value.translation.width) > abs(value.translation.height) { drag = value.translation.width }
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let end = (isSidebarOpen ? sidebarWidth : 0) + value.predictedEndTranslation.width
                setSidebar(open: end > sidebarWidth / 2)
            }
    }

    private func setSidebar(open: Bool) {
        if open { journal.hideKeyboard?() }
        isSidebarOpen = open
    }

    // MARK: - Page

    @ViewBuilder
    private var content: some View {
        switch journal.status {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            PageEditor(journal: journal)
        case .unavailable:
            ContentUnavailableView("Can't read this page yet", systemImage: "icloud.and.arrow.down",
                                   description: Text("It opens once iCloud has downloaded it."))
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { setSidebar(open: true) } label: { Label("Pages", systemImage: "line.3.horizontal") }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { journal.goToDay(offset: -1) } label: { Label("Previous Day", systemImage: "chevron.left") }
            Button("Today") { journal.open(.daily(journal.today)) }
            Button { journal.goToDay(offset: 1) } label: { Label("Next Day", systemImage: "chevron.right") }
        }
    }
}
