import AppKit

/// What's drawn behind the text: the paper's grid and the panels behind code.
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

extension BujoTextView {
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
