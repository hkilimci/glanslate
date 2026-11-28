import CoreGraphics
import CoreText
import Foundation
import GlanslateCore
import NaturalLanguage
import OSLog

/// Identifies languages with the NaturalLanguage framework.
public struct NaturalLanguageDetector: LanguageDetecting {
    public init() {}

    public func detectLanguage(of text: String) -> DetectedLanguage? {
        let sample = String(text.prefix(4_000))
        guard sample.contains(where: \.isLetter) else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).max(by: { $0.value < $1.value }),
              language != .undetermined else { return nil }
        return DetectedLanguage(language: Language(language.rawValue), confidence: probability)
    }
}

/// Recognizes the text in a capture: Vision OCR, optionally refined with
/// Accessibility text, grouped into paragraphs in reading order.
public struct TextRecognitionService: Sendable {
    private static let log = Logger(subsystem: "app.glanslate", category: "recognition")

    private let vision = VisionTextRecognizer()
    private let accessibility = AccessibilityTextReader()
    private let assembler = TextAssembler(detector: NaturalLanguageDetector())

    public init() {}

    /// Loads Vision's accurate OCR models with a generated image during app startup.
    public func warmUp(sourceHint: Language?) async {
        guard !Task.isCancelled, let image = Self.warmUpImage(sourceHint: sourceHint) else { return }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let geometry = CaptureGeometry(region: rect, pixelWidth: image.width, pixelHeight: image.height)
        let start = ContinuousClock.now
        do {
            _ = try await vision.recognizeLines(in: image, geometry: geometry, languages: sourceHint.map { [$0] } ?? [])
            Self.log.notice("Vision warm-up completed in \(start.duration(to: .now), privacy: .public)")
        } catch is CancellationError {
            return
        } catch {
            Self.log.info("Vision warm-up failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private static func warmUpImage(sourceHint: Language?) -> CGImage? {
        let width = 768
        let height = 112
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let font = CTFontCreateUIFontForLanguage(.system, 30, nil) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let sample = sourceHint.map { $0.localizedName(in: Locale(identifier: $0.code)) }
            ?? "The quick brown fox jumps over the lazy dog."
        let text = NSAttributedString(string: sample, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 16, y: 44)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()
    }

    /// - Parameters:
    ///   - quartzRect: The region in Quartz global space, used to query Accessibility. `nil` skips it.
    ///   - sourceHint: A user-chosen source language to steer OCR.
    public func recognize(
        image: CGImage,
        geometry: CaptureGeometry,
        region: ScreenRegion,
        quartzRect: CGRect?,
        sourceHint: Language?
    ) async throws -> RecognizedText {
        async let ocrLines = vision.recognizeLines(in: image, geometry: geometry, languages: sourceHint.map { [$0] } ?? [])
        async let axFragments = accessibilityFragments(in: quartzRect)

        let lines = try await ocrLines
        let fragments = await axFragments
        try Task.checkCancellation()

        // Accessibility reports Quartz global frames; OCR lines are display-local.
        let origin = quartzRect.map { CGPoint(x: $0.minX - region.rect.minX, y: $0.minY - region.rect.minY) } ?? .zero
        let local = fragments.map {
            AccessibleTextFragment(text: $0.text, frame: $0.quartzFrame.offsetBy(dx: -origin.x, dy: -origin.y))
        }
        return assembler.assemble(region: region, ocrLines: lines, accessibilityFragments: local)
    }

    private func accessibilityFragments(in quartzRect: CGRect?) async -> [(text: String, quartzFrame: CGRect)] {
        guard let quartzRect else { return [] }
        return await accessibility.fragments(in: quartzRect)
    }
}
