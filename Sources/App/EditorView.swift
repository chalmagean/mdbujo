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
        textView.setChecksSpelling(model.checksSpelling)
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
        if let textView = context.coordinator.textView,
           textView.isContinuousSpellCheckingEnabled != model.checksSpelling {
            textView.setChecksSpelling(model.checksSpelling)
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
            Styler.styleAll(storage)
            styledFences = CodeBlocks.fences(in: model.text)
            isLoading = false
            textView.undoManager?.removeAllActions()
        }

        /// Restyle after the edit is processed: styling the whole line *during* processing widens
        /// the edited range, and AppKit then moves the caret to the end of that range.
        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            Styler.style(textStorage, in: editedRange)
            editedLocation = editedRange.location
        }

        /// An edit can recolour lines it didn't touch: a fence turns the lines after it into code
        /// (or back), and a quote or comment can run on through its block.
        private func restyleCode(in textView: BujoTextView) {
            guard let storage = textView.textStorage else { return }
            let fences = CodeBlocks.fences(in: textView.string)
            if fences != styledFences {
                styledFences = fences
                Styler.styleAll(storage)
                textView.needsDisplay = true   // the panels behind the code
            } else if let editedLocation, let block = textView.codeBlock(at: editedLocation) {
                storage.beginEditing()
                Styler.style(storage, in: block.range)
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

    /// Hides folded lines; the layout manager only holds it weakly.
    let foldingDelegate = FoldingLayoutDelegate()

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
        if let textStorage { Styler.styleAll(textStorage) }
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

        // With the caret inside the indent/bullet prefix, just open a line above
        if let bullet = BulletLine.parse(lineText), !bullet.text.isEmpty {
            let textStart = (bullet.rendered as NSString).length - (bullet.text as NSString).length
            if caret - line.location < textStart { return super.insertNewline(sender) }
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

    /// ⌘F and ⌃F open the find bar over the page. The toolbar's journal search would take ⌘F
    /// otherwise, and ⌃F would only move the caret (an Emacs binding).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        let isFind = event.charactersIgnoringModifiers?.lowercased() == "f"
            && (modifiers == .command || modifiers == .control)
        if isFind, window?.firstResponder === self {
            showFindBar()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Opens the find bar, with the selected text (if it's on one line) as what to find.
    func showFindBar() {
        let item = NSMenuItem()
        let selection = selectedRange()
        let selected = (string as NSString).substring(with: selection)
        let action: NSTextFinder.Action = selection.length > 0 && !selected.contains("\n")
            ? .setSearchString : .showFindInterface
        item.tag = action.rawValue
        performTextFinderAction(item)
        if action == .setSearchString {
            item.tag = NSTextFinder.Action.showFindInterface.rawValue
            performTextFinderAction(item)
        }
    }

    /// While the list is open, ↑ ↓ move through it, Return and Tab pick, and Escape closes it.
    override func doCommand(by selector: Selector) {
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
    }

    override func resignFirstResponder() -> Bool {
        hideMentionPopup()
        return super.resignFirstResponder()
    }

    /// The list closes when the window stops being key, and follows the text when it scrolls.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        guard let window else { return hideMentionPopup() }

        center.addObserver(self, selector: #selector(hideMentionPopup),
                           name: NSWindow.didResignKeyNotification, object: window)
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(textDidScroll),
                               name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    @objc private func textDidScroll() {
        if mentionPopup?.isVisible == true { updateMentionPopup(opening: false) }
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
        if selection.length > 0 || (BulletLine.parse(line) != nil && codeBlock(at: selection.location) == nil) {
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
            return
        }
        super.deleteBackward(sender)
        updateMentionPopup(opening: true)
    }

    /// Clicking a task's bullet toggles it done; ⌥-clicking any bullet folds what's nested under it.
    override func mouseDown(with event: NSEvent) {
        hideMentionPopup()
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

    @objc func bujoMoveUp(_ sender: Any?) { moveSection(.up) }
    @objc func bujoMoveDown(_ sender: Any?) { moveSection(.down) }

    /// Swaps the selected item and what's nested under it with its sibling; folded items stay folded.
    private func moveSection(_ direction: PageEditing.Direction) {
        let selection = selectedRange()
        guard !hasMarkedText(),
              let edit = PageEditing.moveSection(direction, in: string, selection: selection) else { return }

        // Where a position in the swapped lines ends up: the section moves by `shift`,
        // the lines it passes move the other way by its length and a line break
        let shift = edit.selection.location - selection.location
        let range = edit.range
        func moved(_ location: Int) -> Int {
            switch direction {
            case .up:
                let sectionStart = range.location - shift
                return location >= sectionStart ? location + shift : location + NSMaxRange(range) - sectionStart + 1
            case .down:
                let sectionLength = NSMaxRange(range) - range.location - shift
                return location < range.location + sectionLength ? location + shift : location - sectionLength - 1
            }
        }

        // The edit unfolds what it touches: note the folds first, to fold them again where they land
        var folds: [NSRange] = []
        textStorage?.enumerateAttribute(.bujoFolded, in: range) { value, fold, _ in
            if value != nil { folds.append(fold) }
        }
        guard replace(range, with: edit.text) else { return }
        for fold in folds {
            setFolded(true, range: NSRange(location: moved(fold.location), length: fold.length))
        }
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
    }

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
