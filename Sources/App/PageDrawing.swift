import AppKit

/// What's drawn behind the text: the paper's grid and the panels behind code.
extension BujoTextView {
    /// Draws the grid behind the text, lined up with the text's rows and columns.
    func drawPaper(in rect: NSRect) {
        guard let textContainer, let context = NSGraphicsContext.current?.cgContext else { return }
        // Columns start where text starts; rows are the line boundaries
        let origin = CGPoint(x: textContainerOrigin.x + textContainer.lineFragmentPadding, y: textContainerOrigin.y)
        Paper.draw(in: rect, origin: origin, hairline: 1 / (window?.backingScaleFactor ?? 2), context: context)
    }

    /// The code block containing `location`, fences included.
    func codeBlock(at location: Int) -> CodeBlock? {
        CodeBlocks.find(in: string).first { $0.range.location <= location && location <= NSMaxRange($0.range) }
    }

    /// The rounded panel behind each code block.
    func drawCodePanels(in rect: NSRect) {
        guard let layoutManager, let textContainer else { return }
        GitHubColors.background.setFill()
        for panel in layoutManager.codePanels(in: textContainer) {
            let panel = panel.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            guard panel.intersects(rect) else { continue }
            NSBezierPath(roundedRect: panel, xRadius: 6, yRadius: 6).fill()
        }
    }
}
