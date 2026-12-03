#if !os(macOS)
import UIKit

// The styling is written with AppKit's names; UIKit has the same things under its own.
typealias NSColor = UIColor
typealias NSFont = UIFont

extension UIColor {
    convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    func blended(withFraction fraction: CGFloat, of other: UIColor) -> UIColor? {
        var (r1, g1, b1, a1) = (CGFloat(), CGFloat(), CGFloat(), CGFloat())
        var (r2, g2, b2, a2) = (CGFloat(), CGFloat(), CGFloat(), CGFloat())
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return nil }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * fraction }
        return UIColor(red: mix(r1, r2), green: mix(g1, g2), blue: mix(b1, b2), alpha: mix(a1, a2))
    }
}

extension NSLayoutManager {
    func defaultLineHeight(for font: UIFont) -> CGFloat { font.lineHeight }
}
#endif
