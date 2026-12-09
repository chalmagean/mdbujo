#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// Marks the characters of a code block, line breaks included.
    static let bujoCode = NSAttributedString.Key("bujoCode")
}

/// GitHub's code colours, light or dark to match the page's appearance.
/// Values from GitHub's syntax themes (MIT): https://github.com/primer/github-syntax-light
enum GitHubColors {
    /// The panel behind code. GitHub's is a shade off its page; themes with their own page colour
    /// get a shade of that instead, so the panel belongs to the page.
    static var background: NSColor {
        let theme = Theme.current
        guard !theme.isSystem else { return systemBackground }
        return theme.background.blended(withFraction: 0.06, of: theme.text) ?? theme.background
    }
    private static let systemBackground = color(0xF6F8FA, 0x161B22)

    static let text = color(0x24292E, 0xC9D1D9)

    static func color(for kind: Syntax.Kind) -> NSColor {
        switch kind {
        case .keyword: return keyword
        case .entity: return entity
        case .constant: return constant
        case .string: return string
        case .variable: return variable
        case .comment: return comment
        case .tag: return tag
        case .inserted: return inserted
        case .deleted: return deleted
        }
    }

    /// The tint behind added and removed lines in a diff.
    static func background(for kind: Syntax.Kind) -> NSColor? {
        switch kind {
        case .inserted: return insertedBackground
        case .deleted: return deletedBackground
        default: return nil
        }
    }

    private static let comment = color(0x6A737D, 0x8B949E)
    private static let keyword = color(0xD73A49, 0xFF7B72)
    private static let entity = color(0x6F42C1, 0xD2A8FF)
    private static let constant = color(0x005CC5, 0x79C0FF)
    private static let string = color(0x032F62, 0xA5D6FF)
    private static let variable = color(0xE36209, 0xFFA657)
    private static let tag = color(0x22863A, 0x7EE787)
    private static let inserted = color(0x22863A, 0xAFF5B4)
    private static let deleted = color(0xB31D28, 0xFFDCD7)
    private static let insertedBackground = color(0xF0FFF4, 0x033A16)
    private static let deletedBackground = color(0xFFEEF0, 0x67060C)

    private static func color(_ light: Int, _ dark: Int) -> NSColor {
        let lightColor = NSColor(hex: light), darkColor = NSColor(hex: dark)
        #if os(macOS)
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkColor : lightColor
        }
        #else
        return UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor }
        #endif
    }
}

extension Styler {
    /// Space between the edge of a code block's panel and its text.
    static var codePadding: CGFloat { Paper.grid ?? 16 }

    /// Room above the opening fence and below the closing one: half inside the panel, half outside.
    static let codeMargin: CGFloat = 10

    /// One line of `block`, line break included.
    static func styleCodeLine(_ storage: NSTextStorage, lineRange: NSRange, block: CodeBlock, x: CGFloat) {
        storage.setAttributes([
            .font: monoFont,
            .foregroundColor: GitHubColors.text,
            .paragraphStyle: codeParagraph(x: x, isFirst: lineRange.location == block.range.location,
                                           isLast: lineRange.location >= NSMaxRange(block.code)),
            .bujoCode: true,
        ], range: lineRange)

        // The panel is already indented: the block's own indent takes no room in it
        let text = storage.string as NSString
        let indent = codeIndent(of: block, in: text).utf16.count
        let lineIndent = text.substring(with: lineRange).prefix { $0 == " " || $0 == "\t" }.utf16.count
        zeroWidthIndent(storage, location: lineRange.location, length: min(indent, lineIndent))
    }

    private static func codeIndent(of block: CodeBlock, in text: NSString) -> Substring {
        text.substring(with: block.range).prefix { $0 == " " || $0 == "\t" }
    }

    /// Where a block's panel starts: under the text of the bullet it's nested in, or level with
    /// plain text indented like it.
    static func codeX(of block: CodeBlock, in text: NSString) -> CGFloat {
        let indent = String(codeIndent(of: block, in: text))
        guard !indent.isEmpty else { return bulletTextX(width: 0) }
        let width = indentWidth(of: indent)

        // The closest line above that isn't indented deeper
        let above = text.substring(to: block.range.location).components(separatedBy: "\n")
        let neighbour = CodeBlocks.masked(above).last { !isBlank($0) && !$0.contains("```") && indentWidth(of: $0) <= width }
        if let neighbour, indentWidth(of: neighbour) < width, let bullet = BulletLine.parse(neighbour) {
            return bulletTextX(width: indentWidth(of: bullet.indent))
        }
        return bulletTextX(width: width)
    }

    private static func codeParagraph(x: CGFloat, isFirst: Bool, isLast: Bool) -> NSParagraphStyle {
        let style = paragraph(headIndent: x + codePadding, firstLineHeadIndent: x + codePadding)
            .mutableCopy() as! NSMutableParagraphStyle
        style.tailIndent = -codePadding
        // On a grid every line keeps to its row
        let margin = Paper.grid == nil ? codeMargin : 0
        style.paragraphSpacingBefore = isFirst ? margin : 0
        style.paragraphSpacing = isLast ? margin : 0
        return style
    }

    /// Colours the part of `block` inside `lines`: quiet fences, and the code by its language.
    static func colorCode(_ storage: NSTextStorage, block: CodeBlock, in lines: NSRange) {
        func apply(_ attributes: [NSAttributedString.Key: Any], _ range: NSRange) {
            let visible = NSIntersectionRange(range, lines)
            if visible.length > 0 { storage.addAttributes(attributes, range: visible) }
        }

        // The fences are everything in the block around the code
        let fence: [NSAttributedString.Key: Any] = [.foregroundColor: Theme.current.faintText]
        apply(fence, NSRange(location: block.range.location, length: block.code.location - block.range.location))
        apply(fence, NSRange(location: NSMaxRange(block.code), length: NSMaxRange(block.range) - NSMaxRange(block.code)))

        let code = (storage.string as NSString).substring(with: block.code)
        for token in Syntax.tokens(in: code, language: block.language) {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: GitHubColors.color(for: token.kind)]
            attributes[.backgroundColor] = GitHubColors.background(for: token.kind)
            apply(attributes, NSRange(location: block.code.location + token.range.location, length: token.range.length))
        }
    }
}

extension NSLayoutManager {
    /// Where the panel behind each code block goes, in the text container's coordinates.
    func codePanels(in container: NSTextContainer) -> [CGRect] {
        guard let storage = textStorage else { return [] }
        return CodeBlocks.find(in: storage.string).compactMap { block in
            guard storage.attribute(.bujoFolded, at: block.range.location, effectiveRange: nil) == nil else { return nil }
            let glyphs = glyphRange(forCharacterRange: block.range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return nil }
            let first = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            let style = storage.attribute(.paragraphStyle, at: block.range.location, effectiveRange: nil) as? NSParagraphStyle
            let x = max(0, (style?.headIndent ?? 0) - Styler.codePadding)

            // Half the margin is inside the panel. The text system leaves the margin out at the
            // very start and end of a page, so there the panel reaches past its lines instead.
            let gap = Paper.grid == nil ? Styler.codeMargin / 2 : 1
            let atStart = Paper.grid == nil && block.range.location == 0
            let atEnd = Paper.grid == nil && NSMaxRange(block.range) == storage.length
            let top = first.minY + (atStart ? -gap : gap)
            let bottom = last.maxY + (atEnd ? gap : -gap)
            return CGRect(x: x, y: top, width: container.size.width - x, height: bottom - top)
        }
    }
}
