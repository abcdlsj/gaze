import AppKit
import CoreGraphics
// The SDK shipped with Xcode 16.4 (macos-15 CI runner) does not yet mark `CIContext` as
// `Sendable`, so importing CoreImage with `@preconcurrency` keeps `ciContext` compiling under
// Swift 6 strict concurrency on both the older CI toolchain and newer local SDKs.
@preconcurrency import CoreImage

/// Shared CoreGraphics + CoreImage renderer for live in-place annotation and crisp Retina export.
/// All drawing operates in Y-down local coordinates (origin at selection top-left).
enum AnnotationRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Draws all annotations into a flipped (Y-down) `CGContext` whose origin is `(0, 0)` of the crop rect.
    static func drawAnnotations(
        _ annotations: [Annotation],
        in ctx: CGContext,
        sourceImage: CGImage?,
        cropSizePoints: CGSize,
        backingScale: CGFloat,
        selectedID: UUID? = nil
    ) {
        for annotation in annotations {
            draw(
                annotation,
                in: ctx,
                sourceImage: sourceImage,
                cropSizePoints: cropSizePoints,
                backingScale: backingScale
            )
            if annotation.id == selectedID {
                drawSelectionOutline(for: annotation, in: ctx)
            }
        }
    }

    static func draw(
        _ annotation: Annotation,
        in ctx: CGContext,
        sourceImage: CGImage?,
        cropSizePoints: CGSize,
        backingScale: CGFloat
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let color = NSColor(hex: annotation.colorHex) ?? .systemRed

        switch annotation.kind {
        case .rect:
            let rect = annotation.boundingBox
            guard rect.width > 0.5 || rect.height > 0.5 else { return }
            let corner = min(4, min(rect.width, rect.height) * 0.2)
            let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.addPath(path)
            if annotation.filled {
                ctx.setFillColor(color.withAlphaComponent(0.24).cgColor)
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.drawPath(using: .fillStroke)
            } else {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }

        case .ellipse:
            let rect = annotation.boundingBox
            guard rect.width > 0.5 || rect.height > 0.5 else { return }
            ctx.addEllipse(in: rect)
            if annotation.filled {
                ctx.setFillColor(color.withAlphaComponent(0.24).cgColor)
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.drawPath(using: .fillStroke)
            } else {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.strokePath()
            }

        case .line:
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(annotation.strokeWidth)
            ctx.setLineCap(.round)
            ctx.move(to: annotation.start)
            ctx.addLine(to: annotation.end)
            ctx.strokePath()

        case .arrow:
            drawArrow(
                from: annotation.start,
                to: annotation.end,
                color: color,
                strokeWidth: annotation.strokeWidth,
                in: ctx
            )

        case .pen:
            guard annotation.points.count >= 2 else { return }
            let isHighlighter = annotation.penStyle == .highlighter
            ctx.setStrokeColor(
                (isHighlighter ? color.withAlphaComponent(0.36) : color).cgColor
            )
            ctx.setLineWidth(isHighlighter ? max(12, annotation.strokeWidth * 4.2) : annotation.strokeWidth)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            ctx.beginPath()
            ctx.move(to: annotation.points[0])
            for i in 1..<annotation.points.count {
                let prev = annotation.points[i - 1]
                let curr = annotation.points[i]
                let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                ctx.addQuadCurve(to: mid, control: prev)
            }
            if let last = annotation.points.last {
                ctx.addLine(to: last)
            }
            ctx.strokePath()

        case .blur:
            let rect = annotation.boundingBox
            guard rect.width >= 2, rect.height >= 2 else { return }
            drawBlurRegion(
                rect: rect,
                style: annotation.blurStyle,
                strength: annotation.blurStrength,
                sourceImage: sourceImage,
                cropSizePoints: cropSizePoints,
                backingScale: backingScale,
                in: ctx
            )

        case .text:
            guard !annotation.text.isEmpty else { return }
            let font = NSFont.systemFont(ofSize: annotation.fontSize, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
            ]
            // Subtle shadow for readability over any desktop wallpaper
            ctx.setShadow(
                offset: CGSize(width: 0, height: 1),
                blur: 2.5,
                color: NSColor.black.withAlphaComponent(0.35).cgColor
            )
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (annotation.text as NSString).draw(at: annotation.start, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .counter:
            let radius: CGFloat = 13
            let circleRect = CGRect(
                x: annotation.start.x - radius,
                y: annotation.start.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            ctx.setShadow(
                offset: CGSize(width: 0, height: 1.5),
                blur: 4,
                color: NSColor.black.withAlphaComponent(0.28).cgColor
            )
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: circleRect)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: circleRect)

            let text = "\(annotation.stepNumber)"
            let font = NSFont.systemFont(ofSize: 13, weight: .bold)
            let textColor: NSColor = annotation.colorHex.uppercased() == "#FFFFFF" ? .black : .white
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor,
            ]
            let size = (text as NSString).size(withAttributes: attrs)
            let origin = CGPoint(
                x: annotation.start.x - size.width * 0.5,
                y: annotation.start.y - size.height * 0.5
            )
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            (text as NSString).draw(at: origin, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case .select:
            break
        }
    }

    private static func drawArrow(
        from start: CGPoint,
        to end: CGPoint,
        color: NSColor,
        strokeWidth: CGFloat,
        in ctx: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 2 else { return }

        let angle = atan2(dy, dx)
        let headLength = min(length * 0.55, max(12, strokeWidth * 4.2))
        let headWidth = headLength * 0.68

        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * (headLength * 0.65),
            y: end.y - sin(angle) * (headLength * 0.65)
        )

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.move(to: start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        let leftWing = CGPoint(
            x: end.x - cos(angle) * headLength + sin(angle) * (headWidth * 0.5),
            y: end.y - sin(angle) * headLength - cos(angle) * (headWidth * 0.5)
        )
        let rightWing = CGPoint(
            x: end.x - cos(angle) * headLength - sin(angle) * (headWidth * 0.5),
            y: end.y - sin(angle) * headLength + cos(angle) * (headWidth * 0.5)
        )

        ctx.beginPath()
        ctx.move(to: end)
        ctx.addLine(to: leftWing)
        ctx.addLine(to: rightWing)
        ctx.closePath()
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }

    private static func drawBlurRegion(
        rect: CGRect,
        style: BlurStyle,
        strength: CGFloat,
        sourceImage: CGImage?,
        cropSizePoints: CGSize,
        backingScale: CGFloat,
        in ctx: CGContext
    ) {
        let clipPath = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()

        if style == .blackout {
            ctx.setFillColor(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1.0).cgColor)
            ctx.fill(rect)
            return
        }

        guard let sourceImage else {
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.fill(rect)
            return
        }

        let imgW = CGFloat(sourceImage.width)
        let imgH = CGFloat(sourceImage.height)
        let scaleX = imgW / max(1, cropSizePoints.width)
        let scaleY = imgH / max(1, cropSizePoints.height)

        let pixelRect = CGRect(
            x: max(0, rect.minX * scaleX),
            y: max(0, rect.minY * scaleY),
            width: min(imgW - max(0, rect.minX * scaleX), rect.width * scaleX),
            height: min(imgH - max(0, rect.minY * scaleY), rect.height * scaleY)
        ).integral

        guard pixelRect.width >= 1, pixelRect.height >= 1,
              let subImage = sourceImage.cropping(to: pixelRect)
        else { return }

        let ciInput = CIImage(cgImage: subImage)
        let filterName = (style == .mosaic) ? "CIPixellate" : "CIGaussianBlur"
        guard let filter = CIFilter(name: filterName) else { return }

        if style == .mosaic {
            filter.setValue(ciInput, forKey: kCIInputImageKey)
            filter.setValue(max(4, strength * backingScale * 0.9), forKey: kCIInputScaleKey)
        } else {
            let clamped = ciInput.clampedToExtent()
            filter.setValue(clamped, forKey: kCIInputImageKey)
            filter.setValue(max(2, strength * backingScale * 0.75), forKey: kCIInputRadiusKey)
        }

        guard let output = filter.outputImage,
              let rendered = ciContext.createCGImage(output, from: ciInput.extent)
        else { return }

        // Flip locally because our CGContext is Y-down while CGContext.draw expects Y-up image orientation.
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(rendered, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func drawSelectionOutline(for annotation: Annotation, in ctx: CGContext) {
        let box = annotation.boundingBox.insetBy(dx: -4, dy: -4)
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.25)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(box)
        ctx.restoreGState()
    }

    /// Exports the cropped region with all annotations flattened at full Retina resolution (or 1x if requested).
    static func renderFinalImage(
        fullImage: CGImage,
        displaySizePoints: CGSize,
        selectionRectTopLeft: CGRect,
        annotations: [Annotation],
        backingScale: CGFloat,
        resizeTo1x: Bool
    ) -> CGImage? {
        let scaleX = CGFloat(fullImage.width) / max(1, displaySizePoints.width)
        let scaleY = CGFloat(fullImage.height) / max(1, displaySizePoints.height)

        let cropPixels = CGRect(
            x: max(0, selectionRectTopLeft.minX * scaleX),
            y: max(0, selectionRectTopLeft.minY * scaleY),
            width: min(CGFloat(fullImage.width), selectionRectTopLeft.width * scaleX),
            height: min(CGFloat(fullImage.height), selectionRectTopLeft.height * scaleY)
        ).integral

        guard cropPixels.width >= 1, cropPixels.height >= 1,
              let croppedBase = fullImage.cropping(to: cropPixels)
        else { return nil }

        let exportScale = resizeTo1x ? 1.0 : backingScale
        let outWidth = max(1, Int(round(selectionRectTopLeft.width * exportScale)))
        let outHeight = max(1, Int(round(selectionRectTopLeft.height * exportScale)))

        let colorSpace = fullImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outWidth,
            height: outHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high
        // Draw base image right-side-up in Y-up CGContext
        ctx.draw(croppedBase, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

        // Flip to Y-down point coordinates for annotations
        ctx.translateBy(x: 0, y: CGFloat(outHeight))
        ctx.scaleBy(x: exportScale, y: -exportScale)

        drawAnnotations(
            annotations,
            in: ctx,
            sourceImage: croppedBase,
            cropSizePoints: selectionRectTopLeft.size,
            backingScale: exportScale,
            selectedID: nil
        )

        return ctx.makeImage()
    }

    /// Exports a standalone full-resolution `sourceImage` (e.g. stitched scrolling capture)
    /// with annotations drawn in `displayRectSizePoints` scaled proportionally to the image pixels.
    static func renderFinalImage(
        sourceImage: CGImage,
        displayRectSizePoints: CGSize,
        annotations: [Annotation],
        backingScale: CGFloat,
        resizeTo1x: Bool
    ) -> CGImage? {
        let divisor: CGFloat = resizeTo1x ? max(1.0, backingScale) : 1.0
        let outWidth = max(1, Int(round(CGFloat(sourceImage.width) / divisor)))
        let outHeight = max(1, Int(round(CGFloat(sourceImage.height) / divisor)))

        let colorSpace = sourceImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outWidth,
            height: outHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high
        ctx.draw(sourceImage, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

        let scaleX = CGFloat(outWidth) / max(1, displayRectSizePoints.width)
        let scaleY = CGFloat(outHeight) / max(1, displayRectSizePoints.height)
        ctx.translateBy(x: 0, y: CGFloat(outHeight))
        ctx.scaleBy(x: scaleX, y: -scaleY)

        drawAnnotations(
            annotations,
            in: ctx,
            sourceImage: sourceImage,
            cropSizePoints: displayRectSizePoints,
            backingScale: max(scaleX, scaleY),
            selectedID: nil
        )

        return ctx.makeImage()
    }
}
