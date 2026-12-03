import AppKit
import SwiftUI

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

    /// The grid pitch text snaps to, or nil on plain paper.
    static var grid: CGFloat? {
        guard style != .plain else { return nil }
        let size = UserDefaults.standard.double(forKey: sizeKey)
        return CGFloat(size > 0 ? size : defaultSize)
    }

    /// Rounds a width up to whole grid cells (unchanged without a grid).
    static func snap(_ width: CGFloat) -> CGFloat {
        guard let grid else { return width }
        return (width / grid).rounded(.up) * grid
    }
}

extension BujoTextView {
    /// Draws the grid behind the text, lined up with the text's baselines and columns.
    func drawPaper(in rect: NSRect) {
        guard let grid = Paper.grid, let textContainer else { return }

        // Columns start where text starts; rows sit on the text baselines
        let originX = textContainerOrigin.x + textContainer.lineFragmentPadding
        // Rows are the line boundaries; text is centred between them (see the layout delegate)
        let originY = textContainerOrigin.y

        let firstColumn = Int(((rect.minX - originX) / grid).rounded(.down))
        let lastColumn = Int(((rect.maxX - originX) / grid).rounded(.up))
        let firstRow = Int(((rect.minY - originY) / grid).rounded(.down))
        let lastRow = Int(((rect.maxY - originY) / grid).rounded(.up))
        let hairline = 1 / (window?.backingScaleFactor ?? 2)

        switch Paper.style {
        case .plain:
            return
        case .dots:
            // Very faint: the grid is a guide, not content
            Theme.current.text.withAlphaComponent(0.13).setFill()
            let radius: CGFloat = 0.9
            for row in firstRow...lastRow {
                for column in firstColumn...lastColumn {
                    let x = originX + CGFloat(column) * grid
                    let y = originY + CGFloat(row) * grid
                    NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
                }
            }
        case .squares, .lines:
            Theme.current.text.withAlphaComponent(0.06).setFill()
            for row in firstRow...lastRow {
                let y = originY + CGFloat(row) * grid
                NSRect(x: rect.minX, y: y, width: rect.width, height: hairline).fill()
            }
            if Paper.style == .squares {
                for column in firstColumn...lastColumn {
                    let x = originX + CGFloat(column) * grid
                    NSRect(x: x, y: rect.minY, width: hairline, height: rect.height).fill()
                }
            }
        }
    }
}
