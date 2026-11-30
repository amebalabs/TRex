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

    /// Automatic language detection is handled by Vision and is checked before the LLM
    /// engine, so it keeps LLM OCR out of the pipeline. Mirrors `recognizeImage`.
    func testAutomaticDetectionBypassesLLMOcr() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: true, automatic: true),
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
}
