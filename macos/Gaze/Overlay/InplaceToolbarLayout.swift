import CoreGraphics

/// Pure geometry layout calculator for the floating in-place toolbar and tool options pill.
/// Coordinates are in display-local top-left (Y-down) point space.
enum InplaceToolbarLayout {
    struct Placement: Equatable, Sendable {
        let toolbarFrame: CGRect
        let optionsFrame: CGRect?
    }

    static func compute(
        selectionRect: CGRect,
        canvasBounds: CGRect,
        toolbarSize: CGSize,
        optionsSize: CGSize?
    ) -> Placement {
        let gap: CGFloat = 10
        let optionsGap: CGFloat = 8
        let edgeMargin: CGFloat = 12

        let extraOptionsHeight: CGFloat = optionsSize.map { $0.height + optionsGap } ?? 0
        let totalHeight = toolbarSize.height + extraOptionsHeight

        // Prefer right-aligned to the selection rect, clamped inside screen edges.
        let idealX = selectionRect.maxX - toolbarSize.width
        let toolbarX = clamp(
            idealX,
            min: canvasBounds.minX + edgeMargin,
            max: max(canvasBounds.minX + edgeMargin, canvasBounds.maxX - toolbarSize.width - edgeMargin)
        )

        let spaceBelow = canvasBounds.maxY - selectionRect.maxY - edgeMargin
        let spaceAbove = selectionRect.minY - canvasBounds.minY - edgeMargin

        let toolbarY: CGFloat
        let optionsAboveToolbar: Bool

        if spaceBelow >= totalHeight + gap {
            toolbarY = selectionRect.maxY + gap
            optionsAboveToolbar = false
        } else if spaceAbove >= totalHeight + gap {
            toolbarY = selectionRect.minY - gap - toolbarSize.height
            optionsAboveToolbar = true
        } else if spaceBelow >= toolbarSize.height + gap {
            toolbarY = selectionRect.maxY + gap
            optionsAboveToolbar = true
        } else {
            // Fullscreen or near-fullscreen selection: float neatly inside the bottom of the selection.
            toolbarY = min(
                selectionRect.maxY - toolbarSize.height - edgeMargin,
                canvasBounds.maxY - toolbarSize.height - edgeMargin
            )
            optionsAboveToolbar = true
        }

        let toolbarFrame = CGRect(
            x: round(toolbarX),
            y: round(toolbarY),
            width: toolbarSize.width,
            height: toolbarSize.height
        )

        guard let optionsSize else {
            return Placement(toolbarFrame: toolbarFrame, optionsFrame: nil)
        }

        let optionsX = clamp(
            toolbarFrame.midX - optionsSize.width * 0.5,
            min: canvasBounds.minX + edgeMargin,
            max: max(canvasBounds.minX + edgeMargin, canvasBounds.maxX - optionsSize.width - edgeMargin)
        )

        let rawOptionsY = optionsAboveToolbar
            ? toolbarFrame.minY - optionsGap - optionsSize.height
            : toolbarFrame.maxY + optionsGap

        let optionsY = clamp(
            rawOptionsY,
            min: canvasBounds.minY + edgeMargin,
            max: max(canvasBounds.minY + edgeMargin, canvasBounds.maxY - optionsSize.height - edgeMargin)
        )

        let optionsFrame = CGRect(
            x: round(optionsX),
            y: round(optionsY),
            width: optionsSize.width,
            height: optionsSize.height
        )

        return Placement(toolbarFrame: toolbarFrame, optionsFrame: optionsFrame)
    }

    private static func clamp(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        Swift.max(minVal, Swift.min(maxVal, value))
    }
}
