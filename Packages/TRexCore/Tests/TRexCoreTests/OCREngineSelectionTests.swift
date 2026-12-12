import XCTest

@testable import TRexCore

final class OCREngineSelectionTests: XCTestCase {
    func testAppleVisionIsTheDefault() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: false),
            .appleVision
        )
        // The default Tesseract language list is pre-populated but irrelevant while the
        // toggle is off.
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: true, llm: false),
            .appleVision
        )
    }

    func testTesseractOwnsEveryCaptureWhileEnabled() {
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: true, llm: false),
            .tesseract
        )
    }

    func testTesseractWithoutLanguagesLeavesRecognitionToVision() {
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: false, llm: false),
            .appleVision
        )
    }

    func testLLMOcrReplacesTheOtherEngines() {
        XCTAssertEqual(
            engine(tesseract: false, tesseractLanguages: false, llm: true),
            .llm
        )
        XCTAssertEqual(
            engine(tesseract: true, tesseractLanguages: true, llm: true),
            .llm
        )
    }

    func testLLMFallbackUsesVisionLanguagesEvenWithTesseractConfigured() {
        let selected = engine(tesseract: true, tesseractLanguages: true, llm: true)
        XCTAssertEqual(selected.languages(
            tesseractLanguages: ["eng"], automaticLanguageDetection: true, recognitionLanguageCode: "fr-FR"
        ), [])
        XCTAssertEqual(selected.languages(
            tesseractLanguages: ["eng"], automaticLanguageDetection: false, recognitionLanguageCode: "fr-FR"
        ), ["fr-FR"])
    }

    func testTesseractUsesItsConfiguredLanguagesWithAutomaticDetection() {
        let selected = engine(tesseract: true, tesseractLanguages: true, llm: false)
        XCTAssertEqual(selected.languages(
            tesseractLanguages: ["eng"], automaticLanguageDetection: true, recognitionLanguageCode: "fr-FR"
        ), ["en-US"])
    }

    private func engine(
        tesseract: Bool,
        tesseractLanguages: Bool,
        llm: Bool
    ) -> ActiveOCREngine {
        TRex.activeOCREngine(
            tesseractEnabled: tesseract,
            tesseractLanguagesConfigured: tesseractLanguages,
            llmOCRConfigured: llm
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
