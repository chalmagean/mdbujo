import SwiftUI
import UIKit

/// Searches the journal. Results read like a page; tapping a line opens it where it was written.
struct SearchScreen: View {
    @ObservedObject var journal: PhoneJournal
    @State private var query: String
    @State private var isTyping: Bool
    @State private var results: ListingPage?
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    init(journal: PhoneJournal, query: String) {
        self.journal = journal
        _query = State(initialValue: query)
        _isTyping = State(initialValue: query.isEmpty)
    }

    /// Searches again when the words change, or the journal does.
    private struct Request: Equatable {
        let query: String
        let index: JournalStore.Index
    }

    var body: some View {
        ZStack {
            Color(Theme.named(themeID).background).ignoresSafeArea()
            if let results { ResultsPage(page: results) { journal.open($0) } }
        }
        .navigationTitle(Mentions.person(inQuery: query) ?? "Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, isPresented: $isTyping, prompt: "Search journal")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: Request(query: query, index: journal.index)) {
            guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
                results = nil
                return
            }
            // Waits for a pause in typing
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await journal.contents(of: .search(query))
            if !Task.isCancelled { results = found }
        }
    }
}

/// Everything you're waiting on others for, by person.
struct WaitingScreen: View {
    @ObservedObject var journal: PhoneJournal
    @State private var results: ListingPage?
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        ZStack {
            Color(Theme.named(themeID).background).ignoresSafeArea()
            if let results { ResultsPage(page: results) { journal.open($0) } }
        }
        .navigationTitle("Waiting")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: journal.index) {
            let found = await journal.contents(of: .waiting)
            if !Task.isCancelled { results = found }
        }
    }
}

/// A listing in the journal's own style, read-only.
struct ResultsPage: UIViewRepresentable {
    let page: ListingPage
    let open: (SearchHit) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PageTextView { context.coordinator.textView }

    func updateUIView(_ textView: PageTextView, context: Context) {
        context.coordinator.open = open
        context.coordinator.show(page)
    }

    @MainActor
    final class Coordinator: NSObject {
        let textView = PageTextView.make()
        var open: ((SearchHit) -> Void)?
        private var page: ListingPage?

        override init() {
            super.init()
            textView.isEditable = false
            textView.isSelectable = false
            textView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        }

        func show(_ page: ListingPage) {
            guard page != self.page else { return }
            self.page = page
            textView.textStorage.setAttributedString(NSAttributedString(string: page.text, attributes: Styler.baseAttributes))
            Styler.styleAll(textView.textStorage)
        }

        /// The result on the line under `point`.
        func hit(at point: CGPoint) -> SearchHit? {
            guard let page, let index = textView.character(at: point) else { return nil }
            let above = (page.text as NSString).substring(to: index)
            return page.entries[above.components(separatedBy: "\n").count - 1]
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            if let hit = hit(at: tap.location(in: textView)) { open?(hit) }
        }
    }
}
