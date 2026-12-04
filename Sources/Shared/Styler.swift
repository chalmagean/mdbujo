#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// Marks text hidden by a fold.
    static let bujoFolded = NSAttributedString.Key("bujoFolded")
    /// Marks a task's "•", drawn as a square in this colour.
    static let bujoSquare = NSAttributedString.Key("bujoSquare")
    /// Marks a quote line; a bar is drawn this far (an NSNumber, in points) from the line's left edge.
    static let bujoQuoteBar = NSAttributedString.Key("bujoQuoteBar")
    /// Marks a divider's "---", drawn as a line across the page in this colour.
    static let bujoRule = NSAttributedString.Key("bujoRule")
    /// Marks Markdown markers ("**", "#", a link's "](…)"…) that Hybrid and Rendered hide.
    static let bujoMarkup = NSAttributedString.Key("bujoMarkup")
}

/// Live styling of BuJo Markdown: the text stays plain, attributes make it readable.
/// With a paper grid on (see `Paper`), every line height and column snaps to the grid.
enum Styler {
    static var bodySize: CGFloat { fonts.size }
    static var bodyFont: NSFont { fonts.body }
    static var boldFont: NSFont { fonts.bold }
    static var eventSymbolFont: NSFont { fonts.eventSymbol }
    static var monoFont: NSFont { fonts.mono }

    /// How much larger than standard the text is, for the columns that hold it.
    private static var scale: CGFloat { fonts.size / TextSize.standard }

    /// The gap below each line, when the paper has no grid to set it.
    static var lineSpacing: CGFloat { LineSpacing.current * scale }

    /// The extra gap above each entry or line of text. On the iPhone it makes a one-line entry 44 pt tall, enough for a finger,
    /// while the lines of a longer entry stay close together.
    private static var entrySpacing: CGFloat {
        #if os(macOS)
        return 0
        #else
        return 12 * scale
        #endif
    }

    /// The fonts for the chosen text size, made again only when it changes.
    private static var fonts: Fonts {
        let size = CGFloat(TextSize.current)
        if let cachedFonts, cachedFonts.size == size { return cachedFonts }
        let fonts = Fonts(size: size)
        cachedFonts = fonts
        return fonts
    }
    private static var cachedFonts: Fonts?

    private struct Fonts {
        let size: CGFloat
        let body, bold, eventSymbol, mono: NSFont
        /// The monthly calendar's day numbers and weekdays, and how wide they get.
        let day, weekday: NSFont
        let digitWidth, widestWeekday: CGFloat

        init(size: CGFloat) {
            self.size = size
            body = NSFont.systemFont(ofSize: size)
            bold = NSFont.systemFont(ofSize: size, weight: .semibold)
            eventSymbol = NSFont.systemFont(ofSize: size - 5, weight: .bold)
            mono = NSFont.monospacedSystemFont(ofSize: size - 1, weight: .regular)

            let weekday = NSFont.systemFont(ofSize: size - 2, weight: .medium)
            self.weekday = weekday
            day = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
            digitWidth = Styler.width("0", day)
            widestWeekday = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map { Styler.width($0, weekday) }.max()!
        }
    }

    /// The slanted version of a font, keeping its size and weight.
    private static func italic(_ font: NSFont) -> NSFont {
        let descriptor = font.fontDescriptor
        #if os(macOS)
        return NSFont(descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)), size: 0) ?? font
        #else
        let slanted = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic))
        return slanted.map { UIFont(descriptor: $0, size: 0) } ?? font
        #endif
    }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: Theme.current.text, .paragraphStyle: plainParagraph(level: 0)]
    }

    /// A paragraph style. On a grid, lines are exactly `rows` grid rows tall with no extra spacing,
    /// so every baseline lands on the grid; otherwise lines get a little breathing room.
    static func paragraph(headIndent: CGFloat = 0, firstLineHeadIndent: CGFloat = 0,
                          spacingBefore: CGFloat = 0, rows: Int = 1, extraLineSpacing: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.headIndent = headIndent
        style.firstLineHeadIndent = firstLineHeadIndent
        if let grid = Paper.grid {
            style.minimumLineHeight = grid * CGFloat(rows)
            style.maximumLineHeight = grid * CGFloat(rows)
        } else {
            style.lineSpacing = lineSpacing + extraLineSpacing
            style.paragraphSpacing = lineSpacing
            style.paragraphSpacingBefore = spacingBefore
        }
        return style
    }

    static func width(_ string: String, _ font: NSFont) -> CGFloat {
        NSAttributedString(string: string, attributes: [.font: font]).size().width
    }

    /// Restyles every line touching `range`. `raw` shows the text as it is in the file: every symbol
    /// in place, nothing hidden or drawn over, only colours and fonts.
    static func style(_ storage: NSTextStorage, in range: NSRange, raw: Bool = false) {
        let text = storage.string as NSString
        let lines = text.lineRange(for: range)
        let blocks = CodeBlocks.find(in: storage.string).filter { NSIntersectionRange($0.range, lines).length > 0 }
        let codeXs = blocks.map { codeX(of: $0, in: text) }
        text.enumerateSubstrings(in: lines, options: [.byLines, .substringNotRequired]) { _, lineRange, fullRange, _ in
            let code = blocks.firstIndex { NSLocationInRange(lineRange.location, $0.range) }
            keepingFolds(storage, in: fullRange) {
                if let code {
                    styleCodeLine(storage, lineRange: fullRange, block: blocks[code], x: codeXs[code])
                } else {
                    // The line break too: it's all a blank line has to set its height
                    storage.setAttributes(baseAttributes, range: fullRange)
                    if raw {
                        storage.addAttribute(.paragraphStyle, value: paragraph(spacingBefore: entrySpacing), range: fullRange)
                    }
                    styleLine(storage, lineRange: lineRange, raw: raw)
                }
            }
        }
        blocks.forEach { colorCode(storage, block: $0, in: lines) }
    }

    static func styleAll(_ storage: NSTextStorage, raw: Bool = false) {
        storage.beginEditing()
        style(storage, in: NSRange(location: 0, length: storage.length), raw: raw)
        storage.endEditing()
    }

    // MARK: - Lines

    /// Folding is view state, not style: keep it across the restyle.
    private static func keepingFolds(_ storage: NSTextStorage, in range: NSRange, restyle: () -> Void) {
        var foldedRanges: [NSRange] = []
        storage.enumerateAttribute(.bujoFolded, in: range) { value, range, _ in
            if value != nil { foldedRanges.append(range) }
        }
        restyle()
        foldedRanges.forEach { storage.addAttribute(.bujoFolded, value: true, range: $0) }
    }

    private static func styleLine(_ storage: NSTextStorage, lineRange: NSRange, raw: Bool = false) {
        guard lineRange.length > 0 else { return }
        let line = (storage.string as NSString).substring(with: lineRange)
        defer {
            for range in Markup.hiddenRanges(in: line) {
                storage.addAttribute(.bujoMarkup, value: true,
                                     range: NSRange(location: lineRange.location + range.location, length: range.length))
            }
        }

        if raw {
            // Only headings get their size; everything else keeps its symbols where they are
            if let level = headingLevel(line) { styleHeading(storage, lineRange: lineRange, line: line, level: level) }
            styleInline(storage, lineRange: lineRange, line: line)
            return
        }

        if isUnderCalendarDay(storage, lineRange: lineRange, line: line) {
            styleCalendarContinuation(storage, lineRange: lineRange, line: line)
        } else if let level = headingLevel(line) {
            styleHeading(storage, lineRange: lineRange, line: line, level: level)
        } else if MarkdownBlocks.isDivider(line) {
            styleDivider(storage, lineRange: lineRange)
        } else if let quote = MarkdownBlocks.quote(line) {
            // ">" alone too: an empty migrated task is written "> ", with its space
            styleQuote(storage, lineRange: lineRange, indent: quote.indent)
        } else if let bullet = BulletLine.parse(line) {
            styleBullet(storage, lineRange: lineRange, bullet: bullet)
        } else if let item = MarkdownBlocks.numbered(line) {
            styleNumbered(storage, lineRange: lineRange, item: item)
        } else if MarkdownBlocks.isTableRow(line) {
            styleTableRow(storage, lineRange: lineRange, line: line)
        } else if let match = calendarDay.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
            styleCalendarLine(storage, lineRange: lineRange, match: match)
        } else {
            stylePlain(storage, lineRange: lineRange, line: line)
        }
        styleInline(storage, lineRange: lineRange, line: line)
    }

    /// The line before the one at `lineRange`, without its line break; nil on the first line.
    private static func previousLine(_ storage: NSTextStorage, before lineRange: NSRange) -> String? {
        guard lineRange.location > 0 else { return nil }
        let text = storage.string as NSString
        let previous = text.lineRange(for: NSRange(location: lineRange.location - 1, length: 0))
        return text.substring(with: previous).trimmingCharacters(in: .newlines)
    }

    // MARK: - Markdown blocks

    /// "---" is hidden and a line drawn across the page instead.
    private static func styleDivider(_ storage: NSTextStorage, lineRange: NSRange) {
        storage.addAttributes([.foregroundColor: NSColor.clear, .bujoRule: Theme.current.faintText], range: lineRange)
    }

    /// The ">" is hidden and a bar drawn in the bullet column; the text lines up with bullets' text.
    private static func styleQuote(_ storage: NSTextStorage, lineRange: NSRange, indent: String) {
        let text = storage.string as NSString
        let level = indentWidth(of: indent) / 2
        let indentLength = indent.utf16.count
        let textX = bulletTextX(level: level)
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)
        let marker = NSRange(location: lineRange.location + indentLength, length: 1)
        storage.addAttributes([.foregroundColor: NSColor.clear, .kern: -width(text.substring(with: marker), bodyFont)],
                              range: marker)
        storage.addAttributes([
            .foregroundColor: Theme.current.secondaryText,
            .bujoQuoteBar: NSNumber(value: Double(bulletX(level: level) + BulletColumns.symbolWidth / 2 - 1.5)),
            .paragraphStyle: paragraph(headIndent: textX, firstLineHeadIndent: textX, spacingBefore: entrySpacing),
        ], range: lineRange)
        storage.addAttribute(.foregroundColor, value: NSColor.clear, range: marker)
        let quoted = NSRange(location: NSMaxRange(marker), length: NSMaxRange(lineRange) - NSMaxRange(marker))
        storage.addAttribute(.font, value: italic(bodyFont), range: quoted)
        // The line break too, so the lines of a quote make one run, drawn as one bar
        let lineBreak = NSRange(location: NSMaxRange(lineRange), length: 1)
        if NSMaxRange(lineBreak) <= storage.length {
            storage.addAttribute(.bujoQuoteBar, value: NSNumber(value: Double(bulletX(level: level) + BulletColumns.symbolWidth / 2 - 1.5)),
                                 range: lineBreak)
        }
    }

    /// The number sits in the bullet column, the text where bullets' text starts.
    private static func styleNumbered(_ storage: NSTextStorage, lineRange: NSRange, item: NumberedLine) {
        let level = indentWidth(of: item.indent) / 2
        let indentLength = item.indent.utf16.count
        let x = bulletX(level: level)
        let textX = bulletTextX(level: level)
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)

        let number = "\(item.number)\(item.delimiter)"
        let numberRange = NSRange(location: lineRange.location + indentLength, length: number.utf16.count)
        storage.addAttribute(.foregroundColor, value: Theme.current.secondaryText, range: numberRange)
        let numberWidth = width(number, bodyFont)
        let spaceWidth = width(" ", bodyFont)
        let spaceRange = NSRange(location: NSMaxRange(numberRange), length: 1)
        if NSMaxRange(spaceRange) <= NSMaxRange(lineRange) {
            storage.addAttribute(.kern, value: max(0, textX - x - numberWidth - spaceWidth), range: spaceRange)
        }
        // A long number pushes its text right; wrapped lines follow the text
        let headIndent = max(textX, x + numberWidth + spaceWidth)
        storage.addAttribute(.paragraphStyle, value: paragraph(headIndent: headIndent, firstLineHeadIndent: x,
                                                              spacingBefore: entrySpacing),
                             range: lineRange)
    }

    /// Table rows in a monospaced font, so padded columns line up; the header row in bold,
    /// the separator and the pipes faint.
    private static func styleTableRow(_ storage: NSTextStorage, lineRange: NSRange, line: String) {
        let theme = Theme.current
        let isHeader = previousLine(storage, before: lineRange).map { !MarkdownBlocks.isTableRow($0) } ?? true
        let font = isHeader ? NSFont.monospacedSystemFont(ofSize: monoFont.pointSize, weight: .semibold) : monoFont
        stylePlain(storage, lineRange: lineRange, line: line)
        storage.addAttribute(.font, value: font, range: lineRange)
        if MarkdownBlocks.isTableSeparator(line) {
            storage.addAttribute(.foregroundColor, value: theme.faintText, range: lineRange)
            return
        }
        let ns = line as NSString
        for offset in 0..<ns.length where ns.character(at: offset) == 0x7C {   // "|"
            storage.addAttribute(.foregroundColor, value: theme.faintText,
                                 range: NSRange(location: lineRange.location + offset, length: 1))
        }
    }

    // MARK: - Plain text

    /// Plain text lines up with the text of bullets at the same level.
    private static func plainParagraph(level: Int) -> NSParagraphStyle {
        let x = bulletTextX(level: level)
        return paragraph(headIndent: x, firstLineHeadIndent: x, spacingBefore: entrySpacing)
    }

    private static func stylePlain(_ storage: NSTextStorage, lineRange: NSRange, line: String) {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        guard !indent.isEmpty else { return }
        zeroWidthIndent(storage, location: lineRange.location, length: indent.utf16.count)
        storage.addAttribute(.paragraphStyle, value: plainParagraph(level: indentWidth(of: line) / 2), range: lineRange)
    }

    // MARK: - Headings

    private static func headingLevel(_ line: String) -> Int? {
        let content = line.drop { $0 == " " || $0 == "\t" }
        let hashes = content.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), content.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    /// Headings start at the left edge, and move one nesting level right per indent.
    private static func styleHeading(_ storage: NSTextStorage, lineRange: NSRange, line: String, level: Int) {
        let font = HeadingSettings.font(level: level)
        let theme = Theme.current
        let indentLength = line.prefix { $0 == " " || $0 == "\t" }.utf16.count
        let x = CGFloat(indentWidth(of: line) / 2) * BulletColumns.levelWidth

        // On a grid, a heading takes as many whole rows as it needs
        var rows = 1
        if let grid = Paper.grid {
            rows = Int((NSLayoutManager().defaultLineHeight(for: font) / grid).rounded(.up))
        }
        storage.addAttributes([
            .font: font,
            .foregroundColor: theme.heading,
            .paragraphStyle: paragraph(headIndent: x, firstLineHeadIndent: x,
                                       spacingBefore: level == 1 ? 4 : 12, rows: rows),
        ], range: lineRange)
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)
        storage.addAttribute(.foregroundColor, value: theme.faintText,
                             range: NSRange(location: lineRange.location + indentLength, length: level))
    }

    // MARK: - Bullets

    /// Fixed columns for bullet lines, so symbols of different widths still line up:
    /// [signifier gutter][indent levels][bullet column][text…]. On a grid each is one cell,
    /// with the symbols centred in their cell.
    private enum BulletColumns {
        static var signifierWidth: CGFloat { Paper.grid ?? 16 * scale }
        static var levelWidth: CGFloat { Paper.grid ?? 24 * scale }
        static var symbolWidth: CGFloat { Paper.grid ?? 22 * scale }

        /// Offset that centres a glyph in its grid cell (none without a grid).
        static func centring(_ glyphWidth: CGFloat, in cell: CGFloat) -> CGFloat {
            Paper.grid == nil ? 0 : max(0, (cell - glyphWidth) / 2)
        }
    }

    /// Where the bullets of a nesting level start, past the signifier gutter.
    static func bulletX(level: Int) -> CGFloat {
        BulletColumns.signifierWidth + CGFloat(level) * BulletColumns.levelWidth
    }

    /// Where the text after those bullets starts.
    static func bulletTextX(level: Int) -> CGFloat {
        bulletX(level: level) + BulletColumns.symbolWidth
    }

    /// `bulletX` overrides where the bullet sits (used for entries under a calendar day).
    private static func styleBullet(_ storage: NSTextStorage, lineRange: NSRange, bullet: BulletLine,
                                    bulletX overrideX: CGFloat? = nil) {
        let text = storage.string as NSString
        let lineEnd = NSMaxRange(lineRange)
        let indentLength = (bullet.indent as NSString).length
        var cursor = lineRange.location + indentLength
        let spaceWidth = width(" ", bodyFont)

        // Where this line's bullet column starts: past the signifier gutter and its nesting level
        let bulletX = overrideX ?? self.bulletX(level: bullet.level)
        let textX = bulletX + BulletColumns.symbolWidth

        // Indent spaces take no room themselves; the paragraph indent places the line instead
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)

        let symbolRange = NSRange(location: cursor + (bullet.signifier == nil ? 0 : 2), length: 1)
        let symbolFont = bullet.bullet == .event ? eventSymbolFont : boldFont
        let symbolWidth = width(text.substring(with: symbolRange), symbolFont)
        let symbolStart = bulletX + BulletColumns.centring(symbolWidth, in: BulletColumns.symbolWidth)
        var lineStart = symbolStart

        // Signifier, hanging in the gutter left of the bullet
        if let signifier = bullet.signifier {
            let signifierRange = NSRange(location: cursor, length: 1)
            storage.addAttributes([
                .font: boldFont,
                .foregroundColor: signifier == .priority ? Theme.current.priority : Theme.current.inspiration,
            ], range: signifierRange)
            let signifierWidth = width(text.substring(with: signifierRange), boldFont)
            lineStart = bulletX - BulletColumns.signifierWidth
                + BulletColumns.centring(signifierWidth, in: BulletColumns.signifierWidth)
            storage.addAttributes([.font: bodyFont, .kern: symbolStart - lineStart - signifierWidth - spaceWidth],
                                  range: NSRange(location: cursor + 1, length: 1))
            cursor += 2
        }

        // Bullet symbol, then a space stretched so the text starts at its column
        storage.addAttributes([.font: symbolFont, .foregroundColor: symbolColor(bullet)], range: symbolRange)
        if bullet.bullet == .event {
            // The ○ glyph is large; a smaller one, raised to sit on the text's midline
            storage.addAttribute(.baselineOffset, value: 2, range: symbolRange)
        }
        if bullet.bullet == .task {
            storage.addAttributes([.foregroundColor: NSColor.clear, .bujoSquare: Theme.current.faintText], range: symbolRange)
        }
        let spaceRange = NSRange(location: cursor + 1, length: 1)
        if NSMaxRange(spaceRange) <= lineEnd {
            storage.addAttributes([.font: bodyFont, .kern: textX - symbolStart - symbolWidth - spaceWidth],
                                  range: spaceRange)
        }

        // Text after the symbol
        let textStart = cursor + 2
        let textRange = NSRange(location: textStart, length: max(0, NSMaxRange(lineRange) - textStart))
        if bullet.bullet.isClosedTask || bullet.isCancelled {
            storage.addAttribute(.foregroundColor, value: Theme.current.secondaryText, range: textRange)
        }
        if bullet.isCancelled {
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: Theme.current.faintText], range: textRange)
        }

        // Wrapped lines align with the text column
        storage.addAttribute(.paragraphStyle, value: paragraph(headIndent: textX, firstLineHeadIndent: lineStart,
                                                              spacingBefore: entrySpacing),
                             range: lineRange)
    }

    private static func symbolColor(_ bullet: BulletLine) -> NSColor {
        let theme = Theme.current
        if bullet.isCancelled { return theme.faintText }
        switch bullet.bullet {
        case .task: return theme.text
        case .done: return theme.done
        case .migrated, .scheduled: return theme.migrated
        case .event: return theme.event
        case .note, .waiting: return theme.secondaryText
        }
    }

    /// Makes leading whitespace take no horizontal space (the paragraph indent positions the line).
    static func zeroWidthIndent(_ storage: NSTextStorage, location: Int, length: Int) {
        let text = storage.string as NSString
        for offset in 0..<length {
            let range = NSRange(location: location + offset, length: 1)
            storage.addAttributes([.font: bodyFont, .kern: -width(text.substring(with: range), bodyFont)], range: range)
        }
    }

    // MARK: - Monthly calendar table

    /// Column layout for monthly-log calendar lines ("06 Sun Dentist"), drawn as a table:
    /// day numbers right-aligned, weekdays in their own column, and entries on one left edge.
    /// On a grid the columns are whole cells. Only attributes change; the file keeps "06 Sun …".
    private enum CalendarColumns {
        static var dayFont: NSFont { fonts.day }
        static var weekdayFont: NSFont { fonts.weekday }
        static var digitWidth: CGFloat { fonts.digitWidth }
        static var widestWeekday: CGFloat { fonts.widestWeekday }

        /// Where a two-digit day number starts (digits are right-aligned against the weekday).
        static var dayStart: CGFloat {
            guard Paper.grid != nil else { return 0 }
            return (Paper.snap(digitWidth * 2 + 2) - digitWidth * 2) / 2
        }
        /// Where the weekday column starts.
        static var weekdayX: CGFloat {
            guard Paper.grid != nil else { return digitWidth * 2 + 10 }
            // Weekdays sit in the cells after the day, centred as a group
            return Paper.snap(digitWidth * 2 + 2) + (Paper.snap(widestWeekday + 4) - widestWeekday) / 2
        }
        /// Where the entry text starts.
        static var textX: CGFloat {
            guard Paper.grid != nil else { return weekdayX + widestWeekday + 12 }
            return Paper.snap(digitWidth * 2 + 2) + Paper.snap(widestWeekday + 4)
        }
    }

    /// An indented line belonging to the calendar day above it (more entries for that day).
    private static func isUnderCalendarDay(_ storage: NSTextStorage, lineRange: NSRange, line: String) -> Bool {
        guard let first = line.first, first == " " || first == "\t", !isBlank(line) else { return false }
        let text = storage.string as NSString
        var location = lineRange.location

        // Walk up past other indented lines to the day line that owns them
        while location > 0 {
            let previousRange = text.lineRange(for: NSRange(location: location - 1, length: 0))
            let previous = text.substring(with: previousRange).trimmingCharacters(in: .newlines)
            if let first = previous.first, first == " " || first == "\t", !isBlank(previous) {
                location = previousRange.location
                continue
            }
            return LineEditing.isCalendarLine(previous)
        }
        return false
    }

    /// Places an indented line under a calendar day in that day's text column.
    private static func styleCalendarContinuation(_ storage: NSTextStorage, lineRange: NSRange, line: String) {
        if let bullet = BulletLine.parse(line) {
            styleBullet(storage, lineRange: lineRange, bullet: bullet, bulletX: CalendarColumns.textX)
            return
        }
        // Plain text: the indent takes no room, the paragraph starts at the text column
        let indentLength = (line.prefix { $0 == " " || $0 == "\t" } as Substring).utf16.count
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)
        storage.addAttribute(.paragraphStyle,
                             value: paragraph(headIndent: CalendarColumns.textX, firstLineHeadIndent: CalendarColumns.textX,
                                              extraLineSpacing: 1),
                             range: lineRange)
    }

    private static func styleCalendarLine(_ storage: NSTextStorage, lineRange: NSRange, match: NSTextCheckingResult) {
        let text = storage.string as NSString
        let start = lineRange.location
        let dayRange = NSRange(location: start + match.range(at: 1).location, length: match.range(at: 1).length)
        let weekdayRange = NSRange(location: start + match.range(at: 2).location, length: match.range(at: 2).length)
        let dayText = text.substring(with: dayRange)
        let weekday = text.substring(with: weekdayRange)
        let accent = weekday == "Sat" || weekday == "Sun" ? Theme.current.weekend : Theme.current.secondaryText

        // Day number, right-aligned in a two-digit column
        storage.addAttributes([.font: CalendarColumns.dayFont, .foregroundColor: accent], range: dayRange)
        var lineStart = CalendarColumns.dayStart
        if dayText.count == 1 {
            lineStart += CalendarColumns.digitWidth                  // "1 Mon": push the digit right
        } else if dayText.hasPrefix("0") {
            storage.addAttribute(.foregroundColor, value: NSColor.clear,  // "01": hide the leading zero
                                 range: NSRange(location: dayRange.location, length: 1))
        }

        // Space after the day: stretch it so the weekday starts at its column
        let dayEnd = CalendarColumns.dayStart + CalendarColumns.digitWidth * 2
        storage.addAttributes([.font: CalendarColumns.dayFont,
                               .kern: CalendarColumns.weekdayX - dayEnd - width(" ", CalendarColumns.dayFont)],
                              range: NSRange(location: NSMaxRange(dayRange), length: 1))

        // Weekday, then a space stretched so the entry starts at the text column
        storage.addAttributes([.font: CalendarColumns.weekdayFont, .foregroundColor: accent], range: weekdayRange)
        let secondSpace = NSRange(location: NSMaxRange(weekdayRange), length: 1)
        if NSMaxRange(secondSpace) <= NSMaxRange(lineRange), text.substring(with: secondSpace) == " " {
            let used = CalendarColumns.weekdayX + width(weekday, CalendarColumns.weekdayFont)
                + width(" ", CalendarColumns.weekdayFont)
            storage.addAttributes([.font: CalendarColumns.weekdayFont, .kern: CalendarColumns.textX - used],
                                  range: secondSpace)
        }

        // Wrapped entries stay in the text column
        storage.addAttribute(.paragraphStyle,
                             value: paragraph(headIndent: CalendarColumns.textX, firstLineHeadIndent: lineStart,
                                              extraLineSpacing: 1),
                             range: lineRange)
    }

    // MARK: - Inline Markdown

    /// "06 Sun …" or "6 Sun …": group 1 is the day number, group 2 the weekday.
    private static let calendarDay = try! NSRegularExpression(pattern: "^(\\d{1,2}) (Mon|Tue|Wed|Thu|Fri|Sat|Sun)\\b")
    private static let strike = try! NSRegularExpression(pattern: "~~(?=\\S)(.+?)(?<=\\S)~~")
    private static let link = try! NSRegularExpression(pattern: "\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)")
    private static let bareURL = try! NSRegularExpression(pattern: "(?<![(\\[])https?://[^\\s)]+")
    private static let tag = try! NSRegularExpression(pattern: "(?<=^|\\s)#[\\p{L}][\\p{L}\\p{N}_-]*")
    /// Links on a scheduled task's target ("→ 2027-01-15") use this scheme; the editor opens the page.
    static let scheduleTargetScheme = "mdbujo-target"
    /// Links on an @mention use this scheme; the editor shows the lines that mention the person.
    static let personScheme = "mdbujo-person"

    /// The name or date one of these links holds. On the iPhone, `URL.path` is empty for them.
    static func target(of link: URL) -> String {
        URLComponents(url: link, resolvingAgainstBaseURL: false)?.path ?? ""
    }

    private static func styleInline(_ storage: NSTextStorage, lineRange: NSRange, line: String) {
        let local = NSRange(location: 0, length: (line as NSString).length)
        func each(_ regex: NSRegularExpression, _ apply: (NSTextCheckingResult, NSRange) -> Void) {
            for match in regex.matches(in: line, range: local) {
                apply(match, NSRange(location: lineRange.location + match.range.location, length: match.range.length))
            }
        }
        let theme = Theme.current
        func marker(_ location: Int, _ length: Int) {
            storage.addAttribute(.foregroundColor, value: theme.faintText,
                                 range: NSRange(location: location, length: length))
        }

        func emphasise(_ emphasis: Emphasis, _ font: (NSFont) -> NSFont) {
            let length = emphasis.marker.utf16.count
            for span in emphasis.spans(in: line) {
                let range = NSRange(location: lineRange.location + span.location, length: span.length)
                storage.enumerateAttribute(.font, in: range) { current, part, _ in
                    storage.addAttribute(.font, value: font(current as? NSFont ?? bodyFont), range: part)
                }
                marker(range.location, length)
                marker(NSMaxRange(range) - length, length)
            }
        }
        // Headings may be semibold already, so bold has to be heavier there
        let isHeading = headingLevel(line) != nil
        emphasise(.bold) { isHeading ? NSFont.systemFont(ofSize: $0.pointSize, weight: .heavy) : boldFont }
        emphasise(.italic, italic)
        each(strike) { _, range in
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            marker(range.location, 2)
            marker(NSMaxRange(range) - 2, 2)
        }
        for span in InlineCode.spans(in: line) {
            storage.addAttributes([.font: monoFont,
                                   .backgroundColor: theme.text.withAlphaComponent(0.07)],
                                  range: NSRange(location: lineRange.location + span.location, length: span.length))
        }
        each(link) { match, range in
            let urlString = (line as NSString).substring(with: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: theme.faintText, range: range)
            let textRange = NSRange(location: lineRange.location + match.range(at: 1).location, length: match.range(at: 1).length)
            if let url = URL(string: urlString) {
                storage.addAttribute(.link, value: url, range: textRange)
            }
        }
        each(bareURL) { match, range in
            if let url = URL(string: (line as NSString).substring(with: match.range)) {
                storage.addAttribute(.link, value: url, range: range)
            }
        }
        each(tag) { _, range in
            storage.addAttributes([.foregroundColor: theme.tag, .font: boldFont], range: range)
        }
        for mention in Mentions.matches(in: line) {
            let range = NSRange(location: lineRange.location + mention.range.location, length: mention.range.length)
            var components = URLComponents()
            components.scheme = personScheme
            components.path = mention.name
            storage.addAttribute(.font, value: boldFont, range: range)
            if let url = components.url {
                storage.addAttribute(.link, value: url, range: range)
            }
        }
        if let pointed = ScheduleTarget.pointed(in: line) {
            let range = NSRange(location: lineRange.location + pointed.range.location, length: pointed.range.length)
            var components = URLComponents()
            components.scheme = scheduleTargetScheme
            components.path = pointed.target.label
            if let url = components.url {
                storage.addAttribute(.link, value: url, range: range)
            }
        }
    }
}

extension NSLayoutManager {
    /// Draws quotes' bars and dividers' lines.
    func drawBlockMarks(forGlyphRange glyphs: NSRange, at origin: CGPoint, in context: CGContext?) {
        guard let textStorage, let context else { return }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        func isFolded(_ range: NSRange) -> Bool {
            textStorage.attribute(.bujoFolded, at: range.location, effectiveRange: nil) != nil
        }

        textStorage.enumerateAttribute(.bujoQuoteBar, in: characters) { value, range, _ in
            guard let x = value as? NSNumber, range.length > 0, !isFolded(range) else { return }
            let glyphRange = self.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var top = CGFloat.infinity, bottom = -CGFloat.infinity, left: CGFloat = 0
            enumerateLineFragments(forGlyphRange: glyphRange) { row, _, _, _, _ in
                top = min(top, row.minY)
                bottom = max(bottom, row.maxY)
                left = row.minX
            }
            guard top < bottom else { return }
            let bar = CGRect(x: origin.x + left + CGFloat(x.doubleValue), y: origin.y + top, width: 3, height: bottom - top)
            context.saveGState()
            context.setFillColor(Theme.current.faintText.cgColor)
            context.addPath(CGPath(roundedRect: bar, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            context.fillPath()
            context.restoreGState()
        }

        textStorage.enumerateAttribute(.bujoRule, in: characters) { value, range, _ in
            guard let color = value as? NSColor, range.length > 0, !isFolded(range) else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let row = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let used = lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            let y = (origin.y + used.midY).rounded() + 0.5
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(1)
            context.move(to: CGPoint(x: origin.x + row.minX + Styler.bulletX(level: 0), y: y))
            context.addLine(to: CGPoint(x: origin.x + row.maxX - Styler.bulletX(level: 0), y: y))
            context.strokePath()
            context.restoreGState()
        }
    }

    /// Draws a square over each task's "•". The file keeps the dot.
    func drawTaskSquares(forGlyphRange glyphs: NSRange, at origin: CGPoint, in context: CGContext?) {
        guard let textStorage, let context else { return }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        textStorage.enumerateAttribute(.bujoSquare, in: characters) { value, range, _ in
            guard let color = value as? NSColor,
                  textStorage.attribute(.bujoFolded, at: range.location, effectiveRange: nil) == nil,
                  let font = textStorage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return }
            let glyph = glyphIndexForCharacter(at: range.location)
            let row = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let dot = location(forGlyphAt: glyph)

            // Centred where the dot was, halfway up the capital letters
            let size = (font.pointSize * 0.7).rounded()
            let x = origin.x + row.minX + dot.x + Styler.width("•", font) / 2
            let y = origin.y + row.minY + dot.y - font.capHeight / 2
            let square = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size).insetBy(dx: 0.5, dy: 0.5)
            context.saveGState()
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(1)
            context.addPath(CGPath(roundedRect: square, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
            context.strokePath()
            context.restoreGState()
        }
    }
}
