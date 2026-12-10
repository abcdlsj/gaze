import AppKit
import CoreText
import SwiftUI

/// Gaze refined neutral ("Ceramic & Graphite") design tokens.
/// Built on high-craft neutral luminance layers, crisp specular hairlines,
/// graphite primary actions, and a restrained muted cobalt accent.
enum GazeTheme {
    // MARK: - Bundled Geist Typography

    /// Registers bundled Geist variable font once for both app runtime and XCTest host.
    @MainActor
    static func registerBundledFonts() {
        struct Once {
            @MainActor static var registered = false
        }
        guard !Once.registered else { return }
        Once.registered = true

        let candidates: [URL?] = [
            Bundle.main.url(forResource: "Geist-Variable", withExtension: "ttf"),
            Bundle.main.url(forResource: "Geist-Variable", withExtension: "ttf", subdirectory: "Fonts"),
        ]
        for case let url? in candidates {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font.custom("Geist", size: size).weight(weight)
    }

    static func nsFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFontDescriptor(fontAttributes: [
            .family: "Geist",
            .traits: [NSFontDescriptor.TraitKey.weight: weight],
        ])
        if let f = NSFont(descriptor: base, size: size),
           f.familyName?.localizedCaseInsensitiveContains("Geist") == true
        {
            return f
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    // MARK: - Adaptive NSColor helpers

    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        }
    }

    private static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
        NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
    }

    // MARK: - Restrained Premium Accents (NSColor)

    /// Restrained muted cobalt (#2E6BE6 light / #5B92FF dark) — used sparingly for active indicators & focus
    static let accentNS = adaptive(
        light: srgb(46, 107, 230),
        dark: srgb(91, 146, 255)
    )

    static let accentStrongNS = adaptive(
        light: srgb(34, 88, 204),
        dark: srgb(122, 168, 255)
    )

    /// Primary confirm / copy action — high-contrast graphite ink pill (Apple / Linear aesthetic)
    static let primaryActionBgNS = adaptive(
        light: srgb(28, 28, 31),
        dark: srgb(242, 242, 245)
    )

    static let primaryActionBgHoverNS = adaptive(
        light: srgb(48, 48, 54),
        dark: srgb(255, 255, 255)
    )

    static let primaryActionFgNS = adaptive(
        light: srgb(255, 255, 255),
        dark: srgb(22, 22, 25)
    )

    /// Muted crimson — only revealed on destructive hover (Close / Cancel)
    static let destructiveNS = adaptive(
        light: srgb(201, 59, 66),
        dark: srgb(238, 99, 106)
    )

    /// Status indicator (granted permission) — refined muted sage-emerald
    static let statusGrantedNS = adaptive(
        light: srgb(38, 138, 92),
        dark: srgb(76, 194, 138)
    )

    static let statusPendingNS = adaptive(
        light: srgb(184, 122, 34),
        dark: srgb(228, 168, 72)
    )

    // MARK: - Layered Neutral Surfaces (NSColor)

    /// Preferences content canvas
    static let windowBgNS = adaptive(
        light: srgb(242, 243, 246),   // #F2F3F6 cool alabaster
        dark: srgb(22, 22, 26)        // #16161A deep anodized graphite
    )

    /// Preferences canvas bottom tone (subtle optical depth gradient)
    static let windowBgBottomNS = adaptive(
        light: srgb(235, 236, 241),   // #EBECL1
        dark: srgb(17, 17, 21)        // #111115
    )

    /// Preferences unified top header / sidebar tint fallback
    static let headerBgNS = adaptive(
        light: srgb(246, 246, 248, 0.84),
        dark: srgb(28, 28, 33, 0.86)
    )

    /// Preferences frosted sidebar base tint
    static let sidebarBgNS = adaptive(
        light: srgb(239, 240, 243, 0.78),
        dark: srgb(30, 30, 34, 0.78)
    )

    /// Preferences active tab / selection surface
    static let sidebarSelectionNS = adaptive(
        light: srgb(255, 255, 255, 0.96),
        dark: srgb(255, 255, 255, 0.11)
    )

    /// Elevated grouped card
    static let cardBgNS = adaptive(
        light: srgb(255, 255, 255),
        dark: srgb(32, 32, 38)        // #202026 machined graphite
    )

    /// Subtle nested control surface (segmented track, keycap well, pill)
    static let controlBgNS = adaptive(
        light: srgb(232, 233, 238),   // #E8E9EE
        dark: srgb(16, 16, 20)        // #101014 recessed well
    )

    /// Subtle hover fill on toolbar / controls
    static let hoverFillNS = adaptive(
        light: srgb(24, 24, 28, 0.065),
        dark: srgb(255, 255, 255, 0.085)
    )

    static let pressFillNS = adaptive(
        light: srgb(24, 24, 28, 0.11),
        dark: srgb(255, 255, 255, 0.14)
    )

    /// Frosted floating bar surface tint
    static let toolbarTintNS = adaptive(
        light: srgb(252, 252, 253, 0.82),
        dark: srgb(30, 30, 34, 0.82)
    )

    /// Floating HUD pill (dimension badge / hovered window label) — always obsidian glass
    static let hudPillBgNS = srgb(24, 24, 27, 0.84)
    static let hudPillBorderNS = srgb(255, 255, 255, 0.14)
    static let hudPillTextNS = srgb(250, 250, 252, 0.96)
    static let hudPillSubtextNS = srgb(184, 184, 194, 0.86)

    // MARK: - Ink Ramp & Hairlines (NSColor)

    static let inkPrimaryNS = adaptive(
        light: srgb(24, 24, 27),      // #18181B
        dark: srgb(244, 244, 246)     // #F4F4F6
    )

    static let inkSecondaryNS = adaptive(
        light: srgb(98, 98, 108),     // #62626C
        dark: srgb(158, 158, 168)     // #9E9EA8
    )

    static let inkTertiaryNS = adaptive(
        light: srgb(142, 142, 152),   // #8E8E98
        dark: srgb(112, 112, 122)     // #70707A
    )

    static let borderSubtleNS = adaptive(
        light: srgb(24, 24, 28, 0.075),
        dark: srgb(255, 255, 255, 0.085)
    )

    static let borderStrongNS = adaptive(
        light: srgb(24, 24, 28, 0.14),
        dark: srgb(255, 255, 255, 0.15)
    )

    static let innerHighlightNS = adaptive(
        light: srgb(255, 255, 255, 0.72),
        dark: srgb(255, 255, 255, 0.07)
    )

    // MARK: - SwiftUI Color Wrappers

    static var accent: Color { Color(nsColor: accentNS) }
    static var accentStrong: Color { Color(nsColor: accentStrongNS) }
    static var primaryActionBg: Color { Color(nsColor: primaryActionBgNS) }
    static var primaryActionFg: Color { Color(nsColor: primaryActionFgNS) }
    static var destructive: Color { Color(nsColor: destructiveNS) }
    static var statusGranted: Color { Color(nsColor: statusGrantedNS) }
    static var statusPending: Color { Color(nsColor: statusPendingNS) }

    static var windowBg: Color { Color(nsColor: windowBgNS) }
    static var windowBgBottom: Color { Color(nsColor: windowBgBottomNS) }
    static var headerBg: Color { Color(nsColor: headerBgNS) }
    static var sidebarBg: Color { Color(nsColor: sidebarBgNS) }
    static var sidebarSelection: Color { Color(nsColor: sidebarSelectionNS) }
    static var cardBg: Color { Color(nsColor: cardBgNS) }
    static var controlBg: Color { Color(nsColor: controlBgNS) }

    static var inkPrimary: Color { Color(nsColor: inkPrimaryNS) }
    static var inkSecondary: Color { Color(nsColor: inkSecondaryNS) }
    static var inkTertiary: Color { Color(nsColor: inkTertiaryNS) }

    static var borderSubtle: Color { Color(nsColor: borderSubtleNS) }
    static var borderStrong: Color { Color(nsColor: borderStrongNS) }
    static var innerHighlight: Color { Color(nsColor: innerHighlightNS) }
}
