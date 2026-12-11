import AppKit
import Carbon
import Foundation

enum HotkeyAction: UInt32, CaseIterable, Sendable {
    case captureArea = 1
    case captureFullscreen = 2
    case captureWindow = 3
    case openClipboard = 4
    case captureScrolling = 5
    case captureOCR = 6
}

/// Global hotkey manager backed by Carbon `RegisterEventHotKey`.
/// Works across all Spaces and full-screen apps without requiring Accessibility permission.
@MainActor
final class HotkeyManager {
    private static let signature = OSType(0x47415A45) // 'GAZE'
    private static let escapeHotKeyID: UInt32 = 100

    private nonisolated(unsafe) var hotKeyRefs: [HotkeyAction: EventHotKeyRef] = [:]
    private var activeShortcuts: [HotkeyAction: String] = [:]
    private nonisolated(unsafe) var escapeHotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    var onTrigger: ((HotkeyAction) -> Void)?
    var onEscapePressed: (() -> Void)?

    var isEscapeInterceptActive: Bool { escapeHotKeyRef != nil }

    private static weak var sharedInstance: HotkeyManager?

    init() {
        Self.sharedInstance = self
        installHandler()
    }

    deinit {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let escapeRef = escapeHotKeyRef {
            UnregisterEventHotKey(escapeRef)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    /// Applies all configured shortcuts per-action without clearing unrelated bindings.
    /// When a new shortcut fails to register, the previous working binding for that action
    /// is restored and the failure reason is returned for UI feedback.
    @discardableResult
    func apply(config: HotkeyConfig) -> [HotkeyAction: String] {
        var failures: [HotkeyAction: String] = [:]
        let pairs: [(HotkeyAction, String)] = [
            (.captureArea, config.captureArea),
            (.captureFullscreen, config.captureFullscreen),
            (.captureWindow, config.captureWindow),
            (.captureScrolling, config.captureScrolling),
            (.captureOCR, config.captureOCR),
            (.openClipboard, config.openClipboard),
        ]
        for (action, rawShortcut) in pairs {
            if let error = applySingle(rawShortcut, action: action) {
                failures[action] = error
            }
        }
        return failures
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        activeShortcuts.removeAll()
    }

    /// Temporarily intercepts global `Escape` via Carbon `RegisterEventHotKey` while the
    /// capture overlay is visible, ensuring `Esc` cancels even if a full-screen app (e.g. Chrome)
    /// retains keyboard focus over our `.nonactivatingPanel`.
    func setEscapeInterceptEnabled(_ enabled: Bool) {
        if enabled {
            guard escapeHotKeyRef == nil else { return }
            var hotKeyID = EventHotKeyID()
            hotKeyID.signature = Self.signature
            hotKeyID.id = Self.escapeHotKeyID

            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(kVK_Escape),
                0,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                escapeHotKeyRef = ref
            }
        } else {
            guard let ref = escapeHotKeyRef else { return }
            UnregisterEventHotKey(ref)
            escapeHotKeyRef = nil
        }
    }

    private func applySingle(_ rawShortcut: String, action: HotkeyAction) -> String? {
        let shortcut = rawShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        if shortcut.isEmpty {
            unregister(action)
            return nil
        }
        if activeShortcuts[action] == shortcut, hotKeyRefs[action] != nil {
            return nil
        }
        guard let parsed = Self.parseShortcut(shortcut) else {
            return "Invalid shortcut"
        }

        let previousShortcut = activeShortcuts[action]
        unregister(action)

        if registerParsed(parsed, action: action) {
            activeShortcuts[action] = shortcut
            return nil
        }

        // Restore the previous working binding so a failed edit never leaves the user with no shortcut.
        if let previousShortcut, let prevParsed = Self.parseShortcut(previousShortcut),
           registerParsed(prevParsed, action: action) {
            activeShortcuts[action] = previousShortcut
        }
        return "Taken by another app"
    }

    private func unregister(_ action: HotkeyAction) {
        if let ref = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }
        activeShortcuts.removeValue(forKey: action)
    }

    @discardableResult
    private func registerParsed(
        _ parsed: (keyCode: UInt32, modifiers: UInt32),
        action: HotkeyAction
    ) -> Bool {
        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = Self.signature
        hotKeyID.id = action.rawValue

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            parsed.keyCode,
            parsed.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[action] = ref
            return true
        }
        return false
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, eventRef, _ in
            guard let eventRef else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else {
                return OSStatus(eventNotHandledErr)
            }
            if hotKeyID.id == HotkeyManager.escapeHotKeyID {
                Task { @MainActor in
                    HotkeyManager.sharedInstance?.onEscapePressed?()
                }
                return noErr
            }
            guard let action = HotkeyAction(rawValue: hotKeyID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in
                HotkeyManager.sharedInstance?.onTrigger?(action)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }

    nonisolated static func parseShortcut(_ shortcut: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        let trimmed = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let keyToken = parts.last else { return nil }

        var modifiers: UInt32 = 0
        for mod in parts.dropLast() {
            switch mod {
            case "cmd", "command", "commandorcontrol", "meta", "super":
                modifiers |= UInt32(cmdKey)
            case "shift":
                modifiers |= UInt32(shiftKey)
            case "alt", "option", "opt":
                modifiers |= UInt32(optionKey)
            case "ctrl", "control":
                modifiers |= UInt32(controlKey)
            default:
                break
            }
        }

        guard let keyCode = keyCodeMap[keyToken] else { return nil }
        return (keyCode, modifiers)
    }

    private nonisolated static let keyCodeMap: [String: UInt32] = [
        "a": UInt32(kVK_ANSI_A), "b": UInt32(kVK_ANSI_B), "c": UInt32(kVK_ANSI_C),
        "d": UInt32(kVK_ANSI_D), "e": UInt32(kVK_ANSI_E), "f": UInt32(kVK_ANSI_F),
        "g": UInt32(kVK_ANSI_G), "h": UInt32(kVK_ANSI_H), "i": UInt32(kVK_ANSI_I),
        "j": UInt32(kVK_ANSI_J), "k": UInt32(kVK_ANSI_K), "l": UInt32(kVK_ANSI_L),
        "m": UInt32(kVK_ANSI_M), "n": UInt32(kVK_ANSI_N), "o": UInt32(kVK_ANSI_O),
        "p": UInt32(kVK_ANSI_P), "q": UInt32(kVK_ANSI_Q), "r": UInt32(kVK_ANSI_R),
        "s": UInt32(kVK_ANSI_S), "t": UInt32(kVK_ANSI_T), "u": UInt32(kVK_ANSI_U),
        "v": UInt32(kVK_ANSI_V), "w": UInt32(kVK_ANSI_W), "x": UInt32(kVK_ANSI_X),
        "y": UInt32(kVK_ANSI_Y), "z": UInt32(kVK_ANSI_Z),
        "0": UInt32(kVK_ANSI_0), "1": UInt32(kVK_ANSI_1), "2": UInt32(kVK_ANSI_2),
        "3": UInt32(kVK_ANSI_3), "4": UInt32(kVK_ANSI_4), "5": UInt32(kVK_ANSI_5),
        "6": UInt32(kVK_ANSI_6), "7": UInt32(kVK_ANSI_7), "8": UInt32(kVK_ANSI_8),
        "9": UInt32(kVK_ANSI_9),
        "f1": UInt32(kVK_F1), "f2": UInt32(kVK_F2), "f3": UInt32(kVK_F3),
        "f4": UInt32(kVK_F4), "f5": UInt32(kVK_F5), "f6": UInt32(kVK_F6),
        "f7": UInt32(kVK_F7), "f8": UInt32(kVK_F8), "f9": UInt32(kVK_F9),
        "f10": UInt32(kVK_F10), "f11": UInt32(kVK_F11), "f12": UInt32(kVK_F12),
        "space": UInt32(kVK_Space), "escape": UInt32(kVK_Escape), "esc": UInt32(kVK_Escape),
    ]

    /// Converts a shortcut string (e.g. `"Shift+F1"`, `"Command+Shift+V"`) into AppKit `NSMenuItem` key equivalent & modifier mask.
    nonisolated static func menuKeyEquivalent(for shortcut: String) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        let trimmed = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let keyToken = parts.last else { return nil }

        var modifiers: NSEvent.ModifierFlags = []
        for mod in parts.dropLast() {
            switch mod {
            case "cmd", "command", "commandorcontrol", "meta", "super":
                modifiers.insert(.command)
            case "shift":
                modifiers.insert(.shift)
            case "alt", "option", "opt":
                modifiers.insert(.option)
            case "ctrl", "control":
                modifiers.insert(.control)
            default:
                break
            }
        }

        let key: String
        switch keyToken {
        case "f1": key = String(UnicodeScalar(NSF1FunctionKey)!)
        case "f2": key = String(UnicodeScalar(NSF2FunctionKey)!)
        case "f3": key = String(UnicodeScalar(NSF3FunctionKey)!)
        case "f4": key = String(UnicodeScalar(NSF4FunctionKey)!)
        case "f5": key = String(UnicodeScalar(NSF5FunctionKey)!)
        case "f6": key = String(UnicodeScalar(NSF6FunctionKey)!)
        case "f7": key = String(UnicodeScalar(NSF7FunctionKey)!)
        case "f8": key = String(UnicodeScalar(NSF8FunctionKey)!)
        case "f9": key = String(UnicodeScalar(NSF9FunctionKey)!)
        case "f10": key = String(UnicodeScalar(NSF10FunctionKey)!)
        case "f11": key = String(UnicodeScalar(NSF11FunctionKey)!)
        case "f12": key = String(UnicodeScalar(NSF12FunctionKey)!)
        case "space": key = " "
        default:
            guard keyToken.count == 1 else { return nil }
            key = keyToken
        }

        return (key, modifiers)
    }
}
