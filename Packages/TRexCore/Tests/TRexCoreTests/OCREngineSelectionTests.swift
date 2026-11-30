import XCTest

@testable import TRexCore

/// The active OCR engine is implied by the Tesseract and LLM toggles rather than picked
/// directly, so Settings displays the mirrored routing decision. These tests pin that
/// mirror to `recognizeImage`.
final class OCREngineSelectionTests: XCTestCase {
    func testAppleVisionIsTheDefault() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: false, automatic: false),
            .appleVision
        )
        // The default Tesseract language list is pre-populated but irrelevant while the
        // toggle is off.
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: true, llm: false, automatic: false),
            .appleVision
        )
    }

    func testTesseractOwnsEveryCaptureWhileEnabled() {
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: true, llm: false, automatic: false),
            .tesseract
        )
        // Automatic detection does not take the capture back from Tesseract.
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: true, llm: false, automatic: true),
            .tesseract
        )
    }

    func testTesseractWithoutLanguagesLeavesRecognitionToVision() {
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: false, llm: false, automatic: false),
            .appleVision
        )
    }

    func testLLMOcrReplacesTheOtherEngines() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: true, automatic: false),
            .llm
        )
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: true, llm: true, automatic: false),
            .llm
        )
    }

    /// LLM OCR recognizes every language itself, so automatic language detection (a
    /// Vision feature) must not take the capture away from it.
    func testLLMOcrTakesPrecedenceOverAutomaticDetection() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: true, automatic: true),
            .llm
        )
    }

    /// Without LLM OCR, automatic detection keeps selecting Vision.
    func testAutomaticDetectionWithoutLLMOcrUsesVision() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: false, automatic: true),
            .appleVision
        )
    }

    private func engine(
        tesseract: Bool,
        tesseractLanguages: Bool,
        llm: Bool,
        automatic: Bool
    ) -> ActiveOCREngine {
        TRex.activeOCREngine(
            tesseractEnabled: tesseract,
            tesseractLanguagesConfigured: tesseractLanguages,
            llmOCRConfigured: llm,
            automaticLanguageDetection: automatic
        )
    }

    /// "Fall back to built-in OCR" has to reach the router, otherwise the General row and
    /// the LLM settings both promise an engine that Vision silently replaces on failure.
    func testLLMFailureFallsBackOnlyWhenTheSettingIsOn() {
        XCTAssertTrue(
            TRex.shouldFallBackToVision(afterEngineIdentifier: "llm", llmFallbackToBuiltIn: true)
        )
        XCTAssertFalse(
            TRex.shouldFallBackToVision(afterEngineIdentifier: "llm", llmFallbackToBuiltIn: false)
        )
        // The setting only describes LLM OCR; every other engine keeps its Vision fallback.
        XCTAssertTrue(
            TRex.shouldFallBackToVision(afterEngineIdentifier: "tesseract", llmFallbackToBuiltIn: false)
        )
        XCTAssertTrue(
            TRex.shouldFallBackToVision(afterEngineIdentifier: "vision", llmFallbackToBuiltIn: false)
        )
    }
}
