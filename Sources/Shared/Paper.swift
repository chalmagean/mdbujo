#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The page background, chosen in Settings. With any grid, text snaps to it:
/// every line is one grid row tall and columns fall on grid lines.
enum PaperStyle: String, CaseIterable, Identifiable {
    case plain, dots, squares, lines

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plain: return "Plain"
        case .dots: return "Dot grid"
        case .squares: return "Square grid"
        case .lines: return "Ruled lines"
        }
    }
}

enum Paper {
    static let styleKey = "paper.style"
    static let sizeKey = "paper.size"
    static let defaultSize: Double = 24

    static var style: PaperStyle {
        PaperStyle(rawValue: UserDefaults.standard.string(forKey: styleKey) ?? "") ?? .plain
    }

    /// The chosen row height, for 15 pt text. On the Mac it sets the spacing of plain paper too.
    static var size: Double {
        let stored = UserDefaults.standard.double(forKey: sizeKey)
        return stored > 0 ? stored : defaultSize
    }

    /// The grid pitch text snaps to, or nil on plain paper. The sizes suit 15 pt text, and grow with it.
    static var grid: CGFloat? {
        guard style != .plain else { return nil }
        return CGFloat((size * TextSize.current / 15).rounded())
    }

    /// Rounds a width up to whole grid cells (unchanged without a grid).
    static func snap(_ width: CGFloat) -> CGFloat {
        guard let grid else { return width }
        return (width / grid).rounded(.up) * grid
    }
}

extension Paper {
    /// Draws the part of the grid inside `rect`; a row and a column start at `origin`.
    static func draw(in rect: CGRect, origin: CGPoint, hairline: CGFloat, context: CGContext) {
        guard let grid else { return }
        let firstColumn = Int(((rect.minX - origin.x) / grid).rounded(.down))
        let lastColumn = Int(((rect.maxX - origin.x) / grid).rounded(.up))
        let firstRow = Int(((rect.minY - origin.y) / grid).rounded(.down))
        let lastRow = Int(((rect.maxY - origin.y) / grid).rounded(.up))

        switch style {
        case .plain:
            return
        case .dots:
            // Very faint: the grid is a guide, not content
            Theme.current.text.withAlphaComponent(0.13).setFill()
            let radius: CGFloat = 0.9
            for row in firstRow...lastRow {
                for column in firstColumn...lastColumn {
                    let x = origin.x + CGFloat(column) * grid
                    let y = origin.y + CGFloat(row) * grid
                    context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                }
            }
        case .squares, .lines:
            Theme.current.text.withAlphaComponent(0.06).setFill()
            for row in firstRow...lastRow {
                let y = origin.y + CGFloat(row) * grid
                context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: hairline))
            }
            if style == .squares {
                for column in firstColumn...lastColumn {
                    let x = origin.x + CGFloat(column) * grid
                    context.fill(CGRect(x: x, y: rect.minY, width: hairline, height: rect.height))
                }
            }
        }
    }
}

extension NSLayoutManager {
    /// On a paper grid, text is centred vertically in its grid cells: the capital letters of the
    /// line's largest font sit midway between the row lines (for headings, midway across their rows).
    /// Nil on plain paper.
    func paperBaseline(lineHeight: CGFloat, glyphRange: NSRange) -> CGFloat? {
        guard Paper.grid != nil, let textStorage else { return nil }

        // The tallest capitals on this line decide where its middle is
        var capHeight = Styler.bodyFont.capHeight
        let characters = characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        textStorage.enumerateAttribute(.font, in: characters) { value, _, _ in
            if let font = value as? NSFont { capHeight = max(capHeight, font.capHeight) }
        }
        return (lineHeight / 2 + capHeight / 2).rounded()
    }
}
