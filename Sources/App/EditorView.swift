import AppKit
import SwiftUI

/// The page editor: an NSTextView with live BuJo styling and list behaviour.
struct EditorView: NSViewRepresentable {
    @ObservedObject var model: JournalModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let (scrollView, textView) = BujoTextView.makePage()
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.viewMode = model.viewMode
        textView.setChecksSpelling(model.checksSpelling && model.viewMode != .rendered)
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        textView.model = model

        context.coordinator.textView = textView
        context.coordinator.load()
        model.replaceEditorText = { [weak coordinator = context.coordinator] in coordinator?.replaceText() }
        DispatchQueue.main.async {
            // The view had no size when it loaded (e.g. coming back from the Waiting list
            // to a line far down the page): scroll to the selection again now that it's laid out
            textView.scrollRangeToVisible(textView.selectedRange())
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.model = model
        if let textView = context.coordinator.textView {
            if textView.viewMode != model.viewMode { textView.viewMode = model.viewMode }
            // A rendered page isn't being written: no misspellings marked
            let checks = model.checksSpelling && model.viewMode != .rendered
            if textView.isContinuousSpellCheckingEnabled != checks { textView.setChecksSpelling(checks) }
        }
        if context.coordinator.loadedToken != model.loadToken {
            context.coordinator.load()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var model: JournalModel
        weak var textView: BujoTextView?
        var loadedToken: UUID?
        private var isLoading = false
        /// The page's code fences when it was last styled, and where it was edited since.
        private var styledFences: [String] = []
        private var editedLocation: Int?

        init(model: JournalModel) {
            self.model = model
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(appearanceSettingsChanged),
                                                   name: .appearanceSettingsChanged, object: nil)
        }

        /// Paper, theme or headings changed: recolour, then re-lay out the text (on or off the grid).
        @objc private func appearanceSettingsChanged() {
            textView?.appearanceSettingsChanged()
        }

        /// Replaces the editor's contents with the model's current page.
        @MainActor
        func load() {
            guard let textView, let storage = textView.textStorage else { return }
            showText(in: textView, storage)

            if let line = model.consumeLineToReveal() {
                textView.selectLine(line)
            } else {
                // Start typing at the end of the page
                let end = (storage.string as NSString).length
                textView.setSelectedRange(NSRange(location: end, length: 0))
                textView.scrollRangeToVisible(NSRange(location: end, length: 0))
            }
            textView.window?.makeFirstResponder(textView)
        }

        /// Shows changes made to the page elsewhere, leaving the caret, scrolling and focus alone.
        @MainActor
        func replaceText() {
            guard let textView, let storage = textView.textStorage else { return }
            let old = textView.string
            let selection = textView.selectedRange()
            let scrolled = textView.visibleRect.origin
            showText(in: textView, storage)

            let start = LineMerge.position(selection.location, from: old, to: model.text)
            let end = LineMerge.position(NSMaxRange(selection), from: old, to: model.text)
            textView.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
            if let container = textView.textContainer { textView.layoutManager?.ensureLayout(for: container) }
            textView.scroll(scrolled)
        }

        @MainActor
        private func showText(in textView: BujoTextView, _ storage: NSTextStorage) {
            loadedToken = model.loadToken
            isLoading = true
            storage.setAttributedString(NSAttributedString(string: model.text, attributes: Styler.baseAttributes))
            Styler.styleAll(storage, raw: textView.viewMode == .raw)
            styledFences = CodeBlocks.fences(in: model.text)
            isLoading = false
            textView.undoManager?.removeAllActions()
        }

        /// Restyle after the edit is processed: styling the whole line *during* processing widens
        /// the edited range, and AppKit then moves the caret to the end of that range.
        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            Styler.style(textStorage, in: editedRange, raw: textView?.viewMode == .raw)
            editedLocation = editedRange.location
        }

        /// An edit can recolour lines it didn't touch: a fence turns the lines after it into code
        /// (or back), and a quote or comment can run on through its block.
        private func restyleCode(in textView: BujoTextView) {
            guard let storage = textView.textStorage else { return }
            let fences = CodeBlocks.fences(in: textView.string)
            if fences != styledFences {
                styledFences = fences
                Styler.styleAll(storage, raw: textView.viewMode == .raw)
                textView.needsDisplay = true   // the panels behind the code
            } else if let editedLocation, let block = textView.codeBlock(at: editedLocation) {
                storage.beginEditing()
                Styler.style(storage, in: block.range, raw: textView.viewMode == .raw)
                storage.endEditing()
                textView.needsDisplay = true
            }
            editedLocation = nil
        }

        /// Edits never happen inside a fold out of sight: touching one unfolds it first.
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange,
                      replacementString: String?) -> Bool {
            (textView as? BujoTextView)?.unfoldTouching(affectedCharRange)
            return true
        }

        /// Code isn't prose: misspellings between backticks or in a code block aren't marked.
        func textView(_ textView: NSTextView, shouldSetSpellingState value: Int,
                      range affectedCharRange: NSRange) -> Int {
            guard value != 0 else { return value }
            let isCode = InlineCode.isInCode(affectedCharRange, in: textView.string)
                || (textView as? BujoTextView)?.codeBlock(at: affectedCharRange.location) != nil
            return isCode ? 0 : value
        }

        /// The caret skips over folded lines.
        func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange oldSelectedCharRange: NSRange,
                      toCharacterRange newSelectedCharRange: NSRange) -> NSRange {
            (textView as? BujoTextView)?.selectionAvoidingFolds(from: oldSelectedCharRange, to: newSelectedCharRange)
                ?? newSelectedCharRange
        }

        /// A scheduled task's "→ 2027-01-15" opens that page, an @mention lists the lines that
        /// mention the person; other links open as usual.
        @MainActor
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL else { return false }
            switch url.scheme {
            case Styler.scheduleTargetScheme:
                guard let target = ScheduleTarget(label: Styler.target(of: url)) else { return false }
                model.open(target)
            case Styler.personScheme:
                model.showMentions(of: Styler.target(of: url))
            default:
                return false
            }
            return true
        }

        @MainActor
        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            restyleCode(in: textView)
            model.textDidChange(textView.string)
        }
    }
}

/// NSTextView with BuJo editing behaviour: list continuation, symbol shortcuts,
/// indenting with Tab, clickable bullets, and the Entry menu commands.
final class BujoTextView: NSTextView {
    weak var model: JournalModel?

    /// Hides folded lines and hidden markers; the layout manager only holds it weakly.
    let foldingDelegate = FoldingLayoutDelegate()

    /// Raw, Hybrid or Rendered. Only the view changes: the text stays as it is.
    var viewMode: ViewMode = .hybrid {
        didSet { if viewMode != oldValue { applyViewMode() } }
    }

    private func applyViewMode() {
        foldingDelegate.viewMode = viewMode
        foldingDelegate.revealed = viewMode == .hybrid ? linesBeingEdited : nil
        isEditable = viewMode != .rendered
        if viewMode == .rendered {
            hideMentionPopup()
            hideSlashMenu()
        }
        if let textStorage { Styler.styleAll(textStorage, raw: viewMode == .raw) }
        relayOut(NSRange(location: 0, length: (string as NSString).length))
        needsDisplay = true
    }

    /// The lines the selection touches, without the last one's line break: where Hybrid shows markers.
    private var linesBeingEdited: NSRange {
        let text = string as NSString
        var lines = text.lineRange(for: selectedRange())
        if lines.length > 0, text.substring(with: NSRange(location: NSMaxRange(lines) - 1, length: 1)) == "\n" {
            lines.length -= 1
        }
        return lines
    }

    /// In Hybrid, shows the markers of the lines the caret moved to, and hides those it left.
    private func updateRevealedLines() {
        guard viewMode == .hybrid else { return }
        let lines = linesBeingEdited
        let old = foldingDelegate.revealed
        guard lines != old else { return }
        foldingDelegate.revealed = lines
        let text = string as NSString
        let length = text.length
        // The old lines may have grown since (typing on them): take them whole as they are now
        var ranges = [lines]
        if let old, old.location <= length {
            ranges.append(text.lineRange(for: NSRange(location: old.location, length: min(old.length, length - old.location))))
        }
        ranges.forEach(relayOut)
    }

    /// Makes new glyphs for `range` (hidden or shown markers) and lays it out again.
    private func relayOut(_ range: NSRange) {
        guard let layoutManager else { return }
        let range = NSIntersectionRange(range, NSRange(location: 0, length: (string as NSString).length))
        layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
    }

    /// Turns spell checking on or off. Autocorrect goes with it, or it would still "fix" words in
    /// a language it doesn't know; back on, it follows the macOS keyboard setting.
    func setChecksSpelling(_ checks: Bool) {
        isContinuousSpellCheckingEnabled = checks
        isAutomaticSpellingCorrectionEnabled = checks && NSSpellChecker.isAutomaticSpellingCorrectionEnabled
    }

    /// "Check Spelling While Typing" in the right-click menu: same as the Edit menu's, so it's
    /// remembered for the journal.
    override func toggleContinuousSpellChecking(_ sender: Any?) {
        guard let model else { return super.toggleContinuousSpellChecking(sender) }
        model.checksSpelling.toggle()
    }

    /// Builds a page in its scroll view, with the layout, paper and theme every page shares.
    static func makePage() -> (NSScrollView, BujoTextView) {
        // TextKit 1 stack, built by hand so we can use our NSTextView subclass
        let storage = NSTextStorage()
        let layoutManager = FoldingLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0   // text starts exactly at the grid's first column
        layoutManager.addTextContainer(container)

        let textView = BujoTextView(frame: .zero, textContainer: container)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = true
        layoutManager.delegate = textView.foldingDelegate

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true

        textView.applyTheme()
        return (scrollView, textView)
    }

    /// Puts the current theme's page colours on the page (the text itself is coloured by `Styler`).
    func applyTheme() {
        let theme = Theme.current
        backgroundColor = theme.background
        enclosingScrollView?.backgroundColor = theme.background
        insertionPointColor = theme.text
        selectedTextAttributes = [.backgroundColor: theme.selection]
        linkTextAttributes = [.foregroundColor: theme.link, .cursor: NSCursor.pointingHand]
        typingAttributes = Styler.baseAttributes
    }

    /// Paper, theme or headings changed: recolour, then re-lay out the text (on or off the grid).
    func appearanceSettingsChanged() {
        applyTheme()
        if let textStorage { Styler.styleAll(textStorage, raw: viewMode == .raw) }
        needsDisplay = true
    }

    /// On a read-only page, what clicking a line does, by line index; such lines show a pointing hand.
    var lineActions: [Int: () -> Void] = [:]

    /// The action of the line under `point`, anywhere across the line's row, unless it's on a link.
    private func lineAction(at point: NSPoint) -> (() -> Void)? {
        guard !lineActions.isEmpty, let layoutManager, let textContainer, nsString.length > 0 else { return nil }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let row = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard containerPoint.y >= row.minY, containerPoint.y < row.maxY else { return nil }

        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < nsString.length, textStorage?.attribute(.link, at: index, effectiveRange: nil) == nil else { return nil }
        // Line index: the line breaks before this character
        let lineIndex = nsString.substring(to: index).reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
        return lineActions[lineIndex]
    }

    /// Text typed next to a fold must never inherit the fold, nor text after a code block its style.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { super.typingAttributes }
        set {
            var attributes = newValue
            attributes[.bujoFolded] = nil
            if attributes[.bujoCode] != nil, codeBlock(at: selectedRange().location) == nil {
                attributes = Styler.baseAttributes
            }
            super.typingAttributes = attributes
        }
    }

    /// Keeps a comfortable reading width on wide windows.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let horizontal = max(36, (newSize.width - 760) / 2)
        if textContainerInset.width != horizontal {
            textContainerInset = NSSize(width: horizontal, height: 28)
        }
    }

    // MARK: - Line helpers

    private var nsString: NSString { string as NSString }

    /// The range of the line containing `location`, without its newline.
    private func lineRange(at location: Int) -> NSRange {
        let range = nsString.lineRange(for: NSRange(location: location, length: 0))
        let hasNewline = range.length > 0 && nsString.substring(with: range).hasSuffix("\n")
        return NSRange(location: range.location, length: range.length - (hasNewline ? 1 : 0))
    }

    private func replace(_ range: NSRange, with text: String) -> Bool {
        guard shouldChangeText(in: range, replacementString: text) else { return false }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        return true
    }

    /// Applies a line transformation to every selected line, keeping the caret in place.
    /// Lines of code are left alone unless `includingCode` is set.
    func transformSelectedLines(includingCode: Bool = false, _ transform: (String) -> String) {
        let selection = selectedRange()
        var block = nsString.lineRange(for: selection)
        if nsString.substring(with: block).hasSuffix("\n") { block.length -= 1 }
        let original = nsString.substring(with: block)
        let codeBlocks = includingCode ? [] : CodeBlocks.find(in: string)
        var location = block.location
        let updated = original.components(separatedBy: "\n").map { line -> String in
            defer { location += (line as NSString).length + 1 }
            return codeBlocks.contains { NSLocationInRange(location, $0.range) } ? line : transform(line)
        }.joined(separator: "\n")
        guard updated != original else { return }

        let distanceFromEnd = NSMaxRange(block) - NSMaxRange(selection)
        guard replace(block, with: updated) else { return }

        let newLength = (updated as NSString).length
        if selection.length == 0 {
            let caret = max(block.location, block.location + newLength - distanceFromEnd)
            setSelectedRange(NSRange(location: caret, length: 0))
        } else {
            setSelectedRange(NSRange(location: block.location, length: newLength))
        }
    }

    func selectLine(_ index: Int) {
        var location = 0
        for _ in 0..<index {
            let range = nsString.lineRange(for: NSRange(location: location, length: 0))
            guard NSMaxRange(range) < nsString.length else { break }
            location = NSMaxRange(range)
        }
        let line = lineRange(at: location)
        setSelectedRange(line)
        scrollRangeToVisible(line)
        showFindIndicator(for: line)
    }

    // MARK: - Typing behaviour

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else { return super.insertNewline(sender) }
        let caret = selectedRange().location
        let line = lineRange(at: caret)
        let lineText = nsString.substring(with: line)

        // Return after a new ``` line adds the closing fence, with the caret between them
        if caret == NSMaxRange(line), lineText.contains("```") {
            let lineIndex = nsString.substring(to: line.location).components(separatedBy: "\n").count - 1
            if CodeBlocks.needsClosingFence(line: lineIndex, in: string.components(separatedBy: "\n")) {
                let indent = String(lineText.prefix { $0 == " " || $0 == "\t" })
                let opening = "\n" + indent
                if replace(selectedRange(), with: opening + "\n" + CodeBlocks.closingFence(for: lineText)) {
                    setSelectedRange(NSRange(location: caret + (opening as NSString).length, length: 0))
                }
                return
            }
        }

        // In code, Return only keeps the indent
        if codeBlock(at: caret) != nil {
            let beforeCaret = nsString.substring(with: NSRange(location: line.location, length: caret - line.location))
            return insertText("\n" + beforeCaret.prefix { $0 == " " || $0 == "\t" }, replacementRange: selectedRange())
        }

        // With the caret inside the indent/bullet/number/quote prefix, just open a line above
        if let textStart = LineEditing.listTextStart(of: lineText), caret - line.location < textStart {
            return super.insertNewline(sender)
        }

        switch LineEditing.continuation(after: lineText) {
        case .endList:
            // An empty bullet: Return removes it instead of starting another
            _ = replace(line, with: String(lineText.prefix { $0 == " " || $0 == "\t" }))
        case .prefix(let prefix):
            // On a folded item, the new line goes after everything folded under it
            if let folded = foldedRange(at: caret), caret == folded.location {
                // Explicit attributes: inserted text would otherwise inherit the fold before it
                let insertion = "\n" + prefix
                let at = NSRange(location: NSMaxRange(folded), length: 0)
                guard shouldChangeText(in: at, replacementString: insertion) else { return }
                textStorage?.replaceCharacters(in: at, with: NSAttributedString(string: insertion, attributes: Styler.baseAttributes))
                didChangeText()
                setSelectedRange(NSRange(location: at.location + (insertion as NSString).length, length: 0))
                return
            }
            super.insertNewline(sender)
            if !prefix.isEmpty { insertText(prefix, replacementRange: selectedRange()) }
        }
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        // Typing a space after ".", "-", "o", "x" or "[ ]" at the start of a line makes it a bullet
        if let typed = insertString as? String, typed == " ", !hasMarkedText(), selectedRange().length == 0,
           codeBlock(at: selectedRange().location) == nil {
            let caret = selectedRange().location
            let line = lineRange(at: caret)
            let beforeCaret = nsString.substring(with: NSRange(location: line.location, length: caret - line.location))
            if let replacement = LineEditing.substitution(forTypedLine: beforeCaret) {
                let range = NSRange(location: line.location, length: caret - line.location)
                if replace(range, with: replacement) {
                    setSelectedRange(NSRange(location: line.location + (replacement as NSString).length, length: 0))
                }
                return
            }
        }
        super.insertText(insertString, replacementRange: replacementRange)
        updateMentionPopup(opening: true)
        let typed = (insertString as? String) ?? (insertString as? NSAttributedString)?.string
        if typed == "/" { dismissedSlash = nil }
        updateSlashMenu(opening: typed == "/")
    }

    // MARK: - Mention suggestions

    /// Set while a picked name goes in, so inserting it doesn't open the suggestions again.
    private var isInsertingMention = false
    /// The list of people under the caret; made the first time it's needed.
    private var mentionPopup: MentionPopup?

    /// The mention being typed just before the caret ("@Jo|" or "@John D|"), and where it is.
    private var partialMention: (mention: PartialMention, range: NSRange)? {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText() else { return nil }
        return partialMention(endingAt: caret.location)
    }

    private func partialMention(endingAt end: Int) -> (mention: PartialMention, range: NSRange)? {
        let line = lineRange(at: end)
        let before = nsString.substring(with: NSRange(location: line.location, length: end - line.location))
        guard let mention = Mentions.partial(beforeCaret: before), codeBlock(at: end) == nil else { return nil }
        let length = (mention.typed as NSString).length
        return (mention, NSRange(location: end - length, length: length))
    }

    /// Shows, refines or hides the list of people for the mention being typed before the caret.
    /// Only typing opens it (`opening`); moving the caret or scrolling just keeps an open one in step.
    private func updateMentionPopup(opening: Bool) {
        guard !isInsertingMention, let model, let window, let partial = partialMention else {
            return hideMentionPopup()
        }
        let people = Mentions.suggestions(for: partial.mention.name, among: model.people)
            .compactMap { name in model.people.first { $0.name == name } }
        guard !people.isEmpty, opening || mentionPopup?.isVisible == true else { return hideMentionPopup() }

        let popup = mentionPopup ?? {
            let popup = MentionPopup()
            popup.onPick = { [weak self] person in self?.insertMention(person) }
            mentionPopup = popup
            return popup
        }()
        // Where the "@" is on screen
        let caret = firstRect(forCharacterRange: NSRange(location: partial.range.location, length: 0), actualRange: nil)
        popup.show(people, typed: partial.mention.name, caret: caret, in: window)
    }

    @objc private func hideMentionPopup() {
        mentionPopup?.hide()
    }

    /// Replaces the mention being typed with the picked name, and a space when text goes on after it.
    private func insertMention(_ person: Person) {
        guard let partial = partialMention else { return hideMentionPopup() }
        hideMentionPopup()

        // A space, unless the name is followed by a space or punctuation already
        let after = NSMaxRange(partial.range)
        let next = after < nsString.length ? nsString.substring(with: NSRange(location: after, length: 1)) : "\n"
        let needsSpace = next == "\n" || next.rangeOfCharacter(from: .alphanumerics) != nil

        isInsertingMention = true
        defer { isInsertingMention = false }
        insertText(Mentions.written(person.name) + (needsSpace ? " " : ""), replacementRange: partial.range)
    }

    // MARK: - Slash commands

    /// The commands under a typed "/"; made the first time it's needed.
    private var slashMenu: SlashMenu?
    /// Where the "/" of a list closed with Escape is, so typing on after it doesn't bring the list back.
    private var dismissedSlash: Int?

    /// The slash command being typed just before the caret ("/ta|"), and where it is.
    private var partialSlashCommand: (command: PartialSlashCommand, range: NSRange)? {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText() else { return nil }
        let line = lineRange(at: caret.location)
        let before = nsString.substring(with: NSRange(location: line.location, length: caret.location - line.location))
        guard let partial = SlashCommand.partial(beforeCaret: before), codeBlock(at: caret.location) == nil else { return nil }
        let length = (partial.typed as NSString).length
        return (partial, NSRange(location: caret.location - length, length: length))
    }

    /// Shows, refines or hides the commands for the "/" before the caret. Only typing "/" opens the
    /// list (`opening`); typing on, deleting, moving the caret or scrolling keep an open one in step.
    private func updateSlashMenu(opening: Bool) {
        guard opening || slashMenu?.isVisible == true else { return }
        guard let window, let partial = partialSlashCommand, partial.range.location != dismissedSlash else {
            return hideSlashMenu()
        }
        // Commands that depend on the line (Schedule) look at it without the "/…"
        let line = lineRange(at: partial.range.location)
        let typed = NSRange(location: partial.range.location - line.location, length: partial.range.length)
        let lineText = (nsString.substring(with: line) as NSString).replacingCharacters(in: typed, with: "")
        let commands = SlashCommand.matching(partial.command.query, on: lineText)
        guard !commands.isEmpty else { return hideSlashMenu() }

        let menu = slashMenu ?? {
            let menu = SlashMenu()
            menu.onPick = { [weak self] command in self?.perform(command) }
            slashMenu = menu
            return menu
        }()
        // Where the "/" is on screen
        let caret = firstRect(forCharacterRange: NSRange(location: partial.range.location, length: 0), actualRange: nil)
        menu.show(commands, caret: caret, in: window)
    }

    @objc private func hideSlashMenu() {
        slashMenu?.hide()
    }

    /// Takes the typed "/…" out of the line and does the command to it, as one undoable change.
    private func perform(_ command: SlashCommand) {
        guard let partial = partialSlashCommand else { return hideSlashMenu() }
        hideSlashMenu()
        let line = lineRange(at: partial.range.location)
        let typed = NSRange(location: partial.range.location - line.location, length: partial.range.length)
        let previousLine = line.location > 0 ? nsString.substring(with: lineRange(at: line.location - 1)) : nil
        let result = command.apply(to: nsString.substring(with: line), removing: typed, previousLine: previousLine)
        guard replace(line, with: result.text) else { return }
        setSelectedRange(NSRange(location: line.location + result.caret, length: result.selectionLength))
        if command == .schedule { bujoSchedule(nil) }
    }

    /// While a list is open, ↑ ↓ move through it, Return and Tab pick, and Escape closes it.
    override func doCommand(by selector: Selector) {
        if let menu = slashMenu, menu.isVisible {
            switch selector {
            case #selector(moveUp(_:)): return menu.move(by: -1)
            case #selector(moveDown(_:)): return menu.move(by: 1)
            case #selector(insertNewline(_:)), #selector(insertTab(_:)): return menu.pickSelected()
            case #selector(cancelOperation(_:)):
                // Closed for good: the "/" and what follows stay as text
                dismissedSlash = partialSlashCommand?.range.location
                return hideSlashMenu()
            default: break
            }
        }
        if let popup = mentionPopup, popup.isVisible {
            switch selector {
            case #selector(moveUp(_:)): return popup.move(by: -1)
            case #selector(moveDown(_:)): return popup.move(by: 1)
            case #selector(insertNewline(_:)), #selector(insertTab(_:)): return popup.pickSelected()
            case #selector(cancelOperation(_:)): return hideMentionPopup()
            default: break
            }
        }
        super.doCommand(by: selector)
    }

    /// Moving the caret out of the mention closes the list.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if mentionPopup?.isVisible == true { updateMentionPopup(opening: false) }
        if slashMenu?.isVisible == true { updateSlashMenu(opening: false) }
        if !stillSelecting { updateRevealedLines() }
    }

    override func resignFirstResponder() -> Bool {
        hideMentionPopup()
        hideSlashMenu()
        return super.resignFirstResponder()
    }

    /// The list closes when the window stops being key, and follows the text when it scrolls.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        guard let window else {
            hideSlashMenu()
            return hideMentionPopup()
        }

        center.addObserver(self, selector: #selector(hideMentionPopup),
                           name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: #selector(hideSlashMenu),
                           name: NSWindow.didResignKeyNotification, object: window)
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(textDidScroll),
                               name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    @objc private func textDidScroll() {
        if mentionPopup?.isVisible == true { updateMentionPopup(opening: false) }
        if slashMenu?.isVisible == true { updateSlashMenu(opening: false) }
    }

    /// Pasted Markdown checkboxes (`- [ ] task`, `- [x] done`) arrive as BuJo bullets, except in code.
    override func paste(_ sender: Any?) {
        guard let pasted = NSPasteboard.general.string(forType: .string) else { return super.paste(sender) }
        let isCode = codeBlock(at: selectedRange().location) != nil
        insertText(isCode ? pasted : LineEditing.convertingMarkdownTasks(pasted), replacementRange: selectedRange())
    }

    override func pasteAsPlainText(_ sender: Any?) {
        paste(sender)
    }

    override func insertTab(_ sender: Any?) {
        let selection = selectedRange()
        let line = nsString.substring(with: lineRange(at: selection.location))
        let inCode = codeBlock(at: selection.location) != nil

        // In a table, Tab goes to the next cell, also from a selected cell (as Tab leaves it)
        let withinLine = NSMaxRange(selection) <= NSMaxRange(lineRange(at: selection.location))
        if !inCode, withinLine, let edit = MarkdownBlocks.nextCell(in: string, at: NSMaxRange(selection)) {
            if edit.text.isEmpty || replace(edit.range, with: edit.text) { setSelectedRange(edit.selection) }
            return
        }
        if !inCode, MarkdownBlocks.numbered(line) != nil {
            return transformSelectedLines(LineEditing.indentListItem)
        }
        if selection.length > 0 || (BulletLine.parse(line) != nil && !inCode) {
            transformSelectedLines(includingCode: true, LineEditing.indent)
        } else {
            insertText("  ", replacementRange: selection)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        transformSelectedLines(includingCode: true, LineEditing.outdent)
    }

    override func deleteBackward(_ sender: Any?) {
        // An empty bullet or a Tab's spaces go in one press
        let selection = selectedRange()
        if selection.length == 0, !hasMarkedText(),
           let edit = PageEditing.backspace(in: string, at: selection.location) {
            if replace(edit.range, with: edit.text) { setSelectedRange(edit.selection) }
            return updateSlashMenu(opening: false)
        }
        super.deleteBackward(sender)
        updateMentionPopup(opening: true)
        updateSlashMenu(opening: false)
    }

    /// Clicking a task's bullet toggles it done; ⌥-clicking any bullet folds what's nested under it.
    override func mouseDown(with event: NSEvent) {
        hideMentionPopup()
        hideSlashMenu()
        let point = convert(event.locationInWindow, from: nil)
        if let action = lineAction(at: point) {
            action()
            return
        }
        if let hit = bulletHit(at: point) {
            if event.modifierFlags.contains(.option) {
                if toggleFold(lineRange: hit.line) { return }
            } else if hit.bullet.togglesDone {
                toggleDone(bulletAt: hit.index, line: hit.line)
                return
            }
            // A double-click would select the symbol
            if event.clickCount > 1 { return }
        }
        super.mouseDown(with: event)
    }

    /// Replaces only the symbol: an edit reaching the end of the line would unfold what's nested under it.
    private func toggleDone(bulletAt index: Int, line: NSRange) {
        let symbol = NSRange(location: index, length: 1)
        let toggled = LineEditing.toggleDone(nsString.substring(with: line)) as NSString
        let selection = selectedRange()
        let newSymbol = toggled.substring(with: NSRange(location: index - line.location, length: 1))
        // A rendered page is read-only, but its tasks can still be ticked
        let wasEditable = isEditable
        isEditable = true
        defer { isEditable = wasEditable }
        if replace(symbol, with: newSymbol) { setSelectedRange(selection) }
    }

    /// AppKit's arrow movement gets lost in folded (glyph-less) text: step over folds ourselves.
    override func moveRight(_ sender: Any?) {
        let caret = selectedRange()
        if caret.length == 0, let folded = foldedRange(at: caret.location), folded.location == caret.location {
            setSelectedRange(NSRange(location: min(NSMaxRange(folded) + 1, nsString.length), length: 0))
            return
        }
        super.moveRight(sender)
    }

    override func moveLeft(_ sender: Any?) {
        let caret = selectedRange()
        if caret.length == 0, caret.location >= 2, let folded = foldedRange(at: caret.location - 2),
           NSMaxRange(folded) + 1 == caret.location {
            setSelectedRange(NSRange(location: folded.location, length: 0))
            return
        }
        super.moveLeft(sender)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawFoldBadges()
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawPaper(in: rect)
        drawCodePanels(in: rect)
    }

    // MARK: - Cursor over bullets

    /// Bullets are clickable (done) and ⌥-clickable (fold): show a pointing hand over them
    /// instead of the I-beam, or the column-selection crosshair while ⌥ is held.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateBulletCursor()
    }

    override func cursorUpdate(with event: NSEvent) {
        super.cursorUpdate(with: event)
        updateBulletCursor()
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updateBulletCursor()
    }

    /// The hand shows only where a click does something: a task's bullet (done), or with ⌥ held,
    /// a bullet with lines nested under it (fold).
    private func updateBulletCursor() {
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(point) else { return }
        if lineAction(at: point) != nil { return NSCursor.pointingHand.set() }
        guard let hit = bulletHit(at: point) else { return }
        let clickable = NSEvent.modifierFlags.contains(.option)
            ? canFold(lineRange: hit.line)
            : hit.bullet.togglesDone
        if clickable { NSCursor.pointingHand.set() }
    }

    /// The bullet symbol under `point`, with its line (text only, no line break).
    private func bulletHit(at point: NSPoint) -> (index: Int, line: NSRange, bullet: Bullet)? {
        guard let layoutManager, let textContainer else { return nil }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        guard rect.insetBy(dx: -3, dy: -2).contains(containerPoint) else { return nil }

        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < nsString.length else { return nil }
        let line = lineRange(at: index)
        guard let bullet = BulletLine.parse(nsString.substring(with: line)), codeBlock(at: index) == nil else { return nil }
        let symbolOffset = (bullet.indent as NSString).length + (bullet.signifier == nil ? 0 : 2)
        return index == line.location + symbolOffset ? (index, line, bullet.bullet) : nil
    }

    // MARK: - Entry menu actions (sent down the responder chain)

    @objc func bujoToggleDone(_ sender: Any?) { transformSelectedLines(LineEditing.toggleDone) }
    @objc func bujoMakeTask(_ sender: Any?) { transformSelectedLines { LineEditing.setBullet($0, to: .task) } }
    @objc func bujoMakeEvent(_ sender: Any?) { transformSelectedLines { LineEditing.setBullet($0, to: .event) } }
    @objc func bujoMakeNote(_ sender: Any?) { transformSelectedLines { LineEditing.setBullet($0, to: .note) } }
    @objc func bujoMakeWaiting(_ sender: Any?) { transformSelectedLines { LineEditing.setBullet($0, to: .waiting) } }
    @objc func bujoToggleMigrated(_ sender: Any?) { transformSelectedLines(LineEditing.toggleMigrated) }
    @objc func bujoToggleCancelled(_ sender: Any?) { transformSelectedLines(LineEditing.toggleCancelled) }
    @objc func bujoTogglePriority(_ sender: Any?) { transformSelectedLines { LineEditing.toggleSignifier($0, .priority) } }
    @objc func bujoToggleInspiration(_ sender: Any?) { transformSelectedLines { LineEditing.toggleSignifier($0, .inspiration) } }
    @objc func bujoIndent(_ sender: Any?) { transformSelectedLines(includingCode: true, LineEditing.indent) }
    @objc func bujoOutdent(_ sender: Any?) { transformSelectedLines(includingCode: true, LineEditing.outdent) }

    @objc func bujoToggleBold(_ sender: Any?) { toggle(.bold) }
    @objc func bujoToggleItalic(_ sender: Any?) { toggle(.italic) }

    private func toggle(_ emphasis: Emphasis) {
        guard !hasMarkedText(),
              let edit = PageEditing.toggle(emphasis, in: string, selection: selectedRange()) else { return }
        // Stepping out of emphasised text only moves the caret
        let changesText = edit.range.length > 0 || !edit.text.isEmpty
        if !changesText || replace(edit.range, with: edit.text) { setSelectedRange(edit.selection) }
    }

    /// Schedules the open tasks on the selected lines to a future day or month.
    @objc func bujoSchedule(_ sender: Any?) {
        // A rendered page is read-only: the task couldn't be marked as scheduled after it's copied
        guard isEditable else {
            NSSound.beep()
            return
        }
        var block = nsString.lineRange(for: selectedRange())
        if nsString.substring(with: block).hasSuffix("\n") { block.length -= 1 }
        let codeBlocks = CodeBlocks.find(in: string)
        var location = block.location
        let tasks = nsString.substring(with: block).components(separatedBy: "\n")
            .filter { line in
                defer { location += (line as NSString).length + 1 }
                return !codeBlocks.contains { NSLocationInRange(location, $0.range) }
            }
            .compactMap(BulletLine.parse)
            .filter(\.isOpenTask)
            .map { line -> String in
                var copy = line
                copy.indent = ""
                return copy.rendered
            }
        guard !tasks.isEmpty else {
            NSSound.beep()
            return
        }
        model?.requestSchedule(lines: tasks) { [weak self] target in
            guard let self else { return }
            self.transformSelectedLines { LineEditing.markScheduled($0, target: target.label) }
        }
    }
}

private extension Bullet {
    /// Whether clicking the bullet toggles it done: only tasks and waiting entries can be done.
    var togglesDone: Bool { self == .task || self == .done || self == .waiting }
}
