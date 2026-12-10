import CoreGraphics
import Foundation
@preconcurrency import Vision

enum OCRError: LocalizedError {
    case noTextFound
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noTextFound:
            return "No recognizable text found in the selected region."
        case .recognitionFailed(let detail):
            return "Text recognition failed: \(detail)"
        }
    }
}

/// Offline native OCR powered by Apple Vision (`VNRecognizeTextRequest`).
/// Supports Simplified/Traditional Chinese and English with automatic line joining.
enum OCREngine {
    static func recognizeText(in image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                throw OCRError.recognitionFailed(error.localizedDescription)
            }

            let observations = request.results ?? []
            let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            guard !lines.isEmpty else {
                throw OCRError.noTextFound
            }
            return lines.joined(separator: "\n")
        }.value
    }
}
