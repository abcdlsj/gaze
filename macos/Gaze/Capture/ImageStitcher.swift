import CoreGraphics
import Foundation

enum StitchResult: @unchecked Sendable {
    case stitched(image: CGImage, addedPixels: Int)
    case noMovement
    case maxHeightReached(image: CGImage)
}

enum ScrollPushOutcome: Sendable {
    case appended(addedPixels: Int, totalHeight: Int)
    case noMovement
    case maxHeightReached(totalHeight: Int)
}

/// Stateful, memory-efficient vertical stitcher for scrolling screenshots.
///
/// - Compares consecutive full viewport frames (never a stale tail with duplicated footers).
/// - Dynamically detects sticky headers and sticky footers via per-row zero-shift MAD.
/// - Picks the highest-variance template band in the moving interior so blank/whitespace regions
///   never cause false `dy = 0` matches.
/// - Verifies candidate shifts across the full moving overlap.
/// - Stores lightweight cropped slices during capture and composites the final tall `CGImage`
///   once on `finalize()`, avoiding O(N^2) full-bitmap reallocations on every frame.
final class ScrollingStitcher: @unchecked Sendable {
    private struct SliceEntry {
        let image: CGImage
        let height: Int
    }

    let width: Int
    let frameHeight: Int
    let maxHeight: Int

    private var lastFrame: CGImage
    private var lastGray: [UInt8]
    private let sampleX: Int
    private let sampleW: Int
    private let downsampledW: Int

    private var bodySlices: [SliceEntry] = []
    private var bodyHeight: Int = 0
    private var lockedFooterHeight: Int?
    private var frameCount: Int = 1

    init?(firstFrame: CGImage, maxHeight: Int) {
        guard firstFrame.width >= 16, firstFrame.height >= 32 else { return nil }
        self.width = firstFrame.width
        self.frameHeight = firstFrame.height
        self.maxHeight = max(firstFrame.height, maxHeight)
        self.sampleX = Int(Double(firstFrame.width) * 0.10)
        self.sampleW = max(8, Int(Double(firstFrame.width) * 0.80))
        self.downsampledW = min(sampleW, 160)

        guard let gray = ImageStitcher.extractGrayscale(
            from: firstFrame,
            cropX: sampleX,
            cropW: sampleW,
            targetW: downsampledW
        ) else {
            return nil
        }

        self.lastFrame = firstFrame
        self.lastGray = gray
        self.bodySlices = [SliceEntry(image: firstFrame, height: firstFrame.height)]
        self.bodyHeight = firstFrame.height
    }

    var currentHeight: Int {
        min(maxHeight, bodyHeight + (lockedFooterHeight ?? 0))
    }

    var totalFrames: Int {
        frameCount
    }

    func pushFrame(_ nextFrame: CGImage) -> ScrollPushOutcome {
        guard nextFrame.width == width, nextFrame.height == frameHeight else {
            return .noMovement
        }
        if currentHeight >= maxHeight {
            return .maxHeightReached(totalHeight: currentHeight)
        }

        guard let nextGray = ImageStitcher.extractGrayscale(
            from: nextFrame,
            cropX: sampleX,
            cropW: sampleW,
            targetW: downsampledW
        ) else {
            return .noMovement
        }

        guard let match = ImageStitcher.estimateMatch(
            prevGray: lastGray,
            nextGray: nextGray,
            height: frameHeight,
            stride: downsampledW,
            lockedFooterHeight: lockedFooterHeight
        ) else {
            return .noMovement
        }

        if match.shift <= 2 {
            return .noMovement
        }

        // On the first moving frame, lock the sticky footer height and trim it from frame 0
        // so the window bottom chrome / sticky footer is only appended once at `finalize()`.
        if lockedFooterHeight == nil {
            let footerH = min(match.bottomStatic, Int(Double(frameHeight) * 0.30))
            lockedFooterHeight = footerH
            if footerH > 0, let first = bodySlices.first {
                let trimmedH = frameHeight - footerH
                if trimmedH > 0,
                   let trimmed = first.image.cropping(to: CGRect(x: 0, y: 0, width: width, height: trimmedH))
                {
                    bodySlices[0] = SliceEntry(image: trimmed, height: trimmedH)
                    bodyHeight = trimmedH
                }
            }
        }

        let footerH = lockedFooterHeight ?? 0
        let scrollBottom = frameHeight - footerH
        let remainingCapacity = max(0, maxHeight - (bodyHeight + footerH))
        let addedRows = min(match.shift, min(scrollBottom, remainingCapacity))
        guard addedRows > 0 else {
            return .maxHeightReached(totalHeight: currentHeight)
        }

        let sliceRect = CGRect(x: 0, y: scrollBottom - addedRows, width: width, height: addedRows)
        guard let slice = nextFrame.cropping(to: sliceRect) else {
            return .noMovement
        }

        bodySlices.append(SliceEntry(image: slice, height: addedRows))
        bodyHeight += addedRows
        lastFrame = nextFrame
        lastGray = nextGray
        frameCount += 1

        let totalH = currentHeight
        if totalH >= maxHeight {
            return .maxHeightReached(totalHeight: totalH)
        }
        return .appended(addedPixels: addedRows, totalHeight: totalH)
    }

    func finalize() -> CGImage? {
        let footerH = lockedFooterHeight ?? 0
        let totalH = min(maxHeight, bodyHeight + footerH)
        guard totalH > 0 else { return nil }

        // Fast path: single frame with no stitched slices
        if bodySlices.count == 1 && footerH == 0 {
            return bodySlices[0].image
        }

        let colorSpace = lastFrame.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return bodySlices.first?.image
        }

        // CoreGraphics origin is bottom-left; draw from top (y = totalH) downward.
        var cursorTop = totalH
        for entry in bodySlices {
            let drawH = min(entry.height, cursorTop)
            guard drawH > 0 else { break }
            cursorTop -= drawH
            let imgToDraw: CGImage
            if drawH < entry.height,
               let cropped = entry.image.cropping(to: CGRect(x: 0, y: 0, width: width, height: drawH))
            {
                imgToDraw = cropped
            } else {
                imgToDraw = entry.image
            }
            ctx.draw(imgToDraw, in: CGRect(x: 0, y: cursorTop, width: width, height: drawH))
        }

        if footerH > 0, cursorTop > 0 {
            let drawFooterH = min(footerH, cursorTop)
            let footerRect = CGRect(x: 0, y: frameHeight - drawFooterH, width: width, height: drawFooterH)
            if let footerImg = lastFrame.cropping(to: footerRect) {
                ctx.draw(footerImg, in: CGRect(x: 0, y: cursorTop - drawFooterH, width: width, height: drawFooterH))
            }
        }

        return ctx.makeImage()
    }
}

/// Pure vertical image stitcher utilities & stateless single-step helper.
enum ImageStitcher {
    struct ShiftMatch: Sendable {
        let shift: Int
        let topStatic: Int
        let bottomStatic: Int
        let overlapMAD: Double
    }

    /// Stateless single-step stitch helper (convenient for unit tests and 2-frame stitching).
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

    /// Estimates how many pixels the content scrolled downward between `previous` and `next`.
    static func estimateVerticalShift(previous: CGImage, next: CGImage) -> Int? {
        let width = next.width
        let nextH = next.height
        let prevH = previous.height

        let tailHeight = min(prevH, nextH)
        guard tailHeight == nextH else { return nil }
        let tailY = prevH - tailHeight
        guard let prevTail = previous.cropping(to: CGRect(x: 0, y: tailY, width: width, height: tailHeight)) else {
            return nil
        }

        let sampleX = Int(Double(width) * 0.10)
        let sampleW = max(8, Int(Double(width) * 0.80))
        let downsampledW = min(sampleW, 160)

        guard let prevGray = extractGrayscale(from: prevTail, cropX: sampleX, cropW: sampleW, targetW: downsampledW),
              let nextGray = extractGrayscale(from: next, cropX: sampleX, cropW: sampleW, targetW: downsampledW)
        else {
            return nil
        }

        return estimateMatch(
            prevGray: prevGray,
            nextGray: nextGray,
            height: nextH,
            stride: downsampledW,
            lockedFooterHeight: nil
        )?.shift
    }

    static func estimateMatch(
        prevGray: [UInt8],
        nextGray: [UInt8],
        height: Int,
        stride: Int,
        lockedFooterHeight: Int?
    ) -> ShiftMatch? {
        guard height >= 32, stride >= 8 else { return nil }

        // 1. Per-row MAD at zero shift to detect stationary frames & sticky headers/footers.
        var sameDiffs = [Double](repeating: 0, count: height)
        var changedRows = 0
        for y in 0..<height {
            let d = rowMAD(a: prevGray, aRow: y, b: nextGray, bRow: y, stride: stride)
            sameDiffs[y] = d
            if d > 2.5 {
                changedRows += 1
            }
        }

        // Fast stationary exit: fewer than 4 rows changed across the entire frame.
        if changedRows < 4 {
            return ShiftMatch(shift: 0, topStatic: 0, bottomStatic: 0, overlapMAD: 0)
        }

        // 2. Detect contiguous static header/footer bands, capped at 35% each.
        let maxMargin = Int(Double(height) * 0.35)
        var topStatic = 0
        while topStatic < maxMargin && sameDiffs[topStatic] <= 2.2 {
            topStatic += 1
        }
        var detectedBottomStatic = 0
        while detectedBottomStatic < maxMargin && sameDiffs[height - 1 - detectedBottomStatic] <= 2.2 {
            detectedBottomStatic += 1
        }
        let effectiveBottomStatic = lockedFooterHeight ?? detectedBottomStatic

        let scrollTop = topStatic
        let scrollBottom = height - effectiveBottomStatic
        let interiorH = scrollBottom - scrollTop
        guard interiorH >= 24 else {
            return ShiftMatch(shift: 0, topStatic: topStatic, bottomStatic: detectedBottomStatic, overlapMAD: 0)
        }

        // 3. Full-overlap coarse-to-fine search across [1 .. maxShift].
        //    Comparing the entire moving overlap [scrollTop + dy ..< scrollBottom] vs
        //    [scrollTop ..< scrollBottom - dy] avoids artificial template-offset caps and
        //    works cleanly even when large portions of the viewport are blank whitespace.
        let minOverlapH = max(24, Int(Double(interiorH) * 0.15))
        let maxShift = interiorH - minOverlapH
        guard maxShift >= 3 else { return nil }

        let coarseStep = 4
        let coarseRowStep = max(2, interiorH / 64)
        var candidates: [(dy: Int, mad: Double)] = []
        for dy in Swift.stride(from: 1, through: maxShift, by: coarseStep) {
            let overlapH = interiorH - dy
            let mad = compareBands(
                a: prevGray, aRowStart: scrollTop + dy,
                b: nextGray, bRowStart: scrollTop,
                bandHeight: overlapH,
                stride: stride,
                rowStep: coarseRowStep
            )
            candidates.append((dy, mad))
        }
        guard !candidates.isEmpty else { return nil }
        candidates.sort { $0.mad < $1.mad }

        // Keep up to 4 well-separated coarse peaks to avoid periodic-pattern traps.
        var topSeeds: [Int] = []
        for c in candidates {
            if topSeeds.allSatisfy({ abs($0 - c.dy) > coarseStep * 2 }) {
                topSeeds.append(c.dy)
                if topSeeds.count >= 4 { break }
            }
        }

        // 4. Fine search (±coarseStep) around top seeds with denser row sampling.
        var bestShift = 0
        var bestVerifyMAD = Double.greatestFiniteMagnitude
        let fineRowStep = interiorH > 320 ? 3 : 1

        for seed in topSeeds {
            let lo = max(1, seed - coarseStep)
            let hi = min(maxShift, seed + coarseStep)
            for dy in lo...hi {
                let overlapH = interiorH - dy
                guard overlapH >= minOverlapH else { continue }
                let verifyMAD = compareBands(
                    a: prevGray, aRowStart: scrollTop + dy,
                    b: nextGray, bRowStart: scrollTop,
                    bandHeight: overlapH,
                    stride: stride,
                    rowStep: fineRowStep
                )
                if verifyMAD < bestVerifyMAD {
                    bestVerifyMAD = verifyMAD
                    bestShift = dy
                }
            }
        }

        guard bestShift >= 1, bestVerifyMAD < 16.0 else { return nil }

        // Reject ambiguous shifts when zero-shift interior MAD is already better than the matched shift.
        let zeroInteriorMAD = sameDiffs[scrollTop..<scrollBottom].reduce(0, +) / Double(interiorH)
        if zeroInteriorMAD < 1.5 && bestVerifyMAD >= zeroInteriorMAD * 0.9 {
            return ShiftMatch(shift: 0, topStatic: topStatic, bottomStatic: detectedBottomStatic, overlapMAD: zeroInteriorMAD)
        }

        return ShiftMatch(
            shift: bestShift,
            topStatic: topStatic,
            bottomStatic: detectedBottomStatic,
            overlapMAD: bestVerifyMAD
        )
    }

    static func extractGrayscale(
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

    private static func rowMAD(
        a: [UInt8], aRow: Int,
        b: [UInt8], bRow: Int,
        stride: Int
    ) -> Double {
        let aBase = aRow * stride
        let bBase = bRow * stride
        guard aBase >= 0, bBase >= 0, aBase + stride <= a.count, bBase + stride <= b.count else {
            return .greatestFiniteMagnitude
        }
        var sum = 0
        for c in 0..<stride {
            sum += abs(Int(a[aBase + c]) - Int(b[bBase + c]))
        }
        return Double(sum) / Double(stride)
    }

    private static func compareBands(
        a: [UInt8], aRowStart: Int,
        b: [UInt8], bRowStart: Int,
        bandHeight: Int,
        stride: Int,
        rowStep: Int = 2
    ) -> Double {
        guard aRowStart >= 0, bRowStart >= 0 else { return .greatestFiniteMagnitude }
        var sum = 0
        var count = 0
        for r in Swift.stride(from: 0, to: bandHeight, by: max(1, rowStep)) {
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
