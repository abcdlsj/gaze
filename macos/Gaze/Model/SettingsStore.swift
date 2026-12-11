import AppKit
import Combine
import Foundation

enum SaveFormat: String, Codable, CaseIterable, Sendable {
    case png
    case auto

    var displayName: String {
        switch self {
        case .png: return "PNG (Lossless)"
        case .auto: return "Auto (PNG / JPEG)"
        }
    }
}

struct HotkeyConfig: Codable, Equatable, Sendable {
    var captureArea: String = "F1"
    var captureFullscreen: String = ""
    var captureWindow: String = ""
    var captureScrolling: String = "Shift+F1"
    var captureOCR: String = ""
    var openClipboard: String = "Command+Shift+V"

    enum CodingKeys: String, CodingKey {
        case captureArea = "capture_area"
        case captureFullscreen = "capture_fullscreen"
        case captureWindow = "capture_window"
        case captureScrolling = "capture_scrolling"
        case captureOCR = "capture_ocr"
        case openClipboard = "open_clipboard"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        captureArea = (try? c.decode(String.self, forKey: .captureArea)) ?? "F1"
        captureFullscreen = (try? c.decode(String.self, forKey: .captureFullscreen)) ?? ""
        captureWindow = (try? c.decode(String.self, forKey: .captureWindow)) ?? ""
        captureScrolling = (try? c.decode(String.self, forKey: .captureScrolling)) ?? "Shift+F1"
        captureOCR = (try? c.decode(String.self, forKey: .captureOCR)) ?? ""
        openClipboard = (try? c.decode(String.self, forKey: .openClipboard)) ?? "Command+Shift+V"
    }
}

struct EditorDefaults: Codable, Equatable, Sendable {
    var defaultColorHex: String = "#EF4444"
    var strokeWidth: CGFloat = 3
    var fontSize: CGFloat = 16
    var filled: Bool = false
    var penStyle: PenStyle = .pen
    var blurStyle: BlurStyle = .mosaic
    var blurStrength: CGFloat = 12
    var copyClosesOverlay: Bool = true
    var saveClosesOverlay: Bool = true

    enum CodingKeys: String, CodingKey {
        case defaultColorHex = "default_color"
        case strokeWidth = "stroke_width"
        case fontSize = "font_size"
        case filled
        case penStyle = "pen_style"
        case blurStyle = "blur_style"
        case blurStrength = "blur_strength"
        case copyClosesOverlay = "copy_closes_editor"
        case saveClosesOverlay = "save_closes_editor"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultColorHex = (try? c.decode(String.self, forKey: .defaultColorHex)) ?? "#EF4444"
        strokeWidth = (try? c.decode(CGFloat.self, forKey: .strokeWidth)) ?? 3
        fontSize = (try? c.decode(CGFloat.self, forKey: .fontSize)) ?? 16
        filled = (try? c.decode(Bool.self, forKey: .filled)) ?? false
        penStyle = (try? c.decode(PenStyle.self, forKey: .penStyle)) ?? .pen
        blurStyle = (try? c.decode(BlurStyle.self, forKey: .blurStyle)) ?? .mosaic
        blurStrength = (try? c.decode(CGFloat.self, forKey: .blurStrength)) ?? 12
        copyClosesOverlay = (try? c.decode(Bool.self, forKey: .copyClosesOverlay)) ?? true
        saveClosesOverlay = (try? c.decode(Bool.self, forKey: .saveClosesOverlay)) ?? true
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var screenshotsFolder: String
    var saveFormat: SaveFormat = .png
    var resizeRetina1x: Bool = false
    var copyAfterSave: Bool = false
    var playSound: Bool = false
    var showMagnifier: Bool = true
    var launchAtLogin: Bool = false
    var scrollingMaxHeight: Int = 15_000
    var scrollingSpeed: Double = 0.65
    var hotkeys: HotkeyConfig = HotkeyConfig()
    var editor: EditorDefaults = EditorDefaults()

    enum CodingKeys: String, CodingKey {
        case screenshotsFolder = "screenshots_folder"
        case saveFormat = "save_format"
        case resizeRetina1x = "resize_retina_1x"
        case copyAfterSave = "copy_after_save"
        case playSound = "play_sound"
        case showMagnifier = "show_magnifier"
        case launchAtLogin = "launch_at_login"
        case scrollingMaxHeight = "scrolling_max_height"
        case scrollingSpeed = "scrolling_speed"
        case hotkeys
        case editor
    }

    init(screenshotsFolder: String = AppSettings.defaultScreenshotsFolder) {
        self.screenshotsFolder = screenshotsFolder
    }

    static var defaultScreenshotsFolder: String {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        return (desktop?.appendingPathComponent("Gaze").path)
            ?? (NSHomeDirectory() + "/Desktop/Gaze")
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screenshotsFolder = (try? c.decode(String.self, forKey: .screenshotsFolder))
            ?? AppSettings.defaultScreenshotsFolder
        saveFormat = (try? c.decode(SaveFormat.self, forKey: .saveFormat)) ?? .png
        resizeRetina1x = (try? c.decode(Bool.self, forKey: .resizeRetina1x)) ?? false
        copyAfterSave = (try? c.decode(Bool.self, forKey: .copyAfterSave)) ?? false
        playSound = (try? c.decode(Bool.self, forKey: .playSound)) ?? false
        showMagnifier = (try? c.decode(Bool.self, forKey: .showMagnifier)) ?? true
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? false
        let rawMaxHeight = (try? c.decode(Int.self, forKey: .scrollingMaxHeight)) ?? 15_000
        scrollingMaxHeight = max(2_000, min(50_000, rawMaxHeight))
        let rawSpeed = (try? c.decode(Double.self, forKey: .scrollingSpeed)) ?? 0.65
        scrollingSpeed = max(0.0, min(1.0, rawSpeed))
        hotkeys = (try? c.decode(HotkeyConfig.self, forKey: .hotkeys)) ?? HotkeyConfig()
        editor = (try? c.decode(EditorDefaults.self, forKey: .editor)) ?? EditorDefaults()
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            guard !isLoading else { return }
            save()
            onSettingsChanged?(settings)
        }
    }
    @Published var hotkeyErrors: [HotkeyAction: String] = [:]

    var onSettingsChanged: ((AppSettings) -> Void)?
    private let fileURL: URL
    private var isLoading = false

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? SettingsStore.defaultFileURL
        self.settings = Self.load(from: self.fileURL)
    }

    static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("dev.abcdlsj.gaze", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private static func load(from url: URL) -> AppSettings {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(settings) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func ensureScreenshotsDirectory() -> URL {
        let url = URL(fileURLWithPath: settings.screenshotsFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    var hexString: String {
        guard let srgb = usingColorSpace(.sRGB) else { return "#EF4444" }
        let r = Int(round(srgb.redComponent * 255))
        let g = Int(round(srgb.greenComponent * 255))
        let b = Int(round(srgb.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
