import AppKit
import Vision
import XCTest

@testable import TRexCore

/// Regression tests for OCR failure recovery (issue #92: Vision text recognition can
/// fail or stall on macOS 27 with E5RT Neural Engine errors).
final class VisionFailureRecoveryTests: XCTestCase {

    /// Create a test image with rendered text
    private func createTestImage(text: String) -> CGImage {
        let size = NSSize(width: 400, height: 100)
        let image = NSImage(size: size)
        image.lockFocus()

        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: NSColor.black,
        ]
        (text as NSString).draw(at: NSPoint(x: 20, y: 35), withAttributes: attributes)

        image.unlockFocus()

        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }

    // MARK: - Fallback engine selection

    func testFallbackPrefersLLMWhenConfigured() {
        XCTAssertEqual(
            TRex.visionFallbackEngineIdentifier(excluding: nil, llmOCRConfigured: true, tesseractConfigured: true),
            "llm"
        )
    }

    func testFallbackUsesTesseractWhenLLMNotConfigured() {
        XCTAssertEqual(
            TRex.visionFallbackEngineIdentifier(excluding: nil, llmOCRConfigured: false, tesseractConfigured: true),
            "tesseract"
        )
    }

    func testFallbackSkipsEngineThatAlreadyFailed() {
        XCTAssertEqual(
            TRex.visionFallbackEngineIdentifier(excluding: "llm", llmOCRConfigured: true, tesseractConfigured: true),
            "tesseract"
        )
        XCTAssertNil(
            TRex.visionFallbackEngineIdentifier(excluding: "llm", llmOCRConfigured: true, tesseractConfigured: false)
        )
        XCTAssertNil(
            TRex.visionFallbackEngineIdentifier(excluding: "tesseract", llmOCRConfigured: false, tesseractConfigured: true)
        )
    }

    func testFallbackReturnsNilWhenNothingConfigured() {
        XCTAssertNil(
            TRex.visionFallbackEngineIdentifier(excluding: nil, llmOCRConfigured: false, tesseractConfigured: false)
        )
    }

    // MARK: - Fallback engine execution (injected test doubles)

    @MainActor
    func testRunFallbackOCRReturnsResultFromInjectedEngine() async {
        let engine = FixedResultOCREngine(text: "Hello from fallback")
        let image = createTestImage(text: "irrelevant")

        let result = await TRex.shared.runFallbackOCR(engine: engine, cgImage: image, languages: ["en-US"])

        XCTAssertEqual(result?.text, "Hello from fallback")
        XCTAssertNotNil(result?.sourceImage, "Fallback result must retain the source image for table detection")
    }

    @MainActor
    func testRunFallbackOCRReturnsNilWhenEngineThrows() async {
        let engine = FailingOCREngine()
        let image = createTestImage(text: "irrelevant")

        let result = await TRex.shared.runFallbackOCR(engine: engine, cgImage: image, languages: ["en-US"])

        XCTAssertNil(result)
    }

    @MainActor
    func testRunFallbackOCRReturnsNilWhenEngineFindsNoText() async {
        let engine = FixedResultOCREngine(text: "   \n  ")
        let image = createTestImage(text: "irrelevant")

        let result = await TRex.shared.runFallbackOCR(engine: engine, cgImage: image, languages: ["en-US"])

        XCTAssertNil(result)
    }

    // MARK: - Vision recognition levels

    /// Both the primary (.accurate) and the retry (.fast) recognition levels must work,
    /// since .fast is the recovery path when .accurate fails at the Neural Engine layer.
    func testVisionRecognizesTextAtBothRecognitionLevels() async throws {
        let engine = VisionOCREngine()
        let image = createTestImage(text: "Hello World")

        let accurate = try await engine.recognizeText(in: image, languages: ["en-US"], recognitionLevel: .accurate)
        XCTAssertTrue(accurate.text.contains("Hello"), "Accurate level should recognize text, got: \(accurate.text)")
        // The silent fast-level retry must not mask an accurate-level failure.
        XCTAssertEqual(accurate.recognitionLevel, "accurate")

        let fast = try await engine.recognizeText(in: image, languages: ["en-US"], recognitionLevel: .fast)
        XCTAssertTrue(fast.text.contains("Hello"), "Fast level should recognize text, got: \(fast.text)")
    }

    // MARK: - Repeated recognition (issue #92 failure mode)

    /// Issue #92: on macOS 27 the legacy VNRecognizeTextRequest revision-3 path fails on
    /// every request after the first in a process (E5RT error code 13) until restart.
    /// The engine routes through the modern RecognizeTextRequest API on macOS 15+, which
    /// is immune. Run several sequential recognitions to catch the
    /// first-succeeds-then-fails regression directly.
    func testRepeatedSequentialRecognitionsSucceed() async throws {
        let engine = VisionOCREngine()

        for attempt in 1...6 {
            let image = createTestImage(text: "Attempt \(attempt)")
            let result = try await engine.recognizeText(in: image, languages: ["en-US"], recognitionLevel: .accurate)
            XCTAssertTrue(
                result.text.contains("Attempt"),
                "Recognition \(attempt) of 6 failed or returned wrong text: \(result.text)"
            )
            // The silent fast-level retry must not mask the accurate-level
            // first-succeeds-then-fails regression this test exists to catch.
            XCTAssertEqual(result.recognitionLevel, "accurate", "Recognition \(attempt) fell back to fast")
        }
    }

    /// Issue #92 reporter needs Cyrillic, which VNRecognizeTextRequestRevision2 (the only
    /// working legacy revision on macOS 27) does not support. The modern API must handle it.
    func testRecognizesCyrillicText() async throws {
        let engine = VisionOCREngine()
        let image = createTestImage(text: "Привет мир")

        let result = try await engine.recognizeText(in: image, languages: ["ru-RU"], recognitionLevel: .accurate)

        XCTAssertTrue(result.text.contains("Привет"), "Cyrillic text should be recognized, got: \(result.text)")
    }

    // MARK: - Timeout budgets (issue #115)

    /// Issue #115: the primary OCR attempt was capped at 5s while Vision bounds its own
    /// attempt at 10s. A slow-but-successful accurate request was therefore abandoned at
    /// 5s and immediately re-run from scratch, turning a ~6s capture into 10-15s.
    func testVisionAttemptUsesItsOwnLongerBudget() {
        XCTAssertEqual(
            TRex.ocrAttemptBudget(
                forEngineIdentifier: "vision",
                visionTimeout: 10,
                llmTimeout: 30,
                tesseractTimeout: 30,
                defaultTimeout: 5
            ),
            10
        )
        XCTAssertEqual(
            TRex.ocrAttemptBudget(
                forEngineIdentifier: "unknown-engine",
                visionTimeout: 10,
                llmTimeout: 30,
                tesseractTimeout: 30,
                defaultTimeout: 5
            ),
            5
        )
    }

    /// A remote LLM vision request cannot answer inside the on-device budget, so capping it
    /// at 5s sends every cloud capture to Apple Vision instead of the selected model.
    func testLLMAttemptUsesTheRemoteBudget() {
        XCTAssertEqual(
            TRex.ocrAttemptBudget(
                forEngineIdentifier: "llm",
                visionTimeout: 10,
                llmTimeout: 30,
                tesseractTimeout: 30,
                defaultTimeout: 5
            ),
            30
        )
    }

    /// Tesseract is slower than Vision and is the only engine for its languages; a 5s cap
    /// would abandon it and hand the capture to Vision with the wrong language.
    func testTesseractAttemptUsesTheLongerOnDeviceBudget() {
        XCTAssertEqual(
            TRex.ocrAttemptBudget(
                forEngineIdentifier: "tesseract",
                visionTimeout: 10,
                llmTimeout: 30,
                tesseractTimeout: 30,
                defaultTimeout: 5
            ),
            30
        )
    }

    /// An empty fast-level result after a stall means the fast model could not read the
    /// script, not that the image is blank, so the accurate model gets one more attempt.
    func testFastLevelRecoveryEscalatesWhenItFindsNoText() {
        XCTAssertTrue(
            TRex.shouldEscalateToAccurate(after: .fast, recognizedText: "  \n ")
        )
        XCTAssertFalse(
            TRex.shouldEscalateToAccurate(after: .fast, recognizedText: "Hello")
        )
        // The accurate level is already the best available attempt.
        XCTAssertFalse(
            TRex.shouldEscalateToAccurate(after: .accurate, recognizedText: "")
        )
    }

    /// A timed-out accurate Vision request must not be repeated: the retry starts at the
    /// fast level, so the user waits for one Vision attempt instead of two.
    func testTimeoutRecoveryStartsAtFastLevelAfterVisionStalls() {
        XCTAssertEqual(
            TRex.recoveryLevel(afterTimingOutEngineIdentifier: "vision", automaticallyDetectsLanguage: false),
            .fast
        )
        XCTAssertEqual(
            TRex.recoveryLevel(afterTimingOutEngineIdentifier: "tesseract", automaticallyDetectsLanguage: false),
            .accurate
        )
    }

    /// `LLMOCREngine` falls back to Vision internally, so an expired LLM budget may already
    /// have spent a full accurate attempt; recovery must not repeat it when the language
    /// is known.
    func testTimeoutRecoveryStartsAtFastLevelAfterLLMStalls() {
        XCTAssertEqual(
            TRex.recoveryLevel(afterTimingOutEngineIdentifier: "llm", automaticallyDetectsLanguage: false),
            .fast
        )
        XCTAssertEqual(
            TRex.recoveryLevel(afterTimingOutEngineIdentifier: "llm", automaticallyDetectsLanguage: true),
            .accurate
        )
    }

    /// When the input language is unknown the fast model cannot be trusted (issues
    /// #106/#111), so recovery must stay on the accurate model.
    func testTimeoutRecoveryKeepsAccurateWhenLanguageIsUnknown() {
        XCTAssertEqual(
            TRex.recoveryLevel(afterTimingOutEngineIdentifier: "vision", automaticallyDetectsLanguage: true),
            .accurate
        )
    }

    // MARK: - Model warm-up (issue #115)

    /// Vision compiles its recognition model lazily, so the warm-up sample must be
    /// recognizable (a blank image does not trigger the compile).
    func testWarmUpImageIsNonEmptyAndContainsForegroundPixels() throws {
        let image = try XCTUnwrap(TRex.modelWarmUpImage())
        XCTAssertEqual(image.width, 320)
        XCTAssertEqual(image.height, 96)

        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        let data = try XCTUnwrap(context.data)
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * image.height)
        var darkPixels = 0
        for index in stride(from: 0, to: context.bytesPerRow * image.height, by: 4) where bytes[index] < 128 {
            darkPixels += 1
        }
        XCTAssertGreaterThan(darkPixels, 100, "Warm-up image has no text pixels to recognize")
    }

    /// The warm-up is skipped in a CLI process, which never captures, and while another
    /// warm-up is in flight, where a second accurate request would only contend for the
    /// same model.
    func testWarmUpStartsOnlyOutsideTheCLIAndOnlyOnce() {
        XCTAssertTrue(TRex.shouldStartWarmUp(isCLI: false, isWarming: false))
        XCTAssertFalse(TRex.shouldStartWarmUp(isCLI: false, isWarming: true))
        XCTAssertFalse(TRex.shouldStartWarmUp(isCLI: true, isWarming: false))
        XCTAssertFalse(TRex.shouldStartWarmUp(isCLI: true, isWarming: true))
    }

    // MARK: - Capture state recovery

    /// A failed capture must never leave the in-progress flag set, otherwise every
    /// subsequent menu action is silently ignored until the app restarts.
    @MainActor
    func testFailedCaptureResetsInProgressState() async {
        await TRex.shared.capture(.captureFromFile, imagePath: "/nonexistent/path/\(UUID().uuidString).png")

        XCTAssertFalse(TRex.shared.isCaptureInProgress, "Failed capture left isCaptureInProgress set")
        XCTAssertTrue(TRex.shared.beginCaptureTransaction(), "A new capture must be possible after a failed one")
        TRex.shared.endCaptureTransaction()
    }
}

// MARK: - Test doubles

private struct FixedResultOCREngine: OCREngine {
    let text: String
    let name = "Fixed Result"
    let identifier = "test-fixed"
    let priority = 0

    func supportsLanguage(_ language: String) -> Bool { true }

    func recognizeText(
        in image: CGImage,
        languages: [String],
        recognitionLevel: VNRequestTextRecognitionLevel
    ) async throws -> OCRResult {
        OCRResult(text: text, confidence: 1.0, recognizedLanguages: languages, engineName: name)
    }

    func recognizeText(
        in image: CGImage,
        recognitionLevel: VNRequestTextRecognitionLevel
    ) async throws -> OCRResult {
        try await recognizeText(in: image, languages: [], recognitionLevel: recognitionLevel)
    }
}

private struct FailingOCREngine: OCREngine {
    struct SimulatedError: Error {}

    let name = "Always Failing"
    let identifier = "test-failing"
    let priority = 0

    func supportsLanguage(_ language: String) -> Bool { true }

    func recognizeText(
        in image: CGImage,
        languages: [String],
        recognitionLevel: VNRequestTextRecognitionLevel
    ) async throws -> OCRResult {
        throw SimulatedError()
    }

    func recognizeText(
        in image: CGImage,
        recognitionLevel: VNRequestTextRecognitionLevel
    ) async throws -> OCRResult {
        throw SimulatedError()
    }
}
