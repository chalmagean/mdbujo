import SwiftUI
import UniformTypeIdentifiers

@main
struct PhoneApp: App {
    @StateObject private var library = Library()

    var body: some Scene {
        WindowGroup { RootView(library: library) }
    }
}

/// Remembers the journal folder you picked, and keeps access to it between launches.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var journal: PhoneJournal?
    /// A picked folder that isn't a journal yet, waiting for you to confirm.
    @Published var newFolder: URL?
    @Published var errorMessage: String?

    private static let key = "journalBookmark"

    init() {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.key) else { return }
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
              folder.startAccessingSecurityScopedResource() else {
            errorMessage = "The journal folder can't be opened any more. Choose it again."
            return
        }
        if isStale { try? remember(folder) }
        journal = PhoneJournal(root: folder)
    }

    func choose(_ folder: URL) {
        guard folder.startAccessingSecurityScopedResource() else {
            errorMessage = "\(folder.lastPathComponent) can't be opened."
            return
        }
        // Opening a journal adds pages to its folder: don't do that to a folder picked by mistake
        if JournalStore(root: folder).isJournal { open(folder) } else { newFolder = folder }
    }

    /// Opens a folder that's already accessible.
    func open(_ folder: URL) {
        do {
            try remember(folder)
        } catch {
            errorMessage = "You'll have to choose the folder again next time: \(error.localizedDescription)"
        }
        journal = PhoneJournal(root: folder)
    }

    private func remember(_ folder: URL) throws {
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: Self.key)
    }
}

struct RootView: View {
    @ObservedObject var library: Library
    @State private var isChoosing = false
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    var body: some View {
        Group {
            if let journal = library.journal {
                JournalScreen(journal: journal) { isChoosing = true }
                    .id(ObjectIdentifier(journal))
            } else {
                ContentUnavailableView {
                    Label("Open your journal", systemImage: "book.closed")
                } description: {
                    Text("Choose the folder your Mac keeps it in, in iCloud Drive.")
                } actions: {
                    Button("Choose Folder") { isChoosing = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .themed(Theme.named(themeID))
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): library.choose(folder)
            case .failure(let error): library.errorMessage = error.localizedDescription
            }
        }
        .alert("Start a new journal here?", isPresented: isPresent($library.newFolder)) {
            // Closing the alert clears newFolder, so the buttons hold on to it
            if let folder = library.newFolder {
                Button("Start Journal") { library.open(folder) }
                Button("Cancel", role: .cancel) { folder.stopAccessingSecurityScopedResource() }
            }
        } message: {
            Text("There's no journal in this folder yet.")
        }
        .alert("Something went wrong", isPresented: isPresent($library.errorMessage)) {
            Button("OK") {}
        } message: {
            Text(library.errorMessage ?? "")
        }
    }
}

/// Whether an optional has a value, for presenting alerts; dismissing clears it.
func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}
