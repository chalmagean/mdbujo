import AppKit

/// Live styling of BuJo Markdown: the text stays plain, attributes make it readable.
enum Styler {
    static let bodySize: CGFloat = 15
    static let bodyFont = NSFont.systemFont(ofSize: bodySize)
    static let boldFont = NSFont.systemFont(ofSize: bodySize, weight: .semibold)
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
        storage.setAttributes(baseAttributes, range: lineRange)
        guard lineRange.length > 0 else { return }
        let line = (storage.string as NSString).substring(with: lineRange)

        if let level = headingLevel(line) {
            styleHeading(storage, lineRange: lineRange, level: level)
        } else if let bullet = BulletLine.parse(line) {
            styleBullet(storage, lineRange: lineRange, bullet: bullet)
        } else if let match = calendarDay.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
            // Monthly log calendar lines: "06 Sun …"
            let isWeekend = line.contains("Sat") || line.contains("Sun")
            storage.addAttributes([
                .font: NSFont.monospacedDigitSystemFont(ofSize: bodySize, weight: .medium),
                .foregroundColor: isWeekend ? NSColor.systemOrange : NSColor.secondaryLabelColor,
            ], range: NSRange(location: lineRange.location + match.range.location, length: match.range.length))
        }
        styleInline(storage, lineRange: lineRange, line: line)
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

    private static func styleBullet(_ storage: NSTextStorage, lineRange: NSRange, bullet: BulletLine) {
        let indentLength = (bullet.indent as NSString).length
        var cursor = lineRange.location + indentLength

        // Signifier
        if let signifier = bullet.signifier {
            storage.addAttributes([
                .font: boldFont,
                .foregroundColor: signifier == .priority ? NSColor.systemRed : NSColor.systemYellow,
            ], range: NSRange(location: cursor, length: 1))
            cursor += 2
        }

        // Bullet symbol
        let symbolRange = NSRange(location: cursor, length: 1)
        storage.addAttributes([.font: boldFont, .foregroundColor: symbolColor(bullet)], range: symbolRange)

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

        // Wrapped lines align with the text, not the bullet
        let prefixRange = NSRange(location: lineRange.location, length: min(textStart, NSMaxRange(lineRange)) - lineRange.location)
        let prefixWidth = storage.attributedSubstring(from: prefixRange).size().width
        storage.addAttribute(.paragraphStyle, value: paragraph(headIndent: prefixWidth), range: lineRange)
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

    private static let calendarDay = try! NSRegularExpression(pattern: "^\\d{2} (Mon|Tue|Wed|Thu|Fri|Sat|Sun)\\b")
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
