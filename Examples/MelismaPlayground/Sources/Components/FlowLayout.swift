import SwiftUI

/// Responsive wrapping horizontal flow layout so toolbars and control bars never clip when narrow.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + lineSpacing
                lineHeight = 0
            }
            usedWidth = max(usedWidth, currentX + size.width)
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }
        return CGSize(
            width: maxWidth.isFinite ? maxWidth : usedWidth,
            height: currentY + lineHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(subview: LayoutSubview, size: CGSize)]] = [[]]
        var rowHeights: [CGFloat] = [0]
        var currentX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > bounds.width {
                rows.append([])
                rowHeights.append(0)
                currentX = 0
            }
            rows[rows.count - 1].append((subview, size))
            rowHeights[rowHeights.count - 1] = max(rowHeights[rowHeights.count - 1], size.height)
            currentX += size.width + spacing
        }

        var y = bounds.minY
        for (rowIndex, row) in rows.enumerated() {
            let rowHeight = rowHeights[rowIndex]
            var x = bounds.minX
            for item in row {
                let centeredY = y + (rowHeight - item.size.height) * 0.5
                item.subview.place(
                    at: CGPoint(x: x, y: centeredY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + spacing
            }
            y += rowHeight + lineSpacing
        }
    }
}
