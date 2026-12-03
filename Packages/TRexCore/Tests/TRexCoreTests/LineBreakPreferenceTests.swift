import AppKit
import XCTest

@testable import TRexCore

/// Regression tests for issue #119: "Ignore Line Breaks" was applied only on the direct
/// Vision path. Every engine routed through `performOCR` (Tesseract, LLM OCR, and the
/// Vision fallback that `LLMOCREngine` runs internally when the Mac is offline) delivered
/// text with the original line structure intact.
final class LineBreakPreferenceTests: XCTestCase {
    // MARK: - Unit: the preference itself

    func testPreferenceOffKeepsLineBreaks() {
        let original = OCRResult(text: "Hello\nWorld", confidence: 0.9, recognizedLanguages: ["en-US"], engineName: "Stub", recognitionLevel: "accurate")

        let result = TRex.applyingLineBreakPreference(to: original, ignoreLineBreaks: false)

        XCTAssertEqual(result.text, "Hello\nWorld")
    }

    func testPreferenceOnReplacesLineBreaksAndKeepsEverythingElse() {
        let original = OCRResult(text: "Hello\nWorld\n123", confidence: 0.9, recognizedLanguages: ["en-US"], engineName: "Stub", recognitionLevel: "accurate")

        let result = TRex.applyingLineBreakPreference(to: original, ignoreLineBreaks: true)

        XCTAssertEqual(result.text, "Hello World 123")
        XCTAssertEqual(result.confidence, original.confidence)
        XCTAssertEqual(result.recognizedLanguages, original.recognizedLanguages)
        XCTAssertEqual(result.engineName, original.engineName)
        XCTAssertEqual(result.recognitionLevel, original.recognitionLevel)
    }

    // MARK: - Integration: engine routing

    /// The default configuration (Tesseract off, explicit language) routes through
    /// `performOCR` with the Vision engine, which never applied the preference.
    @MainActor
    func testEngineRoutingHonoursIgnoreLineBreaks() async throws {
        let trex = TRex()
        let image = try Self.makeTwoLineImage()

        let result = await Self.withPreferences(ignoreLineBreaks: true) {
            await trex.recognizeImageForWatchMode(image)
        }

        let text = try XCTUnwrap(result?.text)
        XCTAssertTrue(text.contains("Hello") && text.contains("World"), "Both lines should be recognized, got: \(text)")
        XCTAssertFalse(text.contains("\n"), "Line breaks should be removed, got: \(text.debugDescription)")
    }

    @MainActor
    func testEngineRoutingKeepsLineBreaksWhenPreferenceIsOff() async throws {
        let trex = TRex()
        let image = try Self.makeTwoLineImage()

        let result = await Self.withPreferences(ignoreLineBreaks: false) {
            await trex.recognizeImageForWatchMode(image)
        }

        let text = try XCTUnwrap(result?.text)
        XCTAssertTrue(text.contains("\n"), "Two lines of text should keep their line break, got: \(text.debugDescription)")
    }

    // MARK: - End to end: capture to clipboard

    @MainActor
    func testCaptureFromFileDeliversSingleLineToClipboard() async throws {
        let pasteboard = NSPasteboard.general
        let previousClipboard = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let previousClipboard {
                pasteboard.setString(previousClipboard, forType: .string)
            }
        }

        let trex = TRex()
        let imagePath = try Self.writeTemporaryImage(Self.makeTwoLineImage())
        defer { try? FileManager.default.removeItem(atPath: imagePath) }

        let success = await Self.withPreferences(ignoreLineBreaks: true) {
            await trex.capture(.captureFromFile, imagePath: imagePath)
        }

        XCTAssertTrue(success)
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertTrue(copied.contains("Hello") && copied.contains("World"), "Clipboard should hold the recognized text, got: \(copied)")
        XCTAssertFalse(copied.contains("\n"), "Clipboard text should have no line breaks, got: \(copied.debugDescription)")
    }

    // MARK: - Helpers

    /// Preferences.shared persists to UserDefaults; pin the keys that decide the OCR route
    /// and the output, then restore them so tests never change the developer's settings.
    @MainActor
    private static func withPreferences<T>(ignoreLineBreaks: Bool, _ body: () async -> T) async -> T {
        let preferences = Preferences.shared
        let originalIgnoreLineBreaks = preferences.ignoreLineBreaks
        let originalTesseractEnabled = preferences.tesseractEnabled
        let originalAutomaticLanguageDetection = preferences.automaticLanguageDetection
        let originalCaptureHistoryEnabled = preferences.captureHistoryEnabled
        let originalResultNotification = preferences.resultNotification
        preferences.ignoreLineBreaks = ignoreLineBreaks
        preferences.tesseractEnabled = false
        preferences.automaticLanguageDetection = false
        preferences.captureHistoryEnabled = false
        preferences.resultNotification = false
        defer {
            preferences.ignoreLineBreaks = originalIgnoreLineBreaks
            preferences.tesseractEnabled = originalTesseractEnabled
            preferences.automaticLanguageDetection = originalAutomaticLanguageDetection
            preferences.captureHistoryEnabled = originalCaptureHistoryEnabled
            preferences.resultNotification = originalResultNotification
        }
        return await body()
    }

    /// Two words on two lines, large enough for Vision to read reliably.
    @MainActor
    private static func makeTwoLineImage() throws -> CGImage {
        let size = NSSize(width: 320, height: 160)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 36, weight: .bold),
            .foregroundColor: NSColor.black,
        ]
        ("Hello" as NSString).draw(at: NSPoint(x: 20, y: 95), withAttributes: attributes)
        ("World" as NSString).draw(at: NSPoint(x: 20, y: 25), withAttributes: attributes)
        image.unlockFocus()
        return try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    private static func writeTemporaryImage(_ image: CGImage) throws -> String {
        let rep = NSBitmapImageRep(cgImage: image)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("trex-linebreaks-\(UUID().uuidString).png")
        try png.write(to: url)
        return url.path
    }
}
