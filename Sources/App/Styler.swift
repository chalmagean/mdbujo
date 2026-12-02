import AppKit

/// Live styling of BuJo Markdown: the text stays plain, attributes make it readable.
enum Styler {
    static let bodySize: CGFloat = 15
    static let bodyFont = NSFont.systemFont(ofSize: bodySize)
    static let boldFont = NSFont.systemFont(ofSize: bodySize, weight: .semibold)
    static let eventSymbolFont = NSFont.systemFont(ofSize: bodySize - 5, weight: .bold)
    static let monoFont = NSFont.monospacedSystemFont(ofSize: bodySize - 1, weight: .regular)
    static let italicFont: NSFont = {
        let descriptor = bodyFont.fontDescriptor.withSymbolicTraits(.italic)
        return NSFont(descriptor: descriptor, size: bodySize) ?? bodyFont
    }()

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph(headIndent: 0)]
    }

    static func paragraph(headIndent: CGFloat, spacingBefore: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = 3
        style.paragraphSpacingBefore = spacingBefore
        style.headIndent = headIndent
        return style
    }

    /// Restyles every line touching `range`.
    static func style(_ storage: NSTextStorage, in range: NSRange) {
        let text = storage.string as NSString
        let lines = text.lineRange(for: range)
        text.enumerateSubstrings(in: lines, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            styleLine(storage, lineRange: lineRange)
        }
    }

    static func styleAll(_ storage: NSTextStorage) {
        storage.beginEditing()
        style(storage, in: NSRange(location: 0, length: storage.length))
        storage.endEditing()
    }

    // MARK: - Lines

    private static func styleLine(_ storage: NSTextStorage, lineRange: NSRange) {
        // Folding is view state, not style: keep it across the restyle
        var foldedRanges: [NSRange] = []
        storage.enumerateAttribute(.bujoFolded, in: lineRange) { value, range, _ in
            if value != nil { foldedRanges.append(range) }
        }
        defer { foldedRanges.forEach { storage.addAttribute(.bujoFolded, value: true, range: $0) } }

        storage.setAttributes(baseAttributes, range: lineRange)
        guard lineRange.length > 0 else { return }
        let line = (storage.string as NSString).substring(with: lineRange)

        if let level = headingLevel(line) {
            styleHeading(storage, lineRange: lineRange, level: level)
        } else if isUnderCalendarDay(storage, lineRange: lineRange, line: line) {
            styleCalendarContinuation(storage, lineRange: lineRange, line: line)
        } else if let bullet = BulletLine.parse(line) {
            styleBullet(storage, lineRange: lineRange, bullet: bullet)
        } else if let match = calendarDay.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
            styleCalendarLine(storage, lineRange: lineRange, match: match)
        }
        styleInline(storage, lineRange: lineRange, line: line)
    }

    // MARK: - Monthly calendar table

    /// Column layout for monthly-log calendar lines ("06 Sun Dentist"), drawn as a table:
    /// day numbers right-aligned, weekdays in their own column, and entries on one left edge.
    /// Only attributes change; the file keeps the plain "06 Sun …" text.
    private enum CalendarColumns {
        static let dayFont = NSFont.monospacedDigitSystemFont(ofSize: bodySize, weight: .medium)
        static let weekdayFont = NSFont.systemFont(ofSize: bodySize - 2, weight: .medium)

        static let digitWidth = width("0", dayFont)
        /// Where the weekday column starts.
        static let weekdayX = digitWidth * 2 + 10
        /// Where the entry text starts: after the widest weekday name plus a gutter.
        static let textX = weekdayX
            + ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map { width($0, weekdayFont) }.max()!
            + 12

        static func width(_ string: String, _ font: NSFont) -> CGFloat {
            NSAttributedString(string: string, attributes: [.font: font]).size().width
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
        let style = paragraph(headIndent: CalendarColumns.textX).mutableCopy() as! NSMutableParagraphStyle
        style.firstLineHeadIndent = CalendarColumns.textX
        style.lineSpacing = 4
        storage.addAttribute(.paragraphStyle, value: style, range: lineRange)
    }

    /// Makes leading whitespace take no horizontal space (the paragraph indent positions the line).
    private static func zeroWidthIndent(_ storage: NSTextStorage, location: Int, length: Int) {
        let text = storage.string as NSString
        for offset in 0..<length {
            let range = NSRange(location: location + offset, length: 1)
            let width = NSAttributedString(string: text.substring(with: range), attributes: [.font: bodyFont]).size().width
            storage.addAttributes([.font: bodyFont, .kern: -width], range: range)
        }
    }

    private static func styleCalendarLine(_ storage: NSTextStorage, lineRange: NSRange, match: NSTextCheckingResult) {
        let start = lineRange.location
        let dayRange = match.range(at: 1)
        let weekdayRange = match.range(at: 2)
        let dayText = (storage.string as NSString).substring(with: NSRange(location: start + dayRange.location, length: dayRange.length))
        let weekday = (storage.string as NSString).substring(with: NSRange(location: start + weekdayRange.location, length: weekdayRange.length))
        let isWeekend = weekday == "Sat" || weekday == "Sun"
        let accent: NSColor = isWeekend ? .systemOrange : .secondaryLabelColor

        // Day number, right-aligned in a two-digit column
        storage.addAttributes([.font: CalendarColumns.dayFont, .foregroundColor: accent],
                              range: NSRange(location: start + dayRange.location, length: dayRange.length))
        var leadingIndent: CGFloat = 0
        if dayText.count == 1 {
            leadingIndent = CalendarColumns.digitWidth            // "1 Mon": push the digit right
        } else if dayText.hasPrefix("0") {
            storage.addAttribute(.foregroundColor, value: NSColor.clear,  // "01": hide the leading zero
                                 range: NSRange(location: start + dayRange.location, length: 1))
        }

        // Space after the day: stretch it so the weekday starts at its column
        let firstSpace = NSRange(location: start + NSMaxRange(dayRange), length: 1)
        let spaceWidth = CalendarColumns.width(" ", CalendarColumns.dayFont)
        storage.addAttributes([.font: CalendarColumns.dayFont,
                               .kern: CalendarColumns.weekdayX - CalendarColumns.digitWidth * 2 - spaceWidth],
                              range: firstSpace)

        // Weekday
        let weekdayAbsolute = NSRange(location: start + weekdayRange.location, length: weekdayRange.length)
        storage.addAttributes([.font: CalendarColumns.weekdayFont, .foregroundColor: accent], range: weekdayAbsolute)

        // Space after the weekday: stretch it so the entry starts at the text column
        let secondSpace = NSRange(location: NSMaxRange(weekdayAbsolute), length: 1)
        if NSMaxRange(secondSpace) <= NSMaxRange(lineRange),
           (storage.string as NSString).substring(with: secondSpace) == " " {
            let used = CalendarColumns.weekdayX + CalendarColumns.width(weekday, CalendarColumns.weekdayFont)
                + CalendarColumns.width(" ", CalendarColumns.weekdayFont)
            storage.addAttributes([.font: CalendarColumns.weekdayFont, .kern: CalendarColumns.textX - used],
                                  range: secondSpace)
        }

        // Wrapped entries stay in the text column
        let style = paragraph(headIndent: CalendarColumns.textX).mutableCopy() as! NSMutableParagraphStyle
        style.firstLineHeadIndent = leadingIndent
        style.lineSpacing = 4
        storage.addAttribute(.paragraphStyle, value: style, range: lineRange)
    }

    private static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    private static func styleHeading(_ storage: NSTextStorage, lineRange: NSRange, level: Int) {
        let sizes: [CGFloat] = [26, 20, 17, 15, 15, 15]
        storage.addAttributes([
            .font: NSFont.systemFont(ofSize: sizes[level - 1], weight: level == 1 ? .bold : .semibold),
            .paragraphStyle: paragraph(headIndent: 0, spacingBefore: level == 1 ? 4 : 12),
        ], range: lineRange)
        storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor,
                             range: NSRange(location: lineRange.location, length: level))
    }

    /// Fixed columns for bullet lines, so symbols of different widths still line up:
    /// [signifier gutter][indent levels][bullet column][text…]
    private enum BulletColumns {
        static let signifierWidth: CGFloat = 16
        static let levelWidth: CGFloat = 24
        static let symbolWidth: CGFloat = 22

        static func width(_ string: String, _ font: NSFont) -> CGFloat {
            NSAttributedString(string: string, attributes: [.font: font]).size().width
        }
    }

    /// `bulletX` overrides where the bullet sits (used for entries under a calendar day).
    private static func styleBullet(_ storage: NSTextStorage, lineRange: NSRange, bullet: BulletLine,
                                    bulletX overrideX: CGFloat? = nil) {
        let text = storage.string as NSString
        let lineEnd = NSMaxRange(lineRange)
        let indentLength = (bullet.indent as NSString).length
        var cursor = lineRange.location + indentLength

        // Where this line's bullet sits: past the signifier gutter and its nesting level
        let bulletX = overrideX ?? BulletColumns.signifierWidth + CGFloat(bullet.level) * BulletColumns.levelWidth
        let textX = bulletX + BulletColumns.symbolWidth

        // Indent spaces take no room themselves; the paragraph indent places the line instead
        zeroWidthIndent(storage, location: lineRange.location, length: indentLength)

        // Signifier, hanging in the gutter left of the bullet
        if let signifier = bullet.signifier {
            let signifierRange = NSRange(location: cursor, length: 1)
            storage.addAttributes([
                .font: boldFont,
                .foregroundColor: signifier == .priority ? NSColor.systemRed : NSColor.systemYellow,
            ], range: signifierRange)
            let used = BulletColumns.width(text.substring(with: signifierRange), boldFont) + BulletColumns.width(" ", bodyFont)
            storage.addAttributes([.font: bodyFont, .kern: BulletColumns.signifierWidth - used],
                                  range: NSRange(location: cursor + 1, length: 1))
            cursor += 2
        }

        // Bullet symbol, then a space stretched so the text starts at its column
        let symbolRange = NSRange(location: cursor, length: 1)
        let symbolFont = bullet.bullet == .event ? eventSymbolFont : boldFont
        storage.addAttributes([.font: symbolFont, .foregroundColor: symbolColor(bullet)], range: symbolRange)
        if bullet.bullet == .event {
            // The ○ glyph is large; a smaller one, raised to sit on the text's midline
            storage.addAttribute(.baselineOffset, value: 2, range: symbolRange)
        }
        let spaceRange = NSRange(location: cursor + 1, length: 1)
        if NSMaxRange(spaceRange) <= lineEnd {
            let used = BulletColumns.width(text.substring(with: symbolRange), symbolFont) + BulletColumns.width(" ", bodyFont)
            storage.addAttributes([.font: bodyFont, .kern: BulletColumns.symbolWidth - used], range: spaceRange)
        }

        // Text after the symbol
        let textStart = cursor + 2
        let textRange = NSRange(location: textStart, length: max(0, NSMaxRange(lineRange) - textStart))
        if bullet.bullet.isClosedTask || bullet.isCancelled || bullet.bullet == .note {
            if bullet.bullet != .note {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: textRange)
            }
        }
        if bullet.isCancelled {
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: NSColor.tertiaryLabelColor], range: textRange)
        }

        // First line starts at the gutter (or at the signifier inside it);
        // wrapped lines align with the text column
        let style = paragraph(headIndent: textX).mutableCopy() as! NSMutableParagraphStyle
        style.firstLineHeadIndent = bulletX - (bullet.signifier == nil ? 0 : BulletColumns.signifierWidth)
        storage.addAttribute(.paragraphStyle, value: style, range: lineRange)
    }

    private static func symbolColor(_ bullet: BulletLine) -> NSColor {
        if bullet.isCancelled { return .tertiaryLabelColor }
        switch bullet.bullet {
        case .task: return .labelColor
        case .done: return .systemGreen
        case .migrated, .scheduled: return .systemBlue
        case .event: return .systemOrange
        case .note: return .secondaryLabelColor
        }
    }

    // MARK: - Inline Markdown

    /// "06 Sun …" or "6 Sun …": group 1 is the day number, group 2 the weekday.
    private static let calendarDay = try! NSRegularExpression(pattern: "^(\\d{1,2}) (Mon|Tue|Wed|Thu|Fri|Sat|Sun)\\b")
    private static let bold = try! NSRegularExpression(pattern: "\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*")
    private static let italic = try! NSRegularExpression(pattern: "(?<![*\\w])[*_](?=[^\\s*_])([^*_\\n]+?)(?<=\\S)[*_](?![*\\w])")
    private static let code = try! NSRegularExpression(pattern: "`[^`\\n]+`")
    private static let strike = try! NSRegularExpression(pattern: "~~(?=\\S)(.+?)(?<=\\S)~~")
    private static let link = try! NSRegularExpression(pattern: "\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)")
    private static let bareURL = try! NSRegularExpression(pattern: "(?<![(\\[])https?://[^\\s)]+")
    private static let tag = try! NSRegularExpression(pattern: "(?<=^|\\s)#[\\p{L}][\\p{L}\\p{N}_-]*")
    private static let migratedTarget = try! NSRegularExpression(pattern: " → \\S+$")

    private static func styleInline(_ storage: NSTextStorage, lineRange: NSRange, line: String) {
        let local = NSRange(location: 0, length: (line as NSString).length)
        func each(_ regex: NSRegularExpression, _ apply: (NSTextCheckingResult, NSRange) -> Void) {
            for match in regex.matches(in: line, range: local) {
                apply(match, NSRange(location: lineRange.location + match.range.location, length: match.range.length))
            }
        }
        func marker(_ location: Int, _ length: Int) {
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor,
                                 range: NSRange(location: location, length: length))
        }

        each(bold) { _, range in
            storage.addAttribute(.font, value: boldFont, range: range)
            marker(range.location, 2)
            marker(NSMaxRange(range) - 2, 2)
        }
        each(italic) { _, range in
            storage.addAttribute(.font, value: italicFont, range: range)
            marker(range.location, 1)
            marker(NSMaxRange(range) - 1, 1)
        }
        each(strike) { _, range in
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            marker(range.location, 2)
            marker(NSMaxRange(range) - 2, 2)
        }
        each(code) { _, range in
            storage.addAttributes([.font: monoFont,
                                   .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.15)], range: range)
        }
        each(link) { match, range in
            let urlString = (line as NSString).substring(with: match.range(at: 2))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: range)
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
            storage.addAttributes([.foregroundColor: NSColor.systemPurple, .font: boldFont], range: range)
        }
        each(migratedTarget) { _, range in
            storage.addAttribute(.foregroundColor, value: NSColor.systemBlue.withAlphaComponent(0.8), range: range)
        }
    }
}
