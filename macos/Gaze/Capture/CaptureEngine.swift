import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

struct DetectedWindow: Sendable {
    let windowID: CGWindowID
    let ownerName: String
    let title: String
    /// Frame in **display-local top-left (Y-down) point coordinates**.
    let localRect: CGRect
}

struct DisplaySnapshot: @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let screenFrame: CGRect
    let backingScale: CGFloat
    let image: CGImage
    let windows: [DetectedWindow]
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case displayNotFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable Gaze in System Settings → Privacy & Security → Screen Recording."
        case .displayNotFound:
            return "Could not find the active display."
        case .captureFailed(let msg):
            return "Screen capture failed: \(msg)"
        }
    }
}

/// Pure `ScreenCaptureKit` capture engine (zero deprecated `CGWindowListCreateImage` calls).
enum CaptureEngine {
    /// Captures the display currently under the mouse cursor, along with visible window rects on that display.
    /// Only windows in `excludingWindowIDs` (e.g. Gaze's own capture chrome/HUD) are omitted so Gaze's
    /// Settings window and pinned panels remain capturable and selectable.
    static func captureActiveDisplay(excludingWindowIDs: Set<CGWindowID> = []) async throws -> DisplaySnapshot {
        let mouseLocation = await MainActor.run { NSEvent.mouseLocation }
        let screensInfo: [(displayID: CGDirectDisplayID, frame: CGRect, scale: CGFloat, containsMouse: Bool)] = await MainActor.run {
            NSScreen.screens.compactMap { screen in
                guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return (
                    displayID: CGDirectDisplayID(num.uint32Value),
                    frame: screen.frame,
                    scale: screen.backingScaleFactor,
                    containsMouse: screen.frame.contains(mouseLocation)
                )
            }
        }

        guard let targetInfo = screensInfo.first(where: \.containsMouse) ?? screensInfo.first else {
            throw CaptureError.displayNotFound
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !PermissionsManager.hasScreenRecording {
                throw CaptureError.permissionDenied
            }
            throw CaptureError.captureFailed(error.localizedDescription)
        }

        guard let scDisplay = content.displays.first(where: { $0.displayID == targetInfo.displayID })
            ?? content.displays.first
        else {
            throw CaptureError.displayNotFound
        }

        // Exclude only Gaze's capture chrome/HUD windows (by CGWindowID), keeping Gaze Settings & Pin panels capturable.
        let excludedWindows = content.windows.filter { excludingWindowIDs.contains($0.windowID) }
        let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedWindows)

        let config = SCStreamConfiguration()
        config.width = Int(round(targetInfo.frame.width * targetInfo.scale))
        config.height = Int(round(targetInfo.frame.height * targetInfo.scale))
        config.showsCursor = false
        config.scalesToFit = false
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw CaptureError.captureFailed(error.localizedDescription)
        }

        // Enumerate visible windows in strict WindowServer front-to-back Z-order via CGWindowListCopyWindowInfo.
        // SCShareableContent.windows does not guarantee front-to-back ordering and omits alpha/memory/sharing metadata.
        let detectedWindows = detectWindows(
            onDisplayFrame: scDisplay.frame,
            excludingWindowIDs: excludingWindowIDs
        )

        return DisplaySnapshot(
            displayID: scDisplay.displayID,
            screenFrame: targetInfo.frame,
            backingScale: targetInfo.scale,
            image: cgImage,
            windows: detectedWindows
        )
    }

    /// Captures a specific display-local (Y-down point coordinates) region on `displayID`.
    static func captureRegion(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        backingScale: CGFloat,
        localRect: CGRect,
        excludingOwnPID: pid_t = ProcessInfo.processInfo.processIdentifier
    ) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID })
            ?? content.displays.first
        else {
            throw CaptureError.displayNotFound
        }

        let excludedApps = content.applications.filter { $0.processID == excludingOwnPID }
        let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])

        let clamped = localRect.intersection(CGRect(origin: .zero, size: screenFrame.size))
        guard clamped.width >= 8, clamped.height >= 8 else {
            throw CaptureError.captureFailed("Selected region is too small.")
        }

        let config = SCStreamConfiguration()
        config.sourceRect = clamped
        config.width = max(1, Int(round(clamped.width * backingScale)))
        config.height = max(1, Int(round(clamped.height * backingScale)))
        config.showsCursor = false
        config.scalesToFit = false
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    // MARK: - Window Detection (Strict Front-to-Back Z-Order)

    struct RawWindowEntry: Sendable {
        let windowID: CGWindowID
        let ownerPID: pid_t
        let ownerName: String
        let title: String
        let layer: Int
        let alpha: Double
        let sharingState: Int
        let memoryUsage: Int64
        let isOnScreen: Bool
        /// Global Quartz top-left (Y-down) bounds.
        let bounds: CGRect
    }

    private static let ignoredOwnerNames: Set<String> = [
        "window server",
        "dock",
        "dockhelper",
        "controlstrip",
        "wallpaper",
        "wallpaperagent",
        "windowmanager",
        "spotlight",
        "textinputmenuagent",
        "cursoruiviewservice",
        "autofill",
        "universalcontrol",
        "osduihelper",
        "siri",
        "accessibilityvisualsagent",
        "coreservicesuiagent",
        "loginwindow",
        "screencapture",
        "screenshot",
    ]

    /// Queries `CGWindowListCopyWindowInfo` (strictly front-to-back on the active Space)
    /// and clips/filters windows to `displayFrame` (global Quartz top-left coordinates).
    static func detectWindows(
        onDisplayFrame displayFrame: CGRect,
        excludingWindowIDs: Set<CGWindowID> = [],
        excludingOwnPID: pid_t? = nil
    ) -> [DetectedWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let rawEntries: [RawWindowEntry] = infoList.compactMap { dict in
            guard let windowNumber = (dict[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let boundsDict = dict[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else {
                return nil
            }

            let pid = (dict[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let ownerName = (dict[kCGWindowOwnerName as String] as? String) ?? ""
            let title = (dict[kCGWindowName as String] as? String) ?? ""
            let layer = (dict[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (dict[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            let sharingState = (dict[kCGWindowSharingState as String] as? NSNumber)?.intValue ?? 1
            let memoryUsage = (dict[kCGWindowMemoryUsage as String] as? NSNumber)?.int64Value ?? 1
            let isOnScreen = (dict[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true

            return RawWindowEntry(
                windowID: CGWindowID(windowNumber),
                ownerPID: pid_t(pid),
                ownerName: ownerName,
                title: title,
                layer: layer,
                alpha: alpha,
                sharingState: sharingState,
                memoryUsage: memoryUsage,
                isOnScreen: isOnScreen,
                bounds: bounds
            )
        }

        return filterAndOrderWindows(
            rawEntries,
            displayFrame: displayFrame,
            excludingWindowIDs: excludingWindowIDs,
            excludingOwnPID: excludingOwnPID
        )
    }

    /// Pure filter/clip/dedupe pipeline preserving the input's front-to-back Z-order.
    static func filterAndOrderWindows(
        _ entries: [RawWindowEntry],
        displayFrame: CGRect,
        excludingWindowIDs: Set<CGWindowID> = [],
        excludingOwnPID: pid_t? = nil
    ) -> [DetectedWindow] {
        let displayBoundsLocal = CGRect(origin: .zero, size: displayFrame.size)
        let monW = displayFrame.width
        let monH = displayFrame.height
        var result: [DetectedWindow] = []
        result.reserveCapacity(entries.count)

        for entry in entries {
            if let excludingOwnPID, entry.ownerPID == excludingOwnPID {
                continue
            }
            guard !excludingWindowIDs.contains(entry.windowID),
                  entry.isOnScreen,
                  entry.sharingState != 0,
                  entry.memoryUsage != 0,
                  entry.alpha > 0.01,
                  (0...101).contains(entry.layer),
                  entry.bounds.width >= 32,
                  entry.bounds.height >= 32
            else {
                continue
            }

            let loweredOwner = entry.ownerName.lowercased()
            guard !loweredOwner.isEmpty, !ignoredOwnerNames.contains(loweredOwner) else {
                continue
            }

            let local = CGRect(
                x: entry.bounds.minX - displayFrame.minX,
                y: entry.bounds.minY - displayFrame.minY,
                width: entry.bounds.width,
                height: entry.bounds.height
            ).intersection(displayBoundsLocal)

            guard !local.isNull, local.width >= 32, local.height >= 32 else {
                continue
            }

            // Exclude the macOS menu bar strip and status-bar icon windows at the top edge,
            // while keeping menu-bar popovers (layer 25) and popup menus (layer 101) below it.
            if entry.layer >= 24 && local.minY <= 2 && local.height <= 44 {
                continue
            }

            // Exclude Finder's full-screen desktop backdrop window.
            if loweredOwner == "finder" && entry.title.isEmpty
                && (entry.layer != 0 || (local.width >= monW - 2 && local.height >= monH - 48))
            {
                continue
            }

            // Exclude untitled full-screen floating helper overlays that would swallow windows below.
            if entry.layer > 0 && entry.title.isEmpty
                && local.width >= monW - 8 && local.height >= monH - 60
            {
                continue
            }

            let candidate = DetectedWindow(
                windowID: entry.windowID,
                ownerName: entry.ownerName,
                title: entry.title,
                localRect: local
            )

            // Deduplicate identical-rect wrapper windows from the same owner while keeping frontmost Z-order.
            if let existingIdx = result.firstIndex(where: { existing in
                existing.ownerName.caseInsensitiveCompare(candidate.ownerName) == .orderedSame
                    && abs(existing.localRect.minX - candidate.localRect.minX) <= 1
                    && abs(existing.localRect.minY - candidate.localRect.minY) <= 1
                    && abs(existing.localRect.width - candidate.localRect.width) <= 1
                    && abs(existing.localRect.height - candidate.localRect.height) <= 1
            }) {
                if result[existingIdx].title.isEmpty && !candidate.title.isEmpty {
                    result[existingIdx] = candidate
                }
                continue
            }

            result.append(candidate)
        }

        return result
    }
}
