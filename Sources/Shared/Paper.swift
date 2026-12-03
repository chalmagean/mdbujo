import Foundation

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
