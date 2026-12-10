import CoreGraphics
import Foundation

enum StitchResult: @unchecked Sendable {
    case stitched(image: CGImage, addedPixels: Int)
    case noMovement
    case maxHeightReached(image: CGImage)
}

/// Pure vertical image stitcher for scrolling screenshots.
///
/// Strategy:
/// - Samples luminance across the central 76% of the frame width (ignoring edge scrollbars and window chrome).
/// - Uses a template band in the upper-middle of the incoming frame (avoiding fixed sticky headers at the top
///   and sticky footers at the bottom) and matches it against the trailing window of the accumulated image.
/// - Computes normalized Mean Absolute Difference (MAD) across candidate vertical shifts `dy`.
/// - Appends only the newly revealed bottom slice (`dy` rows) when the match is confident.
enum ImageStitcher {
    /// Stitches `nextFrame` onto the bottom of `accumulated`, enforcing `maxHeight` in pixels.
    static func stitch(
        accumulated: CGImage,
        nextFrame: CGImage,
        maxHeight: Int
    ) -> StitchResult {
        guard accumulated.width == nextFrame.width,
              accumulated.width >= 16,
              nextFrame.height >= 32
        else {
            return .noMovement
        }

        if accumulated.height >= maxHeight {
            return .maxHeightReached(image: accumulated)
        }

        guard let shift = estimateVerticalShift(previous: accumulated, next: nextFrame) else {
            return .noMovement
        }

        if shift <= 2 {
            return .noMovement
        }

        let remainingCapacity = max(0, maxHeight - accumulated.height)
        let addedRows = min(shift, remainingCapacity)
        guard addedRows > 0 else {
            return .maxHeightReached(image: accumulated)
        }

        guard let combined = appendBottomSlice(
            base: accumulated,
            source: nextFrame,
            sliceHeight: addedRows
        ) else {
            return .noMovement
        }

        if combined.height >= maxHeight {
            return .maxHeightReached(image: combined)
        }
        return .stitched(image: combined, addedPixels: addedRows)
    }

    /// Estimates how many pixels the content scrolled downward between `previous` (accumulated) and `next`.
    /// Returns `nil` if no reliable overlap match was found, or `0` if content did not move.
    static func estimateVerticalShift(previous: CGImage, next: CGImage) -> Int? {
        let width = next.width
        let nextH = next.height
        let prevH = previous.height

        // Inspect only the tail of `previous` that corresponds to the last frame height
        let tailHeight = min(prevH, nextH)
        let tailY = prevH - tailHeight
        guard let prevTail = previous.cropping(to: CGRect(x: 0, y: tailY, width: width, height: tailHeight)) else {
            return nil
        }

        // Sample central horizontal strip (12%..88%) to ignore scrollbars and side borders
        let sampleX = Int(Double(width) * 0.12)
        let sampleW = max(8, Int(Double(width) * 0.76))
        let downsampledW = min(sampleW, 120)

        guard let prevGray = extractGrayscale(from: prevTail, cropX: sampleX, cropW: sampleW, targetW: downsampledW),
              let nextGray = extractGrayscale(from: next, cropX: sampleX, cropW: sampleW, targetW: downsampledW)
        else {
            return nil
        }

        // Fast check: did the viewport barely change at all? (shift == 0)
        let zeroMAD = compareBands(
            a: prevGray, aRowStart: tailHeight - nextH + Int(Double(nextH) * 0.25),
            b: nextGray, bRowStart: Int(Double(nextH) * 0.25),
            bandHeight: max(12, Int(Double(nextH) * 0.5)),
            stride: downsampledW
        )
        if tailHeight == nextH, zeroMAD < 1.5 {
            return 0
        }

        // Pick a template band inside `next` away from sticky headers (top 18%) and sticky footers (bottom 15%)
        let templateTop = Int(Double(nextH) * 0.20)
        let bandHeight = max(20, min(80, Int(Double(nextH) * 0.24)))
        guard templateTop + bandHeight < nextH else { return nil }

        // If content scrolled down by `dy` pixels, row `templateTop` in `next` was previously at
        // row `templateTop + dy` in `prevTail` (when `tailHeight == nextH`).
        let maxShift = min(nextH - bandHeight - templateTop - 1, Int(Double(nextH) * 0.78))
        guard maxShift >= 4 else { return nil }

        // Coarse search (step 3) then fine search around best candidate
        var bestShift = 0
        var bestScore = Double.greatestFiniteMagnitude

        let coarseStep = 3
        for dy in stride(from: 0, through: maxShift, by: coarseStep) {
            let prevRow = (tailHeight - nextH) + templateTop + dy
            guard prevRow >= 0, prevRow + bandHeight <= tailHeight else { continue }
            let mad = compareBands(
                a: prevGray, aRowStart: prevRow,
                b: nextGray, bRowStart: templateTop,
                bandHeight: bandHeight,
                stride: downsampledW
            )
            if mad < bestScore {
                bestScore = mad
                bestShift = dy
            }
        }

        let refineLo = max(0, bestShift - coarseStep)
        let refineHi = min(maxShift, bestShift + coarseStep)
        for dy in refineLo...refineHi {
            let prevRow = (tailHeight - nextH) + templateTop + dy
            guard prevRow >= 0, prevRow + bandHeight <= tailHeight else { continue }
            let mad = compareBands(
                a: prevGray, aRowStart: prevRow,
                b: nextGray, bRowStart: templateTop,
                bandHeight: bandHeight,
                stride: downsampledW
            )
            if mad < bestScore {
                bestScore = mad
                bestShift = dy
            }
        }

        // Require reasonably strong pixel agreement (MAD < 18 out of 255)
        guard bestScore < 18.0 else { return nil }
        return bestShift
    }

    private static func extractGrayscale(
        from image: CGImage,
        cropX: Int,
        cropW: Int,
        targetW: Int
    ) -> [UInt8]? {
        let height = image.height
        guard let cropped = image.cropping(to: CGRect(x: cropX, y: 0, width: cropW, height: height)) else {
            return nil
        }

        var buffer = [UInt8](repeating: 0, count: targetW * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &buffer,
            width: targetW,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: targetW,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: targetW, height: height))
        return buffer
    }

    private static func compareBands(
        a: [UInt8], aRowStart: Int,
        b: [UInt8], bRowStart: Int,
        bandHeight: Int,
        stride: Int
    ) -> Double {
        guard aRowStart >= 0, bRowStart >= 0 else { return .greatestFiniteMagnitude }
        var sum = 0
        var count = 0
        // Sample every 2nd row for speed
        for r in Swift.stride(from: 0, to: bandHeight, by: 2) {
            let aBase = (aRowStart + r) * stride
            let bBase = (bRowStart + r) * stride
            guard aBase + stride <= a.count, bBase + stride <= b.count else { break }
            for c in 0..<stride {
                sum += abs(Int(a[aBase + c]) - Int(b[bBase + c]))
            }
            count += stride
        }
        guard count > 0 else { return .greatestFiniteMagnitude }
        return Double(sum) / Double(count)
    }

    private static func appendBottomSlice(
        base: CGImage,
        source: CGImage,
        sliceHeight: Int
    ) -> CGImage? {
        let width = base.width
        let baseH = base.height
        let newH = baseH + sliceHeight

        let sliceRect = CGRect(x: 0, y: source.height - sliceHeight, width: width, height: sliceHeight)
        guard let slice = source.cropping(to: sliceRect) else { return nil }

        let colorSpace = base.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // CoreGraphics origin is bottom-left: draw new slice at y=0, base image above it at y=sliceHeight
        ctx.draw(slice, in: CGRect(x: 0, y: 0, width: width, height: sliceHeight))
        ctx.draw(base, in: CGRect(x: 0, y: sliceHeight, width: width, height: baseH))
        return ctx.makeImage()
    }
}
