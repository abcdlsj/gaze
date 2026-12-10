import AppKit
import CoreGraphics
import Foundation

enum AnnotationTool: String, CaseIterable, Sendable {
    case select
    case rect
    case ellipse
    case arrow
    case line
    case pen
    case text
    case blur
    case counter

    static let drawingTools: [AnnotationTool] = [
        .rect, .ellipse, .arrow, .line, .pen, .text, .blur, .counter,
    ]

    var label: String {
        switch self {
        case .select: return "Select"
        case .rect: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .arrow: return "Arrow"
        case .line: return "Line"
        case .pen: return "Pen / Highlighter"
        case .text: return "Text"
        case .blur: return "Mosaic / Blur"
        case .counter: return "Step Counter"
        }
    }

    var shortcut: String {
        switch self {
        case .select: return "V"
        case .rect: return "S"
        case .ellipse: return "O"
        case .arrow: return "A"
        case .line: return "L"
        case .pen: return "P"
        case .text: return "T"
        case .blur: return "B"
        case .counter: return "N"
        }
    }

    var icon: KubaiIconName {
        switch self {
        case .select: return .select
        case .rect: return .rect
        case .ellipse: return .ellipse
        case .arrow: return .arrow
        case .line: return .line
        case .pen: return .pen
        case .text: return .text
        case .blur: return .blur
        case .counter: return .counter
        }
    }
}

enum BlurStyle: String, CaseIterable, Codable, Sendable {
    case mosaic
    case gaussian
    case blackout

    var label: String {
        switch self {
        case .mosaic: return "Mosaic"
        case .gaussian: return "Blur"
        case .blackout: return "Blackout"
        }
    }
}

enum PenStyle: String, CaseIterable, Codable, Sendable {
    case pen
    case highlighter

    var label: String {
        switch self {
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        }
    }
}

struct AnnotationColor: Equatable, Sendable {
    let hex: String
    let name: String

    var nsColor: NSColor { NSColor(hex: hex) ?? .systemRed }

    static let palette: [AnnotationColor] = [
        AnnotationColor(hex: "#EF4444", name: "Red"),
        AnnotationColor(hex: "#F97316", name: "Orange"),
        AnnotationColor(hex: "#FACC15", name: "Yellow"),
        AnnotationColor(hex: "#22C55E", name: "Green"),
        AnnotationColor(hex: "#007AFF", name: "Blue"),
        AnnotationColor(hex: "#A855F7", name: "Purple"),
        AnnotationColor(hex: "#18181B", name: "Ink"),
        AnnotationColor(hex: "#FFFFFF", name: "White"),
    ]
}

/// All annotation coordinates live in **capture-crop local point space** (origin at selection top-left, Y-down).
struct Annotation: Identifiable, Equatable, Sendable {
    let id: UUID
    var kind: AnnotationTool
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint]
    var text: String
    var colorHex: String
    var strokeWidth: CGFloat
    var filled: Bool
    var penStyle: PenStyle
    var blurStyle: BlurStyle
    var blurStrength: CGFloat
    var fontSize: CGFloat
    var stepNumber: Int

    init(
        id: UUID = UUID(),
        kind: AnnotationTool,
        start: CGPoint,
        end: CGPoint? = nil,
        points: [CGPoint] = [],
        text: String = "",
        colorHex: String = "#EF4444",
        strokeWidth: CGFloat = 3,
        filled: Bool = false,
        penStyle: PenStyle = .pen,
        blurStyle: BlurStyle = .mosaic,
        blurStrength: CGFloat = 12,
        fontSize: CGFloat = 16,
        stepNumber: Int = 1
    ) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end ?? start
        self.points = points
        self.text = text
        self.colorHex = colorHex
        self.strokeWidth = strokeWidth
        self.filled = filled
        self.penStyle = penStyle
        self.blurStyle = blurStyle
        self.blurStrength = blurStrength
        self.fontSize = fontSize
        self.stepNumber = stepNumber
    }

    var boundingBox: CGRect {
        switch kind {
        case .rect, .ellipse, .blur:
            return CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
        case .arrow, .line:
            return CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: max(1, abs(end.x - start.x)),
                height: max(1, abs(end.y - start.y))
            )
        case .pen:
            guard let first = points.first else {
                return CGRect(origin: start, size: .zero)
            }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
        case .counter:
            let radius: CGFloat = 14
            return CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
        case .text:
            let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            let display = text.isEmpty ? "Text" : text
            let size = (display as NSString).size(withAttributes: [.font: font])
            return CGRect(x: start.x - 4, y: start.y - 2, width: max(40, size.width + 12), height: max(fontSize + 8, size.height + 6))
        case .select:
            return .zero
        }
    }

    func hitTest(point: CGPoint, tolerance: CGFloat = 8) -> Bool {
        switch kind {
        case .rect, .ellipse, .blur:
            let rect = boundingBox
            if filled || kind == .blur {
                return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
            let inner = rect.insetBy(dx: tolerance, dy: tolerance)
            if inner.width <= 0 || inner.height <= 0 {
                return outer.contains(point)
            }
            return outer.contains(point) && !inner.contains(point)
        case .arrow, .line:
            return Self.distanceFromPoint(point, toSegment: start, end) <= max(tolerance, strokeWidth + 5)
        case .pen:
            guard points.count >= 2 else {
                return hypot(point.x - start.x, point.y - start.y) <= tolerance
            }
            let threshold = max(tolerance, (penStyle == .highlighter ? strokeWidth * 3 : strokeWidth) + 5)
            for idx in 0..<(points.count - 1) {
                if Self.distanceFromPoint(point, toSegment: points[idx], points[idx + 1]) <= threshold {
                    return true
                }
            }
            return false
        case .counter:
            return hypot(point.x - start.x, point.y - start.y) <= 16
        case .text:
            return boundingBox.insetBy(dx: -4, dy: -4).contains(point)
        case .select:
            return false
        }
    }

    mutating func translate(dx: CGFloat, dy: CGFloat) {
        start.x += dx
        start.y += dy
        end.x += dx
        end.y += dy
        for idx in points.indices {
            points[idx].x += dx
            points[idx].y += dy
        }
    }

    static func distanceFromPoint(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        if lenSq == 0 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq))
        let projX = a.x + t * abx
        let projY = a.y + t * aby
        return hypot(p.x - projX, p.y - projY)
    }
}
