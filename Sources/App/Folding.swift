import AppKit

// Folding hides the lines nested under an item. It only changes the view: the folded
// characters get a `.bujoFolded` attribute, and the layout manager draws them as nothing.
//
// A fold covers the parent's line break through the end of its last nested line, so the
// parent's text stays visible and the line break after the last nested line still ends it.

/// Draws tasks' squares, and leaves out the backgrounds of folded text, like inline code's: with no glyphs of its own to
/// sit behind, AppKit would paint them over the last visible letter.
final class FoldingLayoutManager: NSLayoutManager {
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        drawTaskSquares(forGlyphRange: glyphsToShow, at: origin, in: NSGraphicsContext.current?.cgContext)
        drawBlockMarks(forGlyphRange: glyphsToShow, at: origin, in: NSGraphicsContext.current?.cgContext)
    }

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        // A selection can start in a fold and go on past it: only skip what's folded throughout
        if let textStorage, charRange.length > 0, NSMaxRange(charRange) <= textStorage.length {
            var folded = NSRange()
            let value = textStorage.attribute(.bujoFolded, at: charRange.location,
                                              longestEffectiveRange: &folded, in: charRange)
            if value != nil, folded == charRange { return }
        }
        super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
    }
}

final class FoldingLayoutDelegate:NSObject, NSLayoutManagerDelegate {
    /// Folded characters get no glyphs.
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes charIndexes: UnsafePointer<Int>,
                       font aFont: NSFont,
                       forGlyphRange glyphRange: NSRange) -> Int {
        guard let storage = layoutManager.textStorage else { return 0 }
        var properties: [NSLayoutManager.GlyphProperty]?
        for i in 0..<glyphRange.length where isFolded(storage, charIndexes[i]) || hidesMarkup(storage, charIndexes[i]) {
            if properties == nil { properties = Array(UnsafeBufferPointer(start: props, count: glyphRange.length)) }
            properties![i] = .null
        }
        guard let properties else { return 0 }
        layoutManager.setGlyphs(glyphs, properties: properties, characterIndexes: charIndexes,
                                font: aFont, forGlyphRange: glyphRange)
        return glyphRange.length
    }

    /// Folded line breaks don't break the line, so the folded lines take no height.
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldUse action: NSLayoutManager.ControlCharacterAction,
                       forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        guard let storage = layoutManager.textStorage, isFolded(storage, charIndex) else { return action }
        return .zeroAdvancement
    }

    /// On a paper grid, text is centred in its rows.
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer,
                       forGlyphRange glyphRange: NSRange) -> Bool {
        guard let baseline = layoutManager.paperBaseline(lineHeight: lineFragmentRect.pointee.height, glyphRange: glyphRange)
        else { return false }
        baselineOffset.pointee = baseline
        return true
    }

    /// How the page is shown; Raw hides no markers.
    var viewMode: ViewMode = .hybrid
    /// In Hybrid, the lines being edited, whose markers show.
    var revealed: NSRange?

    /// A Markdown marker ("**", "#"…) hidden in Hybrid (off the lines being edited) and Rendered.
    private func hidesMarkup(_ storage: NSTextStorage, _ index: Int) -> Bool {
        guard viewMode != .raw, index < storage.length,
              storage.attribute(.bujoMarkup, at: index, effectiveRange: nil) != nil else { return false }
        if viewMode == .hybrid, let revealed, NSLocationInRange(index, revealed) { return false }
        return true
    }

    private func isFolded(_ storage: NSTextStorage, _ index: Int) -> Bool {
        index < storage.length && storage.attribute(.bujoFolded, at: index, effectiveRange: nil) != nil
    }
}

extension BujoTextView {
    private var text: NSString { string as NSString }

    /// The folded range containing `index`, if any.
    func foldedRange(at index: Int) -> NSRange? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        var range = NSRange()
        guard storage.attribute(.bujoFolded, at: index, longestEffectiveRange: &range,
                                in: NSRange(location: 0, length: storage.length)) != nil else { return nil }
        return range
    }

    /// Whether `toggleFold` would do anything: the line is folded, or has lines nested under it.
    func canFold(lineRange: NSRange) -> Bool {
        if foldedRange(at: NSMaxRange(lineRange)) != nil { return true }
        let rest = text.substring(from: lineRange.location).components(separatedBy: "\n")
        return Outline.childCount(of: 0, in: CodeBlocks.masked(rest)) > 0
    }

    /// Folds or unfolds the lines nested under the line at `lineRange` (its text, without the
    /// line break). Returns false when there is nothing nested to fold.
    @discardableResult
    func toggleFold(lineRange: NSRange) -> Bool {
        let lineBreak = NSMaxRange(lineRange)
        if let existing = foldedRange(at: lineBreak) {
            setFolded(false, range: existing)
            return true
        }

        // Lines from this one to the end of the page; count the ones nested under it
        let rest = text.substring(from: lineRange.location).components(separatedBy: "\n")
        let children = Outline.childCount(of: 0, in: CodeBlocks.masked(rest))
        guard children > 0 else { return false }

        let childrenLength = rest[1...children].reduce(0) { $0 + ($1 as NSString).length + 1 } - 1
        setFolded(true, range: NSRange(location: lineBreak, length: 1 + childrenLength))
        return true
    }

    func setFolded(_ folded: Bool, range: NSRange) {
        guard let storage = textStorage, let layoutManager else { return }
        if folded {
            storage.addAttribute(.bujoFolded, value: true, range: range)
        } else {
            storage.removeAttribute(.bujoFolded, range: range)
        }
        layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        needsDisplay = true
    }

    /// Unfolds any fold an edit would touch, so nothing is ever changed out of sight.
    func unfoldTouching(_ range: NSRange) {
        let probes = range.length == 0
            ? [range.location]                                   // typing: only strictly inside a fold
            : Array(max(0, range.location - 1)...NSMaxRange(range)) // deleting: the edges count too
        for index in probes {
            guard let folded = foldedRange(at: index) else { continue }
            if range.length == 0 && index == folded.location { continue } // end of the parent line: fine
            setFolded(false, range: folded)
        }
    }

    /// Keeps the caret out of folded text: stepping right jumps past the fold, anything else
    /// lands at the end of the folded item's line.
    func selectionAvoidingFolds(from old: NSRange, to new: NSRange) -> NSRange {
        guard new.length == 0 else { return new }
        // Inside a fold, or just past its end (which looks like the end of the item's line,
        // but typing there would go into the hidden last line)
        let folded = foldedRange(at: new.location) ?? (new.location > 0 ? foldedRange(at: new.location - 1) : nil)
        guard let folded, new.location > folded.location, new.location <= NSMaxRange(folded) else { return new }

        let steppingRight = old.length == 0 && new.location == old.location + 1
        if steppingRight, NSMaxRange(folded) < text.length {
            return NSRange(location: NSMaxRange(folded) + 1, length: 0)
        }
        return NSRange(location: folded.location, length: 0)
    }

    /// The "⋯ 3" badge after each folded item.
    func drawFoldBadges() {
        guard let storage = textStorage, let layoutManager, let textContainer else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: Styler.bodySize - 3, weight: .semibold),
            .foregroundColor: Theme.current.secondaryText,
        ]
        storage.enumerateAttribute(.bujoFolded, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil, range.location > 0 else { return }
            let hidden = text.substring(with: range).components(separatedBy: "\n").count { !isBlank($0) }
            let badge = NSAttributedString(string: "⋯ \(hidden)", attributes: attributes)

            // Just after the last visible character of the folded item's line
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: range.location - 1, length: 1),
                                                  actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            let size = badge.size()
            let pill = NSRect(x: rect.maxX + textContainerOrigin.x + 8,
                              y: rect.midY + textContainerOrigin.y - size.height / 2 - 1,
                              width: size.width + 12, height: size.height + 2)
            Theme.current.text.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            badge.draw(at: NSPoint(x: pill.minX + 6, y: pill.minY + 1))
        }
    }
}
