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
    static func captureActiveDisplay(excludingOwnPID: pid_t = ProcessInfo.processInfo.processIdentifier) async throws -> DisplaySnapshot {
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

        // Exclude our own Gaze overlay/pin windows from the frozen desktop snapshot.
        let excludedApps = content.applications.filter { $0.processID == excludingOwnPID }
        let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])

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

        // Convert SCWindow global top-left frames into display-local top-left frames.
        let displayOriginTopLeft = scDisplay.frame.origin
        let displayBoundsLocal = CGRect(origin: .zero, size: scDisplay.frame.size)

        let detectedWindows: [DetectedWindow] = content.windows.compactMap { win in
            guard win.isOnScreen,
                  win.windowLayer == 0,
                  let app = win.owningApplication,
                  app.processID != excludingOwnPID,
                  win.frame.width >= 32,
                  win.frame.height >= 32
            else { return nil }

            let local = CGRect(
                x: win.frame.minX - displayOriginTopLeft.x,
                y: win.frame.minY - displayOriginTopLeft.y,
                width: win.frame.width,
                height: win.frame.height
            ).intersection(displayBoundsLocal)

            guard !local.isNull, local.width >= 32, local.height >= 32 else { return nil }

            return DetectedWindow(
                windowID: win.windowID,
                ownerName: app.applicationName,
                title: win.title ?? "",
                localRect: local
            )
        }

        return DisplaySnapshot(
            displayID: scDisplay.displayID,
            screenFrame: targetInfo.frame,
            backingScale: targetInfo.scale,
            image: cgImage,
            windows: detectedWindows
        )
    }
}
