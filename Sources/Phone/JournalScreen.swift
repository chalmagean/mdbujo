import SwiftUI

/// One page of the journal, edited in place.
struct JournalScreen: View {
    @ObservedObject var journal: PhoneJournal
    let chooseFolder: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var isBrowsing = false
    @State private var wantsFolder = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(journal.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .sheet(isPresented: $isBrowsing, onDismiss: {
            // The folder picker can't open until the list has closed
            if wantsFolder { chooseFolder() }
            wantsFolder = false
        }) {
            PagesScreen(journal: journal) { wantsFolder = true }
        }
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
            Button { isBrowsing = true } label: { Label("Pages", systemImage: "list.bullet") }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { journal.goToDay(offset: -1) } label: { Label("Previous Day", systemImage: "chevron.left") }
            Button("Today") { journal.open(.daily(journal.today)) }
            Button { journal.goToDay(offset: 1) } label: { Label("Next Day", systemImage: "chevron.right") }
        }
    }
}

// MARK: - Browsing

private struct PagesScreen: View {
    @ObservedObject var journal: PhoneJournal
    let chooseFolder: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(.daily(journal.today), title: "Today")
                    if journal.pages.hasFutureLog { row(.future) }
                } footer: {
                    Text("\(journal.location)\n\(journal.page.title): \(journal.pages.upload)")
                }
                section("Collections", journal.pages.collections.map(Page.collection))
                section("Months", journal.pages.months.map(Page.monthly))
                section("Days", journal.pages.days.map(Page.daily))
                Section {
                    Button("Open Another Journal…") {
                        chooseFolder()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ pages: [Page]) -> some View {
        if !pages.isEmpty {
            Section(title) { ForEach(pages, id: \.self) { row($0) } }
        }
    }

    private func row(_ page: Page, title: String? = nil) -> some View {
        Button(title ?? page.title) {
            journal.open(page)
            dismiss()
        }
        .foregroundStyle(.primary)
    }
}
