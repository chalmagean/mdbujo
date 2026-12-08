import SwiftUI
import UIKit

/// The page, edited in place: plain text with live BuJo styling, like on the Mac.
struct PageEditor: UIViewRepresentable {
    @ObservedObject var journal: PhoneJournal

    func makeCoordinator() -> PageEditorController { PageEditorController(journal: journal) }
    func makeUIView(context: Context) -> PageTextView { context.coordinator.textView }
    func updateUIView(_ textView: PageTextView, context: Context) { context.coordinator.loadIfNeeded() }
}

/// Draws the panels behind code blocks, and centres text in the paper's rows.
private final class PageLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<CGRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer,
                       forGlyphRange glyphRange: NSRange) -> Bool {
        guard let baseline = paperBaseline(lineHeight: lineFragmentRect.pointee.height, glyphRange: glyphRange)
        else { return false }
        baselineOffset.pointee = baseline
        return true
    }

    /// TextKit leaves no room above an empty last line, so it would jump down when you start typing on it.
    override func setExtraLineFragmentRect(_ fragmentRect: CGRect, usedRect: CGRect, textContainer container: NSTextContainer) {
        let style = Styler.baseAttributes[.paragraphStyle] as? NSParagraphStyle
        let above = (textStorage?.length ?? 0) > 0 ? style?.paragraphSpacingBefore ?? 0 : 0
        super.setExtraLineFragmentRect(fragmentRect.offsetBy(dx: 0, dy: above), usedRect: usedRect.offsetBy(dx: 0, dy: above),
                                       textContainer: container)
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        if let container = textContainers.first {
            GitHubColors.background.setFill()
            for panel in codePanels(in: container) {
                UIBezierPath(roundedRect: panel.offsetBy(dx: origin.x, dy: origin.y), cornerRadius: 6).fill()
            }
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        drawSymbols(forGlyphRange: glyphsToShow, at: origin, in: UIGraphicsGetCurrentContext())
    }
}

/// The grid behind the text. Its top edge is always on a row.
private final class PaperView: UIView {
    /// Where the text's first column starts.
    var columnX: CGFloat = 0

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        Paper.draw(in: rect, origin: CGPoint(x: columnX, y: 0), hairline: 1 / traitCollection.displayScale, context: context)
    }
}

final class PageTextView: UITextView {
    private let paper = PaperView()
    private var lastHeight: CGFloat = 0

    static func make() -> PageTextView {
        // The shared styling needs TextKit 1, so its parts are put together by hand
        let storage = NSTextStorage()
        let layoutManager = PageLayoutManager()
        layoutManager.delegate = layoutManager
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)

        let textView = PageTextView(frame: .zero, textContainer: container)
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 20, bottom: 40, right: 20)
        textView.paper.columnX = textView.textContainerInset.left
        textView.paper.backgroundColor = .clear
        textView.paper.contentMode = .redraw
        textView.paper.isUserInteractionEnabled = false
        textView.insertSubview(textView.paper, at: 0)
        textView.applyTheme()
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        // These would change the Markdown as it's typed
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        // Find in the page: ⌘F on a hardware keyboard, or Find in the selection menu
        textView.isFindInteractionEnabled = true
        return textView
    }

    /// Puts the current theme's colours on the page (the text itself is coloured by `Styler`).
    func applyTheme() {
        let theme = Theme.current
        backgroundColor = theme.background
        tintColor = theme.isSystem ? nil : theme.accent
        linkTextAttributes = [.foregroundColor: theme.link]
        typingAttributes = Styler.baseAttributes
        paper.setNeedsDisplay()
        setNeedsLayout()
    }

    /// Keeps the paper behind what's on screen. It moves by whole rows, so scrolling never redraws it.
    private func placePaper() {
        paper.isHidden = Paper.grid == nil
        guard let grid = Paper.grid else { return }
        let top = textContainerInset.top
        let firstRow = ((bounds.minY - top) / grid).rounded(.down) - 1
        paper.frame = CGRect(x: 0, y: top + firstRow * grid, width: bounds.width, height: bounds.height + grid * 3)
    }

    /// The room around a line counts as part of it, but the caret should only be as tall as the text.
    override func caretRect(for position: UITextPosition) -> CGRect {
        var caret = super.caretRect(for: position)
        if Paper.grid != nil {
            // Centred in its row, like the text
            let index = min(offset(from: beginningOfDocument, to: position), textStorage.length - 1)
            let font = index < 0 ? nil : textStorage.attribute(.font, at: index, effectiveRange: nil) as? UIFont
            return caret.insetBy(dx: 0, dy: max(0, caret.height - (font ?? Styler.bodyFont).lineHeight) / 2)
        }
        let above = roomAbove(caret, at: offset(from: beginningOfDocument, to: position))
        caret.origin.y += above
        caret.size.height -= above
        caret.size.height = min(caret.height, max(Styler.bodyFont.lineHeight, caret.height - Styler.lineSpacing))
        return caret
    }

    /// The gap between an entry's first row and the one before it, if that's the row the caret is on.
    private func roomAbove(_ caret: CGRect, at index: Int) -> CGFloat {
        let start = (textStorage.string as NSString).lineRange(for: NSRange(location: index, length: 0)).location
        // Nothing is above the page's first line
        guard start > 0, start < textStorage.length,
              let style = textStorage.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle
        else { return 0 }
        let firstRow = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: start), effectiveRange: nil)
        return caret.minY - textContainerInset.top < firstRow.midY ? style.paragraphSpacingBefore : 0
    }

    /// The character under `point`, or the nearest one on the same row.
    func character(at point: CGPoint) -> Int? {
        guard textStorage.length > 0 else { return nil }
        let point = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        let row = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return row.minY <= point.y && point.y < row.maxY ? layoutManager.characterIndexForGlyph(at: glyph) : nil
    }

    /// When the keyboard takes part of the page, the caret stays in view.
    override func layoutSubviews() {
        super.layoutSubviews()
        placePaper()
        if bounds.height < lastHeight, isFirstResponder {
            DispatchQueue.main.async { self.scrollRangeToVisible(self.selectedRange) }
        }
        lastHeight = bounds.height
    }
}

@MainActor
final class PageEditorController: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    let textView = PageTextView.make()
    private let journal: PhoneJournal
    private var loadedToken: UUID?
    /// The text as last styled, to tell what an edit changed.
    private var styledText = ""
    private var isApplyingEdit = false

    init(journal: PhoneJournal) {
        self.journal = journal
        super.init()
        textView.delegate = self
        textView.inputAccessoryView = makeKeyboardBar()

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        textView.addGestureRecognizer(tap)

        journal.replaceEditorText = { [weak self] in self?.replaceText() }
        journal.hideKeyboard = { [weak self] in self?.textView.resignFirstResponder() }
        NotificationCenter.default.addObserver(self, selector: #selector(appearanceSettingsChanged),
                                               name: .appearanceSettingsChanged, object: nil)
        loadIfNeeded()
    }

    @objc private func appearanceSettingsChanged() {
        textView.applyTheme()
        Styler.styleAll(textView.textStorage)
    }

    // MARK: - Showing the page

    func loadIfNeeded() {
        guard loadedToken != journal.loadToken else { return }
        showText()
        textView.selectedRange = NSRange(location: textView.textStorage.length, length: 0)
        textView.setContentOffset(.zero, animated: false)
        if let line = journal.lineToReveal { reveal(line: line) }
        journal.lineToReveal = nil
    }

    /// Scrolls to a line and highlights it for a moment.
    private func reveal(line: Int) {
        let storage = textView.textStorage
        let lines = storage.string.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return }
        let start = lines.prefix(line).reduce(0) { $0 + $1.utf16.count + 1 }
        let range = NSRange(location: start, length: lines[line].utf16.count)
        textView.selectedRange = NSRange(location: NSMaxRange(range), length: 0)
        storage.addAttribute(.backgroundColor, value: Theme.current.selection, range: range)

        // Once the page has its size
        DispatchQueue.main.async { [textView] in
            textView.layoutManager.ensureLayout(for: textView.textContainer)
            textView.scrollRangeToVisible(range)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [textView] in
            if textView.markedTextRange == nil { Styler.styleAll(textView.textStorage) }
        }
    }

    /// Shows changes made on another device, leaving the caret and scrolling alone.
    private func replaceText() {
        let old = textView.textStorage.string
        let selection = textView.selectedRange
        let scrolled = textView.contentOffset
        showText()

        let start = LineMerge.position(selection.location, from: old, to: journal.text)
        let end = LineMerge.position(NSMaxRange(selection), from: old, to: journal.text)
        textView.selectedRange = NSRange(location: start, length: max(0, end - start))
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        textView.setContentOffset(scrolled, animated: false)
    }

    private func showText() {
        loadedToken = journal.loadToken
        styledText = journal.text
        let storage = textView.textStorage
        storage.setAttributedString(NSAttributedString(string: journal.text, attributes: Styler.baseAttributes))
        Styler.styleAll(storage)
        textView.undoManager?.removeAllActions()
    }

    // MARK: - Typing

    func textView(_ textView: UITextView, shouldChangeTextInRanges ranges: [NSValue], replacementText typed: String) -> Bool {
        guard !isApplyingEdit, textView.markedTextRange == nil, ranges.count == 1, let range = ranges.first?.rangeValue
        else { return true }
        let text = textView.textStorage.string

        let edit: PageEditing.Edit?
        switch typed {
        case "\n" where range.length == 0: edit = PageEditing.newline(in: text, at: range.location)
        case " " where range.length == 0: edit = PageEditing.space(in: text, at: range.location)
        case "" where textView.selectedRange.length == 0: edit = PageEditing.backspace(in: text, at: NSMaxRange(range))
        case _ where typed.count > 1 && !PageEditing.isCode(at: range.location, in: text):
            // Pasted Markdown checkboxes arrive as bullets
            let converted = LineEditing.convertingMarkdownTasks(typed)
            edit = converted == typed ? nil : PageEditing.Edit(range, converted)
        default: edit = nil
        }
        guard let edit else { return true }
        apply(edit)
        return false
    }

    func textViewDidChange(_ textView: UITextView) { textChanged() }

    /// New text is styled once it's in; until then it must not take on a bullet's or code's look.
    func textViewDidChangeSelection(_ textView: UITextView) {
        textView.typingAttributes = Styler.baseAttributes
    }

    /// Makes an edit the way typing would, so it can be undone.
    private func apply(_ edit: PageEditing.Edit) {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: edit.range.location),
              let end = textView.position(from: start, offset: edit.range.length),
              let range = textView.textRange(from: start, to: end) else { return }
        isApplyingEdit = true
        textView.replace(range, withText: edit.text)
        isApplyingEdit = false
        textView.selectedRange = edit.selection
        textChanged()   // the text view only reports what's typed
        if textView.isFirstResponder { textView.scrollRangeToVisible(edit.selection) }
    }

    private func textChanged() {
        let storage = textView.textStorage
        let text = storage.string
        guard text != styledText else { return }
        // Text still being composed keeps the keyboard's own marking; it's styled once it's done
        if textView.markedTextRange == nil {
            restyle(storage, text)
            styledText = text
        }
        journal.textDidChange(text)
    }

    private func restyle(_ storage: NSTextStorage, _ text: String) {
        let changed = PageEditing.changedRange(from: styledText, to: text)
        // A fence turns the lines after it into code, or back
        guard CodeBlocks.fences(in: text) == CodeBlocks.fences(in: styledText) else { return Styler.styleAll(storage) }
        storage.beginEditing()
        Styler.style(storage, in: changed)
        // In code, a quote or comment can run on through its block
        for block in CodeBlocks.find(in: text) where NSLocationInRange(changed.location, block.range) {
            Styler.style(storage, in: block.range)
        }
        storage.endEditing()
    }

    // MARK: - Tapping bullets and links

    private enum Target {
        case bullet(Int)
        case link(URL)
    }

    /// What's under a tap, other than text to put the caret in.
    private func target(at point: CGPoint) -> Target? {
        let storage = textView.textStorage
        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        guard let index = textView.character(at: point) else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        let point = CGPoint(x: point.x - textView.textContainerInset.left, y: point.y - textView.textContainerInset.top)

        if let hit = PageEditing.bullet(onLineAt: index, in: storage.string), [.task, .done, .waiting].contains(hit.bullet) {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: hit.index, length: 1), actualCharacterRange: nil)
            // Bullets are small: a finger may land anywhere in the margin beside one, but not on the text
            let symbol = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            let row = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let area = CGRect(x: symbol.maxX + 12 - 44, y: row.minY, width: 44, height: max(44, row.height))
            if area.contains(point) { return .bullet(hit.index) }
        }

        let character = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        if character.contains(point), let url = storage.attribute(.link, at: index, effectiveRange: nil) as? URL {
            return .link(url)
        }
        return nil
    }

    /// Taps on anything else go to the text view, to place the caret.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        target(at: touch.location(in: textView)) != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Placing the caret isn't a UITapGestureRecognizer, so anything but scrolling waits
        !(otherGestureRecognizer is UIPanGestureRecognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        switch target(at: tap.location(in: textView)) {
        case .bullet(let index):
            let caret = textView.selectedRange
            let line = NSRange(location: index, length: 0)
            guard let edit = PageEditing.transformLines(of: textView.textStorage.string, selection: line, LineEditing.toggleDone)
            else { return }
            // Ticking a task off leaves the caret where it was: the line's length doesn't change
            apply(PageEditing.Edit(edit.range, edit.text, selection: caret))
        case .link(let url) where url.scheme == Styler.scheduleTargetScheme:
            if let target = ScheduleTarget(label: Styler.target(of: url)) { journal.open(target) }
        case .link(let url) where url.scheme == Styler.personScheme:
            journal.listing = .search(Mentions.written(Styler.target(of: url)))
        case .link(let url):
            UIApplication.shared.open(url)
        case nil:
            break
        }
    }

    // MARK: - Keyboard bar

    private func transform(includingCode: Bool = false, _ change: (String) -> String) {
        let edit = PageEditing.transformLines(of: textView.textStorage.string, selection: textView.selectedRange,
                                              includingCode: includingCode, change)
        if let edit { apply(edit) }
    }

    /// The Mac's Entry menu, above the keyboard.
    private func makeKeyboardBar() -> UIToolbar {
        func action(_ title: String, image: String? = nil, includingCode: Bool = false,
                    _ change: @escaping (String) -> String) -> UIAction {
            UIAction(title: title, image: image.flatMap { UIImage(systemName: $0) }) { [weak self] _ in
                self?.transform(includingCode: includingCode, change)
            }
        }
        func button(_ symbol: Bullet, _ name: String) -> UIBarButtonItem {
            let title = symbol == .task ? "□" : String(symbol.symbol)
            let item = UIBarButtonItem(primaryAction: action(title) { LineEditing.setBullet($0, to: symbol) })
            item.accessibilityLabel = name
            return item
        }
        let more = UIMenu(children: [
            action("Done", LineEditing.toggleDone),
            action("Migrated", LineEditing.toggleMigrated),
            action("Cancelled", LineEditing.toggleCancelled),
            action("Priority") { LineEditing.toggleSignifier($0, .priority) },
            action("Inspiration") { LineEditing.toggleSignifier($0, .inspiration) },
        ])
        let outdent = UIBarButtonItem(primaryAction: action("Outdent", image: "decrease.indent", includingCode: true, LineEditing.outdent))
        let indent = UIBarButtonItem(primaryAction: action("Indent", image: "increase.indent", includingCode: true, LineEditing.indent))
        let moreButton = UIBarButtonItem(title: "More", image: UIImage(systemName: "ellipsis"), primaryAction: nil, menu: more)
        let hide = UIBarButtonItem(primaryAction: UIAction(title: "Hide Keyboard", image: UIImage(systemName: "keyboard.chevron.compact.down")) {
            [weak self] _ in self?.textView.resignFirstResponder()
        })

        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        bar.items = [button(.task, "Task"), button(.event, "Event"), button(.note, "Note"), button(.waiting, "Waiting"),
                     outdent, indent, moreButton, .flexibleSpace(), hide]
        bar.sizeToFit()
        return bar
    }
}
