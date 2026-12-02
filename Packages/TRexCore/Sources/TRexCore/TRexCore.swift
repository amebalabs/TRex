import CoreText
import OSLog
import SwiftUI
@preconcurrency import UserNotifications
import Vision
import TRexLLM

/// Bundle identifiers for TRex apps
enum BundleIdentifiers {
    static let gui = "com.ameba.TRex"
    static let cli = "com.ameba.TRex.cli"

    /// Check if current process is the CLI tool
    static var isCLI: Bool {
        Bundle.main.bundleIdentifier == cli
    }
}

// Timeout error for async operations
enum TimeoutError: Error {
    case timedOut
}

// Async timeout utility
func withTimeout<T: Sendable>(seconds: TimeInterval, operation: @escaping @Sendable () async throws -> T) async throws -> T {
    guard seconds.isFinite, seconds > 0 else {
        throw TimeoutError.timedOut
    }

    let operationTask = Task { try await operation() }
    let timeoutTask = Task<T, Error> {
        try await Task.sleep(for: .seconds(seconds))
        throw TimeoutError.timedOut
    }

    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            let race = ContinuationRace(continuation)

            Task {
                do {
                    race.resume(with: .success(try await operationTask.value))
                } catch {
                    race.resume(with: .failure(error))
                }
                timeoutTask.cancel()
            }

            Task {
                do {
                    race.resume(with: .success(try await timeoutTask.value))
                } catch {
                    race.resume(with: .failure(error))
                }
                operationTask.cancel()
            }
        }
    } onCancel: {
        operationTask.cancel()
        timeoutTask.cancel()
    }
}

private final class ContinuationRace<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func resume(with result: Result<Value, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

@MainActor
final class SingleFlightGate {
    private var isActive = false

    func begin() -> Bool {
        guard !isActive else { return false }
        isActive = true
        return true
    }

    func end() {
        isActive = false
    }
}

/// Observable state for LLM processing activity, used to drive menu bar animations.
/// All access is confined to the main actor to ensure thread-safe UI updates.
@MainActor
public final class LLMProcessingState: ObservableObject {
    @Published public var isProcessing: Bool = false

    nonisolated public init() {}

    public func set(_ value: Bool) {
        isProcessing = value
    }
}

@MainActor
public class TRex: NSObject {
    public static let shared = TRex()
    let preferences = Preferences.shared
    private var currentInvocationMode: InvocationMode = .captureScreen
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.ameba.TRex", category: "TRexCore")
    private var llmEngine: LLMOCREngine?
    private var llmPostProcessor: LLMPostProcessor?
    private let visionTableDetectionGate = SingleFlightGate()
    public let llmProcessingState = LLMProcessingState()
    public let captureHistoryStore = CaptureHistoryStore()
    public let watchModeManager = WatchModeManager()

    internal private(set) var isCaptureInProgress = false
    let screenCaptureURL = URL(fileURLWithPath: "/usr/sbin/screencapture")

    /// Generate a unique temporary file path for each screen capture.
    private func makeScreenshotFilePath() -> String {
        let directory = NSTemporaryDirectory()
        return NSURL.fileURL(withPathComponents: [directory, "capture-\(UUID().uuidString).png"])!.path
    }

    private func screenCaptureArguments(outputPath: String) -> [String] {
        var out = ["-i"] // capture screen interactively, by selection or window
        if !preferences.captureSound {
            out.append("-x") // do not play sounds
        }
        out.append(outputPath)
        return out
    }

    var hasAutomationsConfigured: Bool {
        Self.hasConfiguredAutomation(
            autoOpenProvidedURL: preferences.autoOpenProvidedURL,
            autoRunShortcut: preferences.autoRunShortcut
        )
    }

    var invocationRequiresAutomation: Bool {
        Self.invocationRequiresAutomation(currentInvocationMode)
    }

    nonisolated static func hasConfiguredAutomation(autoOpenProvidedURL: String, autoRunShortcut: String) -> Bool {
        !autoOpenProvidedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !autoRunShortcut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    nonisolated static func invocationRequiresAutomation(_ mode: InvocationMode) -> Bool {
        mode == .captureClipboardAndTriggerAutomation ||
            mode == .captureScreenAndTriggerAutomation ||
            mode == .captureFromFileAndTriggerAutomation ||
            mode == .captureMultiRegionAndTriggerAutomation
    }

    nonisolated static func shouldRouteToAutomation(
        mode: InvocationMode,
        autoOpenProvidedURL: String,
        autoRunShortcut: String
    ) -> Bool {
        invocationRequiresAutomation(mode) && hasConfiguredAutomation(
            autoOpenProvidedURL: autoOpenProvidedURL,
            autoRunShortcut: autoRunShortcut
        )
    }

    /// Sends recognized text to the clipboard and, for CLI invocations, to stdout.
    /// Standard output is emitted regardless of clipboard success so headless or
    /// clipboard-restricted runs still receive the recognized text.
    /// Returns whether the clipboard write succeeded.
    @MainActor
    static func emitCaptureOutput(
        _ text: String,
        isCLI: Bool,
        writeToClipboard: @MainActor (String) -> Bool,
        printLine: @MainActor (String) -> Void
    ) -> Bool {
        let wroteToClipboard = writeToClipboard(text)
        if isCLI {
            printLine(text)
        }
        return wroteToClipboard
    }

    // MARK: - LLM Integration

    public func initializeLLM() {
        // Auto-enable if either feature is enabled
        let shouldEnable = preferences.llmEnableOCR || preferences.llmEnablePostProcessing

        if !shouldEnable {
            llmEngine = nil
            llmPostProcessor = nil
            OCRManager.shared.unregisterEngine(identifier: "llm")
            return
        }

        // Enable the master flag if needed
        if !preferences.llmEnabled {
            preferences.llmEnabled = true
        }

        let config = createLLMConfiguration()

        // Create LLM engine if OCR is enabled
        if preferences.llmEnableOCR {
            let fallbackEngine = OCRManager.shared.engines.first(where: { $0.identifier == "vision" })
            llmEngine = LLMOCREngine(config: config, fallbackEngine: fallbackEngine)

            // Register with OCRManager
            if let engine = llmEngine {
                OCRManager.shared.registerEngine(engine)
            }
        } else {
            llmEngine = nil
            OCRManager.shared.unregisterEngine(identifier: "llm")
        }

        // Create post-processor if enabled
        if preferences.llmEnablePostProcessing {
            llmPostProcessor = LLMPostProcessor(config: config)
        } else {
            llmPostProcessor = nil
        }

        logger.info("🤖 LLM initialized: OCR=\(self.preferences.llmEnableOCR, privacy: .public), PostProcess=\(self.preferences.llmEnablePostProcessing, privacy: .public)")
    }

    private func createLLMConfiguration() -> LLMConfiguration {
        Self.makeLLMConfiguration(from: preferences)
    }

    /// Build the provider-layer configuration from preferences. The key and model
    /// preferences already belong to the selected provider, so a key entered for one
    /// provider is never handed to another (issue #120).
    static func makeLLMConfiguration(from preferences: Preferences) -> LLMConfiguration {
        // Parse OCR provider
        let ocrProviderType: LLMProviderType
        switch preferences.llmOCRProvider {
        case "OpenAI":
            ocrProviderType = .openai
        case "Anthropic":
            ocrProviderType = .anthropic
        case "Custom":
            ocrProviderType = .custom
        case "Apple":
            ocrProviderType = .apple
        default:
            ocrProviderType = .openai
        }

        // Parse post-processing provider
        let postProcessProviderType: LLMProviderType
        switch preferences.llmPostProcessProvider {
        case "OpenAI":
            postProcessProviderType = .openai
        case "Anthropic":
            postProcessProviderType = .anthropic
        case "Custom":
            postProcessProviderType = .custom
        case "Apple":
            postProcessProviderType = .apple
        default:
            postProcessProviderType = .openai
        }

        return LLMConfiguration(
            ocrProvider: ocrProviderType,
            ocrAPIKey: preferences.llmOCRAPIKey.isEmpty ? nil : preferences.llmOCRAPIKey,
            ocrCustomEndpoint: preferences.llmOCRCustomEndpoint.isEmpty ? nil : preferences.llmOCRCustomEndpoint,
            postProcessProvider: postProcessProviderType,
            postProcessAPIKey: preferences.llmPostProcessAPIKey.isEmpty ? nil : preferences.llmPostProcessAPIKey,
            postProcessCustomEndpoint: preferences.llmPostProcessCustomEndpoint.isEmpty ? nil : preferences.llmPostProcessCustomEndpoint,
            ocrModel: preferences.llmOCRModel,
            postProcessModel: preferences.llmPostProcessModel,
            enableLLMOCR: preferences.llmEnableOCR,
            enablePostProcessing: preferences.llmEnablePostProcessing,
            ocrPrompt: preferences.llmOCRPrompt,
            postProcessPrompt: preferences.llmPostProcessPrompt,
            fallbackToBuiltInOCR: preferences.llmFallbackToBuiltIn
        )
    }

    // MARK: - Table Detection

    private static let tableDetectionPrompt = """
        Analyze the following OCR text for tabular data. If you find tables:
        - Extract the table structure (headers and rows)
        - Format each table in {format} format
        - Preserve all non-table text in its original position
        - Output the full text with tables replaced by their formatted version
        - If no table is found, return the original text unchanged

        OCR Text:
        {text}
        """

    private static let tableDetectionTimeout: TimeInterval = 3

    /// Detect tables in the captured content and format them.
    /// Returns combined text with formatted tables, or nil if no tables were detected.
    /// Tries Vision document recognition first (macOS 26+), then falls back to LLM.
    private func detectAndFormatTables(ocrText: String, capturedImage: CGImage?) async -> String? {
        let format = preferences.tableOutputFormat

        if #available(macOS 26, *), let cgImage = capturedImage {
            guard visionTableDetectionGate.begin() else {
                logger.warning("⏭️ Table detection is still finishing a previous request; using the original OCR text")
                return nil
            }

            do {
                let visionResult = try await withTimeout(seconds: Self.tableDetectionTimeout) {
                    await self.runVisionTableDetection(in: cgImage, format: format)
                }
                if let visionResult {
                    return visionResult
                }
            } catch TimeoutError.timedOut {
                logger.warning("⏱️ Table detection timed out; using the original OCR text")
                return nil
            } catch {
                logger.warning("⚠️ Table detection failed: \(error.localizedDescription, privacy: .public); using the original OCR text")
                return nil
            }
        }

        // Fall back to the configured post-processor when Vision is unavailable,
        // fails, or finds no tables. This does not require LLM OCR to be enabled.
        if llmPostProcessor != nil {
            return await detectTablesViaLLM(ocrText: ocrText, format: format)
        }

        return nil
    }

    @available(macOS 26, *)
    private func runVisionTableDetection(in cgImage: CGImage, format: TableOutputFormat) async -> String? {
        defer { visionTableDetectionGate.end() }
        return await detectTablesViaVision(in: cgImage, format: format)
    }

    /// Use Vision's RecognizeDocumentsRequest (macOS 26+) for structural table detection.
    @available(macOS 26, *)
    private func detectTablesViaVision(in cgImage: CGImage, format: TableOutputFormat) async -> String? {
        logger.info("📊 Using Vision RecognizeDocumentsRequest for table detection")
        do {
            let visionEngine = VisionOCREngine()
            guard let result = try await visionEngine.recognizeDocument(in: cgImage),
                  !result.tables.isEmpty else {
                return nil
            }

            let formattedTables = result.tables.map { $0.formatted(as: format) }
                .joined(separator: "\n\n")

            // plainText is already filtered to exclude text inside tables
            // (using bounding region overlap in recognizeDocument).
            // Note: relative ordering between text and tables is not preserved;
            // plain text appears first, followed by all formatted tables.
            var parts: [String] = []
            if !result.plainText.isEmpty {
                parts.append(result.plainText)
            }
            parts.append(formattedTables)
            return parts.joined(separator: "\n\n")
        } catch {
            logger.error("📊 Vision document recognition failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Use LLM with a table detection prompt for pre-macOS 26.
    /// Returns nil if LLM is not configured or if no tables were detected.
    private func detectTablesViaLLM(ocrText: String, format: TableOutputFormat) async -> String? {
        guard let postProcessor = llmPostProcessor else {
            return nil
        }

        logger.info("📊 Using LLM for table detection (Vision unavailable fallback)")
        let processingState = llmProcessingState
        processingState.set(true)
        let prompt = Self.tableDetectionPrompt
            .replacingOccurrences(of: "{format}", with: format.rawValue)
            .replacingOccurrences(of: "{text}", with: ocrText)
        let result = await postProcessor.processSilently(ocrText, prompt: prompt)
        processingState.set(false)

        // Only return if the LLM actually modified the text (i.e. found tables)
        guard result != ocrText else { return nil }
        return result
    }

    /// Returns true if text was captured and processed, false otherwise
    /// (e.g. the user cancelled, no text was recognized, or a capture is already in progress).
    @discardableResult
    public func capture(_ mode: InvocationMode, imagePath: String? = nil) async -> Bool {
        switch mode {
        case .captureMultiRegion, .captureMultiRegionAndTriggerAutomation:
            return await captureMultiRegion(mode)
        default:
            return await captureSingle(mode, imagePath: imagePath)
        }
    }

    private func captureSingle(_ mode: InvocationMode, imagePath: String? = nil) async -> Bool {
        guard beginCaptureTransaction() else { return false }
        defer { endCaptureTransaction() }

        currentInvocationMode = mode

        guard let ocrResult = await getText(imagePath) else { return false }
        guard var text = await recognizeAndProcessOCR(from: ocrResult) else { return false }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.info("⚠️ No text recognized in capture")
            return false
        }

        // Apply LLM post-processing if enabled (runs after table detection)
        if preferences.llmEnablePostProcessing, let postProcessor = llmPostProcessor {
            logger.info("📝 Applying LLM post-processing...")
            let processingState = llmProcessingState
            processingState.set(true)
            let metadata = ocrResult.contextDescription()
            text = await postProcessor.processSilently(text, metadata: metadata)
            processingState.set(false)
            logger.info("✅ Post-processing complete")
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.warning("⚠️ Post-processing produced no text")
            return false
        }

        processDetectedText(text, ocrResult: ocrResult)
        return true
    }

    /// Capture multiple screen regions in a loop, OCR each one, and combine results.
    /// The loop continues until the user cancels (presses Escape) in the screencapture UI,
    /// or the maximum region limit is reached.
    private static let maxMultiRegionCaptures = 50

    private func captureMultiRegion(_ mode: InvocationMode) async -> Bool {
        var allTexts: [String] = []

        guard beginCaptureTransaction() else { return false }
        defer { endCaptureTransaction() }

        currentInvocationMode = mode

        while allTexts.count < Self.maxMultiRegionCaptures {
            guard let nsImage = await captureScreenInteractively() else {
                break // User pressed Escape or capture failed
            }
            guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }

            if let text = await recognizeAndProcessOCR(cgImage),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                allTexts.append(text)
            }
        }

        if allTexts.count >= Self.maxMultiRegionCaptures {
            logger.warning("⚠️ Multi-region capture reached maximum of \(Self.maxMultiRegionCaptures, privacy: .public) regions")
        }

        guard !allTexts.isEmpty else { return false }
        var combined = allTexts.joined(separator: "\n\n")

        // Apply LLM post-processing once on the combined text
        if preferences.llmEnablePostProcessing, let postProcessor = llmPostProcessor {
            let processingState = llmProcessingState
            processingState.set(true)
            let metadata = "Multi-region capture (\(allTexts.count) regions)"
            combined = await postProcessor.processSilently(combined, metadata: metadata)
            processingState.set(false)
        }

        guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.warning("⚠️ Post-processing produced no text")
            return false
        }

        processDetectedText(combined)
        return true
    }

    /// Run OCR on a CGImage and apply table detection if enabled.
    /// Shared helper used by both single capture and multi-region capture paths.
    private func recognizeAndProcessOCR(_ cgImage: CGImage) async -> String? {
        guard let ocrResult = await recognizeImage(cgImage) else { return nil }
        return await recognizeAndProcessOCR(from: ocrResult)
    }

    /// Apply table detection to an existing OCR result if enabled.
    /// Returns the text with tables formatted if detected, or the plain OCR text otherwise.
    private func recognizeAndProcessOCR(from ocrResult: OCRResult) async -> String? {
        var text = ocrResult.text

        if preferences.tableDetectionEnabled {
            logger.info("📊 Table detection enabled, analyzing for tables...")
            if let tableText = await detectAndFormatTables(ocrText: text, capturedImage: ocrResult.sourceImage) {
                text = tableText
                logger.info("✅ Table detection complete, using formatted output")
            } else {
                logger.info("📊 No tables detected, using plain OCR text")
            }
        }

        return text
    }

    /// Launch `screencapture -i` interactively and return the captured image.
    /// Returns nil if the user cancelled (pressed Escape) or if the capture failed.
    private func captureScreenInteractively() async -> NSImage? {
        logger.info("📸 captureScreenInteractively — freezeEnabled=\(self.preferences.freezeScreenDuringSelection, privacy: .public)")
        if preferences.freezeScreenDuringSelection {
            return await FrozenScreenSelectionOverlay.selectRegion { await self.runInteractiveScreenCapture() }
        }

        return await runInteractiveScreenCapture()
    }

    /// Run `screencapture -i` and load the image it wrote, if any.
    private func runInteractiveScreenCapture() async -> NSImage? {
        let filePath = makeScreenshotFilePath()
        let process = Process()
        process.executableURL = screenCaptureURL
        process.arguments = screenCaptureArguments(outputPath: filePath)
        let logger = self.logger

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in
                guard FileManager.default.fileExists(atPath: filePath) else {
                    continuation.resume(returning: nil)
                    return
                }

                let image = NSImage(contentsOfFile: filePath)

                // Clean up temp file immediately after loading the image
                do {
                    try FileManager.default.removeItem(atPath: filePath)
                } catch {
                    logger.warning("Failed to clean up temp screenshot file: \(error.localizedDescription, privacy: .public)")
                }

                continuation.resume(returning: image)
            }

            do {
                try process.run()
            } catch {
                logger.error("Screen capture command failed: \(error.localizedDescription, privacy: .public)")
                continuation.resume(returning: nil)
            }
        }
    }

    private func getImage(_ imagePath: String? = nil) async -> NSImage? {
        switch currentInvocationMode {
        case .captureScreen, .captureScreenAndTriggerAutomation:
            return await captureScreenInteractively()
        case .captureClipboard, .captureClipboardAndTriggerAutomation:
            if let url = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: nil)?.first as? NSURL,
               url.isFileURL, let path = url.path
            {
                return NSImage(contentsOfFile: path)
            }

            if let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage {
                return image
            }

            return nil
        case .captureFromFile, .captureFromFileAndTriggerAutomation:
            guard let imagePath = imagePath, FileManager.default.fileExists(atPath: imagePath) else {
                return nil
            }
            return NSImage(contentsOfFile: imagePath)
        case .captureMultiRegion, .captureMultiRegionAndTriggerAutomation:
            return await captureScreenInteractively()
        }
    }

    private func getText(_ imagePath: String? = nil) async -> OCRResult? {
        logger.info("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
        logger.info("🚀 getText called - starting OCR process")
        logger.info("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")

        guard let nsImage = await getImage(imagePath) else {
            logger.error("❌ Failed to get image")
            return nil
        }

        guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            logger.error("❌ Failed to convert NSImage to CGImage")
            return nil
        }

        return await recognizeImage(cgImage)
    }

    // MARK: - Model Warm-Up

    private var modelWarmUpTask: Task<Void, Never>?

    /// Vision compiles its accurate recognition model the first time a given executable
    /// recognizes text; the compiled model is cached on disk per binary, so the cost
    /// returns after every app update (new binary) and whenever the system drops the
    /// cache (OS updates, cache eviction). That compile lands on the user's first capture,
    /// where it shows up as the intermittent 5–15 second delay in issue #115 — measured at
    /// 28–34 seconds for a fresh binary on an M-series Mac, against ~0.1s for the same
    /// recognition once the model is cached.
    ///
    /// Recognize a throwaway sample in the background instead, so the model is already
    /// compiled when a real capture arrives. A capture that runs during the warm-up is
    /// still bounded by its own recognition timeout; leaving the warm-up in place means
    /// the compile completes once, after which every later capture is fast.
    ///
    /// This runs in every configuration, including LLM OCR: Vision is still the fallback
    /// for a failed or timed-out LLM request, so it is never safe to assume the compile
    /// cannot land on a capture. The warm-up is one low-priority inference.
    public func warmUpOCRModel() {
        guard Self.shouldStartWarmUp(
            isCLI: BundleIdentifiers.isCLI,
            isWarming: modelWarmUpTask != nil
        ) else { return }
        guard let image = Self.modelWarmUpImage() else { return }

        let automaticallyDetectsLanguage = preferences.automaticLanguageDetection
        let languages = automaticallyDetectsLanguage
            ? []
            : [LanguageCodeMapper.standardize(preferences.recognitionLanguageCode)]
        let logger = self.logger

        logger.info("🔥 Warming up the Vision recognition model")
        modelWarmUpTask = Task(priority: .utility) { [weak self] in
            let started = Date()
            _ = try? await VisionOCREngine().recognizeText(
                in: image,
                languages: languages,
                recognitionLevel: .accurate
            )
            let elapsed = Date().timeIntervalSince(started)
            logger.info("🔥 Vision model warm-up finished in \(String(format: "%.1f", elapsed), privacy: .public)s")
            self?.modelWarmUpTask = nil
        }
    }

    /// A CLI process never captures, and a second warm-up while one is already running
    /// would only add a competing accurate request to the Neural Engine.
    nonisolated static func shouldStartWarmUp(isCLI: Bool, isWarming: Bool) -> Bool {
        !isCLI && !isWarming
    }

    /// A minimal sample containing text. Vision does not compile its recognition model
    /// for a blank image, so the warm-up sample has to be recognizable.
    nonisolated static func modelWarmUpImage() -> CGImage? {
        let width = 320
        let height = 96
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let attributes = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(gray: 0, alpha: 1),
        ] as CFDictionary
        guard let attributed = CFAttributedStringCreate(
            nil,
            "TRex 0123456789" as CFString,
            attributes
        ) else {
            // A blank sample does not trigger the compile, so skip the warm-up instead of
            // spending an inference that cannot warm anything.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.ameba.TRex", category: "TRexCore")
                .warning("⚠️ Could not render the Vision warm-up sample text; skipping warm-up")
            return nil
        }

        context.textPosition = CGPoint(x: 12, y: 32)
        CTLineDraw(CTLineCreateWithAttributedString(attributed), context)

        return context.makeImage()
    }

    @discardableResult
    func beginCaptureTransaction() -> Bool {
        guard !isCaptureInProgress else {
            logger.warning("⚠️ Capture already in progress, returning early")
            return false
        }

        isCaptureInProgress = true
        return true
    }

    func endCaptureTransaction() {
        isCaptureInProgress = false
    }

    /// Run OCR on a CGImage for watch mode. Delegates to the standard recognition pipeline
    /// and applies table detection if enabled. Does not modify clipboard or trigger automation.
    /// Failure notifications are suppressed because watch mode polls repeatedly and would
    /// otherwise spam the user; failures are logged instead.
    func recognizeImageForWatchMode(_ cgImage: CGImage) async -> OCRResult? {
        guard let ocrResult = await recognizeImage(cgImage, notifyOnFailure: false) else { return nil }

        // Apply table detection if enabled, returning a modified result
        if let processedText = await recognizeAndProcessOCR(from: ocrResult), processedText != ocrResult.text {
            return ocrResult.with(text: processedText)
        }

        return ocrResult
    }

    /// Run OCR on a CGImage: QR detection first, then engine selection and text recognition.
    private func recognizeImage(_ cgImage: CGImage, notifyOnFailure: Bool = true) async -> OCRResult? {
        logger.info("📐 Image loaded: \(cgImage.width, privacy: .public)x\(cgImage.height, privacy: .public)")

        // Always check for QR codes first
        let text = await parseQR(image: cgImage)
        guard text.isEmpty else {
            logger.info("📱 QR code detected, result length: \(text.count, privacy: .public)")
            if preferences.autoOpenQRCodeURL {
                detectAndOpenURL(text: text)
            }
            return OCRResult(
                text: text,
                confidence: 1.0,
                recognizedLanguages: [],
                engineName: "QR Code Detector",
                recognitionLevel: "exact",
                sourceImage: cgImage
            )
        }

        guard let result = await recognizeTextWithConfiguredEngine(cgImage, notifyOnFailure: notifyOnFailure) else {
            return nil
        }
        return Self.applyingLineBreakPreference(to: result, ignoreLineBreaks: preferences.ignoreLineBreaks)
    }

    /// Select an OCR engine from the current settings and recognize the text in `cgImage`.
    /// Text-shaping preferences such as "Ignore Line Breaks" are applied by the caller, after
    /// routing, so every engine and every engine-internal fallback produces the same output.
    private func recognizeTextWithConfiguredEngine(_ cgImage: CGImage, notifyOnFailure: Bool) async -> OCRResult? {
        logger.info("📝 No QR code detected, proceeding with text recognition")
        logger.info("⚙️ Current settings:")
        logger.info("  → Tesseract enabled: \(self.preferences.tesseractEnabled, privacy: .public)")
        logger.info("  → Automatic language detection: \(self.preferences.automaticLanguageDetection, privacy: .public)")
        logger.info("  → Selected language code: \(self.preferences.recognitionLanguageCode, privacy: .public)")
        logger.info("  → macOS version: \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion, privacy: .public)")

        // Use OCRManager to select appropriate engine
        let languages = preferences.tesseractEnabled && !preferences.tesseractLanguages.isEmpty
            ? preferences.tesseractLanguages.map { LanguageCodeMapper.fromTesseract($0) }
            : (preferences.automaticLanguageDetection && ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 13
                ? [] // Empty array means automatic detection for Vision
                : [LanguageCodeMapper.standardize(preferences.recognitionLanguageCode)])

        if languages.isEmpty {
            logger.info("🌍 Languages array is EMPTY - will use automatic detection")
        } else {
            logger.info("🔤 Languages array: [\(languages.joined(separator: ", "), privacy: .public)]")
        }

        let useTesseract = preferences.tesseractEnabled && !preferences.tesseractLanguages.isEmpty

        // LLM OCR replaces every other engine while it is enabled. It recognizes any
        // language itself, so automatic language detection (a Vision feature) must not
        // silently take the capture away from it; it still shapes the Vision fallback
        // because `languages` is empty when automatic detection is on.
        if preferences.llmEnabled && preferences.llmEnableOCR, let llmEngine = llmEngine {
            logger.info("🛤️ OCR Path: Using LLM OCR engine")
            let processingState = llmProcessingState
            processingState.set(true)
            let result = await performOCR(with: llmEngine, cgImage: cgImage, languages: languages, notifyOnFailure: notifyOnFailure)
            processingState.set(false)
            return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: llmEngine.identifier)
        }

        // If automatic detection is enabled and we're not using Tesseract, use Vision directly
        if preferences.automaticLanguageDetection && !useTesseract && ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 13 {
            logger.info("🛤️ OCR Path: Vision with AUTOMATIC language detection")
            let result = await performVisionOCR(cgImage: cgImage, notifyOnFailure: notifyOnFailure)
            return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: "vision")
        }

        // If Tesseract is disabled, only use Vision
        if !useTesseract {
            logger.info("🛤️ OCR Path: Using Apple Vision (Tesseract disabled)")
            if let visionEngine = OCRManager.shared.engines.first(where: { $0.identifier == "vision" }) {
                let result = await performOCR(with: visionEngine, cgImage: cgImage, languages: languages, notifyOnFailure: notifyOnFailure)
                return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: visionEngine.identifier)
            } else {
                logger.warning("⚠️ Vision engine not found, falling back to legacy path")
                let result = await performVisionOCR(cgImage: cgImage, notifyOnFailure: notifyOnFailure)
                return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: "vision")
            }
        }

        if let engine = OCRManager.shared.findEngine(for: languages) {
            logger.info("🛤️ OCR Path: Using \(engine.name, privacy: .public) engine with explicit languages")
            let result = await performOCR(with: engine, cgImage: cgImage, languages: languages, notifyOnFailure: notifyOnFailure)
            return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: engine.identifier)
        } else {
            logger.warning("🛤️ OCR Path: No suitable OCR engine found for languages, falling back to Vision")
            let result = await performVisionOCR(cgImage: cgImage, notifyOnFailure: notifyOnFailure)
            return await recoverEmptyOCRResult(result, cgImage: cgImage, languages: languages, attemptedEngineID: "vision")
        }
    }

    /// Vision can complete successfully with zero observations on newer macOS releases.
    /// Do not let that erase the user's clipboard; retry with the bundled Tesseract engine.
    /// When no usable fallback exists, the original (possibly empty) result is carried
    /// forward so document/table recognition can still inspect the captured image;
    /// the pipeline's final empty-text handling decides whether to keep the clipboard.
    func recoverEmptyOCRResult(
        _ result: OCRResult?,
        cgImage: CGImage,
        languages: [String],
        attemptedEngineID: String
    ) async -> OCRResult? {
        // nil means the recognition itself failed; engine fallback has already
        // run inside that path, so retrying Tesseract here would repeat an
        // attempt (and could contradict an already-posted failure notification).
        guard let result else { return nil }
        if !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return result
        }

        // An empty LLM answer is governed by the same setting as a failed one: with the
        // built-in fallback off, Tesseract must not read the capture either.
        if attemptedEngineID == "llm", !preferences.llmFallbackToBuiltIn {
            logger.warning("⚠️ LLM OCR returned no text and the built-in fallback is disabled")
            return result
        }

        guard Self.shouldAttemptTesseractFallback(
            attemptedEngineID: attemptedEngineID,
            tesseractEnabled: preferences.tesseractEnabled,
            tesseractLanguagesConfigured: !preferences.tesseractLanguages.isEmpty
        ),
              let tesseractEngine = OCRManager.shared.engines.first(where: { $0.identifier == "tesseract" })
        else {
            logger.warning("⚠️ OCR returned no text and no alternate engine is available; continuing with the empty result")
            return result
        }

        // Tesseract needs the user's configured Tesseract languages; the Vision
        // list is empty under automatic detection.
        let fallbackLanguages = preferences.tesseractLanguages.map { LanguageCodeMapper.fromTesseract($0) }
        logger.warning("⚠️ \(attemptedEngineID, privacy: .public) returned no text; retrying with Tesseract")
        // Tesseract throws when it finds no text; runFallbackOCR maps that (and
        // any other engine failure) to nil without chaining into further engines
        // or posting a failure notification.
        let fallback = await runFallbackOCR(engine: tesseractEngine, cgImage: cgImage, languages: fallbackLanguages)

        let recovered = Self.resolveEmptyOCRRecovery(original: result, fallback: fallback)
        if recovered == nil || recovered?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            logger.warning("⚠️ Tesseract fallback also returned no text; continuing with the empty result")
        }
        return recovered
    }

    nonisolated static func shouldAttemptTesseractFallback(
        attemptedEngineID: String,
        tesseractEnabled: Bool,
        tesseractLanguagesConfigured: Bool
    ) -> Bool {
        tesseractEnabled && tesseractLanguagesConfigured && attemptedEngineID != "tesseract"
    }

    /// Pick the result to carry forward after a Tesseract retry of an empty OCR attempt.
    /// Prefers a non-empty fallback; otherwise keeps the original result — even when its
    /// text is empty — so downstream document/table recognition still runs on the image.
    nonisolated static func resolveEmptyOCRRecovery(
        original: OCRResult?,
        fallback: OCRResult?
    ) -> OCRResult? {
        if let fallback, !fallback.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fallback
        }
        return original ?? fallback
    }

    /// Apply the "Ignore Line Breaks" preference to a recognized result.
    ///
    /// This runs once, after engine routing, so Vision, Tesseract and LLM results — and the
    /// Vision fallback that `LLMOCREngine` runs internally when the network is unavailable —
    /// all honour the setting (issue #119). QR payloads bypass it: they are exact data, not
    /// recognized text.
    nonisolated static func applyingLineBreakPreference(to result: OCRResult, ignoreLineBreaks: Bool) -> OCRResult {
        guard ignoreLineBreaks else { return result }
        return result.with(text: result.text.replacingOccurrences(of: "\n", with: " "))
    }


    /// Budget for a first recognition attempt on an on-device engine.
    private static let primaryOCRTimeout: TimeInterval = 5.0

    /// Budget for a first LLM OCR attempt.
    ///
    /// A remote vision request uploads the capture, waits for inference and runs a
    /// connectivity probe first, so the 5s on-device budget abandons every cloud request
    /// and hands the capture to Apple Vision — silently replacing the engine the user
    /// selected. Matches `fallbackOCRTimeout`.
    private static let llmOCRTimeout: TimeInterval = 30.0

    private func performOCR(with engine: OCREngine, cgImage: CGImage, languages: [String], notifyOnFailure: Bool = true) async -> OCRResult? {
        logger.info("🔧 performOCR called with engine: \(engine.name, privacy: .public)")
        let budget = Self.ocrAttemptBudget(
            forEngineIdentifier: engine.identifier,
            visionTimeout: Self.visionOCRTimeout,
            llmTimeout: Self.llmOCRTimeout,
            tesseractTimeout: Self.fallbackOCRTimeout,
            defaultTimeout: Self.primaryOCRTimeout
        )
        do {
            var result = try await withTimeout(seconds: budget) {
                try await engine.recognizeText(
                    in: cgImage,
                    languages: languages,
                    recognitionLevel: .accurate
                )
            }

            logger.info("✅ \(engine.name, privacy: .public) OCR successful!")
            logger.info("  → Result length: \(result.text.count, privacy: .public) characters")
            logger.info("  → Confidence: \(String(format: "%.2f", result.confidence), privacy: .public)")
            logger.info("  → Recognized languages: \(result.recognizedLanguages.joined(separator: ", "), privacy: .public)")

            // Attach source image for downstream processing (e.g. table detection)
            result = result.with(sourceImage: cgImage)

            // Handle URL opening if needed
            if preferences.autoOpenCapturedURL {
                detectAndOpenURL(text: result.text)
            }

            return result
        } catch TimeoutError.timedOut {
            guard Self.shouldFallBackToVision(
                afterEngineIdentifier: engine.identifier,
                llmFallbackToBuiltIn: preferences.llmFallbackToBuiltIn
            ) else {
                logger.error("⏱️ \(engine.name, privacy: .public) timed out after \(budget, privacy: .public)s and built-in fallback is disabled")
                if notifyOnFailure {
                    notifyOCRFailure(TimeoutError.timedOut)
                }
                return nil
            }
            let recoveryLevel = Self.recoveryLevel(
                afterTimingOutEngineIdentifier: engine.identifier,
                automaticallyDetectsLanguage: preferences.automaticLanguageDetection
            )
            logger.error("⏱️ \(engine.name, privacy: .public) timed out after \(budget, privacy: .public)s; retrying with Apple Vision at \(recoveryLevel == .accurate ? "accurate" : "fast", privacy: .public) level")
            return await performVisionOCR(
                cgImage: cgImage,
                excludingEngineIdentifier: engine.identifier,
                notifyOnFailure: notifyOnFailure,
                startingAt: recoveryLevel
            )
        } catch {
            logger.error("❌ \(engine.name, privacy: .public) failed with error: \(error.localizedDescription, privacy: .public)")
            guard Self.shouldFallBackToVision(
                afterEngineIdentifier: engine.identifier,
                llmFallbackToBuiltIn: preferences.llmFallbackToBuiltIn
            ) else {
                logger.error("⛔️ Falling back to Vision is disabled for LLM OCR; reporting the failure")
                if notifyOnFailure {
                    notifyOCRFailure(error)
                }
                return nil
            }
            logger.error("  → Falling back to Vision")
            return await performVisionOCR(cgImage: cgImage, excludingEngineIdentifier: engine.identifier, notifyOnFailure: notifyOnFailure)
        }
    }

    /// Time budget for the first recognition attempt on `engineIdentifier`.
    ///
    /// `visionOCRTimeout` bounds a Vision recognition everywhere else (`recognizeWithVision`);
    /// the call here is not wrapped a second time, so this is its only bound. A shorter cap
    /// would abandon a request that was about to succeed — and immediately start a second,
    /// competing one — which is exactly the 5–15 second delay reported in issue #115.
    ///
    /// LLM OCR gets its own, much longer budget: a stalled cloud request is not a
    /// failure the user asked to trade for Apple Vision.
    ///
    /// Tesseract legitimately takes longer than Vision on large captures, and its
    /// languages are the reason the user enabled it; cutting it off at the on-device
    /// default would hand the capture to Vision with the wrong language.
    nonisolated static func ocrAttemptBudget(
        forEngineIdentifier engineIdentifier: String,
        visionTimeout: TimeInterval,
        llmTimeout: TimeInterval,
        tesseractTimeout: TimeInterval,
        defaultTimeout: TimeInterval
    ) -> TimeInterval {
        switch engineIdentifier {
        case "vision": return visionTimeout
        case "llm": return llmTimeout
        case "tesseract": return tesseractTimeout
        default: return defaultTimeout
        }
    }

    /// Which recognition level to start at after an engine times out.
    ///
    /// Repeating the level that just stalled leaves two Vision requests competing for the
    /// Neural Engine. Vision stalls inside its accurate model, so recovery starts at the
    /// fast level — unless the input language is unknown, where the fast model cannot be
    /// trusted (issues #106/#111). That automatic-detection case still re-issues the level
    /// that stalled; it is accepted because an unreadable fast-model result is worse, and
    /// the retry stays bounded by the same attempt budget as any other Vision attempt.
    ///
    /// An LLM OCR timeout follows the same rule. `LLMOCREngine` falls back to Vision
    /// internally when the provider fails, so by the time its budget expires the accurate
    /// model may already be the thing that stalled; either way the user has waited the
    /// full remote budget and a fast attempt is the quickest way to deliver text.
    nonisolated static func recoveryLevel(
        afterTimingOutEngineIdentifier engineIdentifier: String,
        automaticallyDetectsLanguage: Bool
    ) -> VNRequestTextRecognitionLevel {
        guard engineIdentifier == "vision" || engineIdentifier == "llm" else { return .accurate }
        return automaticallyDetectsLanguage ? .accurate : .fast
    }

    /// Decide whether a failed primary attempt may run Apple Vision.
    ///
    /// LLM OCR owns every capture while it is enabled, so Settings → AI's "fall back to
    /// built-in OCR" decides between Apple Vision and a reported failure. Every other
    /// engine keeps its Vision fallback. `recognizeImage` and the Settings copy both rely
    /// on this: without it the LLM toggle's promise and the row shown in General disagree
    /// with what actually recognizes the text.
    nonisolated static func shouldFallBackToVision(
        afterEngineIdentifier engineIdentifier: String,
        llmFallbackToBuiltIn: Bool
    ) -> Bool {
        engineIdentifier != "llm" || llmFallbackToBuiltIn
    }

    /// Upper bound for a single Vision recognition attempt. Vision can stall while the
    /// system compiles its recognition model (observed on macOS 27); bounding the attempt
    /// keeps the capture pipeline responsive and lets the fast-level retry take over.
    private static let visionOCRTimeout: TimeInterval = 10.0

    /// Upper bound for a fallback engine attempt after Vision has failed. LLM and
    /// Tesseract engines can legitimately take longer than Vision.
    private static let fallbackOCRTimeout: TimeInterval = 30.0

    private func performVisionOCR(
        cgImage: CGImage,
        excludingEngineIdentifier: String? = nil,
        notifyOnFailure: Bool = true,
        startingAt level: VNRequestTextRecognitionLevel = .accurate
    ) async -> OCRResult? {
        logger.info("🔧 performVisionOCR called (starting at \(level == .accurate ? "accurate" : "fast", privacy: .public) level)")
        let automaticallyDetectsLanguage = preferences.automaticLanguageDetection
        let languages = automaticallyDetectsLanguage
            ? []
            : [LanguageCodeMapper.standardize(preferences.recognitionLanguageCode)]

        var result: OCRResult
        // Set when the recovery attempt itself succeeded with no text. The fast model
        // covers fewer scripts than the accurate one (issue #106), so only that result is
        // worth a second look — a fast result that merely followed an accurate failure is
        // not, because the accurate model has just run.
        var escalateAfterFastResult = false
        do {
            result = try await recognizeWithVision(
                cgImage: cgImage,
                languages: languages,
                recognitionLevel: level,
                automaticallyDetectsLanguage: automaticallyDetectsLanguage
            )
            escalateAfterFastResult = Self.shouldEscalateToAccurate(
                after: level,
                recognizedText: result.text
            )
        } catch {
            // One attempt per level inside this method: if the level we started with
            // failed (or stalled), try the other one. Starting at `.fast` after an
            // accurate stall keeps the wait to a single accurate attempt; if the fast
            // model cannot handle these languages, the accurate model gets one more try.
            // (A caller that already spent its own primary attempt, such as
            // `performOCR`, adds one more request on top of these.)
            let alternateLevel: VNRequestTextRecognitionLevel = level == .accurate ? .fast : .accurate
            logger.error(
                "Vision \(level == .accurate ? "accurate" : "fast", privacy: .public) recognition failed: \(error.localizedDescription, privacy: .public); retrying at \(alternateLevel == .accurate ? "accurate" : "fast", privacy: .public) level"
            )
            do {
                result = try await recognizeWithVision(
                    cgImage: cgImage,
                    languages: languages,
                    recognitionLevel: alternateLevel,
                    automaticallyDetectsLanguage: automaticallyDetectsLanguage
                )
            } catch {
                logger.error("Vision fallback recognition failed: \(error.localizedDescription, privacy: .public)")
                return await recoverFromVisionFailure(
                    cgImage: cgImage,
                    languages: languages,
                    excludingEngineIdentifier: excludingEngineIdentifier,
                    notifyOnFailure: notifyOnFailure,
                    underlyingError: error
                )
            }
        }

        // A stall recovered at the fast level can come back empty for scripts the fast
        // model does not cover. An empty result is not an error, so the alternate-level
        // retry above would not run and the clipboard would stay untouched; give the
        // accurate model one bounded chance to find the text.
        if escalateAfterFastResult {
            logger.warning("⚠️ Vision fast-level recovery found no text; retrying at the accurate level")
            do {
                result = try await recognizeWithVision(
                    cgImage: cgImage,
                    languages: languages,
                    recognitionLevel: .accurate,
                    automaticallyDetectsLanguage: automaticallyDetectsLanguage
                )
            } catch {
                // Keep the empty fast result: the pipeline's empty-text handling decides
                // whether to leave the clipboard alone, and a failure notification here
                // would contradict a fast attempt that did succeed.
                logger.error("Vision accurate-level escalation failed: \(error.localizedDescription, privacy: .public); keeping the empty fast-level result")
            }
        }

        result = result.with(sourceImage: cgImage)
        // An empty result is carried forward (not nil) so the empty-OCR recovery
        // and document/table recognition can still inspect the captured image;
        // nil from this method always means the recognition itself failed.
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.info("Vision OCR found no text")
            return result
        }
        if preferences.autoOpenCapturedURL {
            detectAndOpenURL(text: result.text)
        }
        return result
    }

    /// Recovery starts at the fast level after a Vision stall. The fast model covers fewer
    /// scripts than the accurate one, so an empty result there means "look again with the
    /// accurate model" rather than "this image has no text".
    nonisolated static func shouldEscalateToAccurate(
        after attemptLevel: VNRequestTextRecognitionLevel,
        recognizedText: String
    ) -> Bool {
        attemptLevel == .fast && recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Run a single bounded Vision recognition attempt.
    private func recognizeWithVision(
        cgImage: CGImage,
        languages: [String],
        recognitionLevel: VNRequestTextRecognitionLevel,
        automaticallyDetectsLanguage: Bool
    ) async throws -> OCRResult {
        let customWords = preferences.customWordsList
        return try await withTimeout(seconds: Self.visionOCRTimeout) {
            try await VisionOCREngine().recognizeText(
                in: cgImage,
                languages: languages,
                recognitionLevel: recognitionLevel,
                customWords: customWords,
                automaticallyDetectsLanguage: automaticallyDetectsLanguage
            )
        }
    }

    /// Vision has failed even after the fast-level retry. Try another engine the user has
    /// configured; if none is available (or it also fails), surface the error to the user
    /// instead of failing silently.
    private func recoverFromVisionFailure(
        cgImage: CGImage,
        languages: [String],
        excludingEngineIdentifier: String?,
        notifyOnFailure: Bool,
        underlyingError: Error
    ) async -> OCRResult? {
        let fallbackIdentifier = Self.visionFallbackEngineIdentifier(
            excluding: excludingEngineIdentifier,
            llmOCRConfigured: preferences.llmEnabled && preferences.llmEnableOCR && llmEngine != nil,
            tesseractConfigured: preferences.tesseractEnabled && !preferences.tesseractLanguages.isEmpty
        )

        if let fallbackIdentifier,
           let engine = OCRManager.shared.engines.first(where: { $0.identifier == fallbackIdentifier }) {
            logger.warning("🛟 Vision unavailable, falling back to \(engine.name, privacy: .public)")
            // Tesseract needs the user's configured Tesseract languages; the Vision
            // list is empty under automatic detection, which Tesseract would treat
            // as English.
            let fallbackLanguages = fallbackIdentifier == "tesseract"
                ? preferences.tesseractLanguages.map { LanguageCodeMapper.fromTesseract($0) }
                : languages
            if let result = await runFallbackOCR(engine: engine, cgImage: cgImage, languages: fallbackLanguages) {
                return result
            }
        }

        if notifyOnFailure {
            notifyOCRFailure(underlyingError)
        }
        return nil
    }

    /// Decide which configured engine (if any) should handle recognition when Vision fails.
    /// Mirrors the routing preferences used in `recognizeImage`.
    nonisolated static func visionFallbackEngineIdentifier(
        excluding excludedIdentifier: String?,
        llmOCRConfigured: Bool,
        tesseractConfigured: Bool
    ) -> String? {
        if llmOCRConfigured, excludedIdentifier != "llm" {
            return "llm"
        }
        if tesseractConfigured, excludedIdentifier != "tesseract" {
            return "tesseract"
        }
        return nil
    }

    /// Run a bounded recognition attempt on a fallback engine. Returns nil on failure.
    func runFallbackOCR(engine: OCREngine, cgImage: CGImage, languages: [String]) async -> OCRResult? {
        do {
            var result = try await withTimeout(seconds: Self.fallbackOCRTimeout) {
                try await engine.recognizeText(
                    in: cgImage,
                    languages: languages,
                    recognitionLevel: .accurate
                )
            }
            guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                logger.info("🛟 Fallback engine \(engine.name, privacy: .public) found no text")
                return nil
            }
            result = result.with(sourceImage: cgImage)
            if preferences.autoOpenCapturedURL {
                detectAndOpenURL(text: result.text)
            }
            return result
        } catch {
            logger.error("🛟 Fallback engine \(engine.name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Surface an OCR failure to the user. Captures must never fail silently: the CLI
    /// prints to stderr, the GUI posts a notification even if result notifications are off.
    private func notifyOCRFailure(_ error: Error) {
        let message = error is TimeoutError
            ? "Text recognition timed out. Please try again."
            : "Text recognition failed: \(error.localizedDescription)"
        logger.error("🚨 \(message, privacy: .public)")

        if BundleIdentifiers.isCLI {
            FileHandle.standardError.write(Data((message + "\n").utf8))
            return
        }

        showNotification(text: message, subtitle: "Capture failed", force: true)
    }

    @MainActor
    func processDetectedText(_ text: String, ocrResult: OCRResult? = nil) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.warning("⚠️ Refusing to replace the clipboard with empty OCR output")
            return
        }

        // Deliver the result first. Notifications and the history thumbnail encode
        // (JPEG of the captured image) are optional side effects; running them ahead
        // of the clipboard left the previous contents in place for the whole delay
        // the user was already complaining about (issue #115).
        if Self.shouldRouteToAutomation(
            mode: currentInvocationMode,
            autoOpenProvidedURL: preferences.autoOpenProvidedURL,
            autoRunShortcut: preferences.autoRunShortcut
        ) {
            if #available(macOS 12, *) {
                // run shortcuts
                ShortcutsManager.shared.runShortcut(inputText: text)
            }
            var automationText = text

            if preferences.autoOpenProvidedURLAddNewLine {
                automationText.append("\n")
            }
            if case let urlStr = preferences.autoOpenProvidedURL.replacingOccurrences(of: "{text}", with: automationText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""),
               let url = URL(string: urlStr)
            {
                NSWorkspace.shared.open(url)
            }
        } else {
            let wroteToClipboard = Self.emitCaptureOutput(
                text,
                isCLI: BundleIdentifiers.isCLI,
                writeToClipboard: { PasteboardWriter.replaceString($0) },
                printLine: { print($0) }
            )
            if !wroteToClipboard {
                logger.error("❌ Failed to write OCR text to the clipboard")
            }
        }

        showNotification(text: text)

        // Save to capture history (GUI only)
        if preferences.captureHistoryEnabled, !BundleIdentifiers.isCLI {
            captureHistoryStore.addEntry(
                text: text,
                ocrResult: ocrResult,
                maxEntries: preferences.captureHistoryMaxEntries
            )
        }
    }

    static func detectedURLs(in text: String) -> [URL] {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let matches = detector?.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: text.utf16.count)
        ) ?? []

        return matches.compactMap { match in
            guard let range = Range(match.range, in: text),
                  case let urlStr = String(text[range]),
                  let url = URL(string: urlStr)
            else { return nil }
            if url.scheme == nil,
               case let urlStr = "https://\(url.absoluteString)",
               let newUrl = URL(string: urlStr)
            {
                return newUrl
            }
            return url
        }
    }

    private func detectAndOpenURL(text: String) {
        Self.detectedURLs(in: text).forEach { url in
            NSWorkspace.shared.open(url)
        }
    }

    /// Detect a QR code payload in a captured image.
    ///
    /// `CIDetector` builds a Core Image context and scans the whole image. Keep that
    /// work off the main actor so a capture never holds up the menu bar, the frozen
    /// selection overlay, or the pasteboard write that follows recognition.
    nonisolated static func detectQRPayload(in cgImage: CGImage) -> String {
        let image = CIImage(cgImage: cgImage)

        let detector = CIDetector(ofType: CIDetectorTypeQRCode,
                                  context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])

        let features = detector?.features(in: image) ?? []

        return features.compactMap { feature in
            (feature as? CIQRCodeFeature)?.messageString
        }.joined(separator: " ")
    }

    func parseQR(image: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.detectQRPayload(in: image))
            }
        }
    }

}

// MARK: - Engine Selection

/// The OCR engine a capture will use with the current settings.
///
/// The engine is implied by the Tesseract and LLM toggles rather than chosen explicitly,
/// so this mirrors the routing in `recognizeImage` and lets the UI show the resulting
/// choice instead of making users trace three separate settings.
public enum ActiveOCREngine: Equatable, Sendable {
    case appleVision
    case tesseract
    case llm
}

extension TRex {
    /// Mirror of `recognizeImage`'s routing, restricted to what the settings decide.
    public nonisolated static func activeOCREngine(
        tesseractEnabled: Bool,
        tesseractLanguagesConfigured: Bool,
        llmOCRConfigured: Bool,
        automaticLanguageDetection: Bool
    ) -> ActiveOCREngine {
        let useTesseract = tesseractEnabled && tesseractLanguagesConfigured
        // LLM OCR replaces every engine while it is enabled; it recognizes every
        // language itself.
        if llmOCRConfigured {
            return .llm
        }
        // Automatic detection is a Vision feature and only applies without Tesseract.
        if automaticLanguageDetection, !useTesseract {
            return .appleVision
        }
        if !useTesseract {
            return .appleVision
        }
        return .tesseract
    }
}

// MARK: Notifications

extension TRex {
    class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
        nonisolated(unsafe) static let shared = NotificationDelegate()
        
        override init() {
            super.init()
            UNUserNotificationCenter.current().delegate = self
        }
        
        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            willPresent notification: UNNotification,
            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            completionHandler([.banner, .sound])
        }
    }
    
    /// Show a user notification. `force` bypasses the result-notification preference,
    /// which is reserved for error reporting that must not fail silently.
    public func showNotification(text: String, subtitle: String = "Captured text", force: Bool = false) {
        guard preferences.resultNotification || force else { return }
        guard !BundleIdentifiers.isCLI else { return }

        let notificationCenter = UNUserNotificationCenter.current()

        // Set delegate to handle foreground notifications
        notificationCenter.delegate = NotificationDelegate.shared

        // Request authorization if not already granted
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { granted, error in
            guard granted else { return }

            let content = UNMutableNotificationContent()
            content.title = "TRex"
            content.subtitle = subtitle
            content.body = text
            content.sound = .default
            
            let uuidString = UUID().uuidString
            // Using immediate trigger instead of nil
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            let request = UNNotificationRequest(identifier: uuidString,
                                                content: content,
                                                trigger: trigger)
            
            notificationCenter.add(request) { error in
                if let error = error {
                    self.logger.error("Failed to show notification: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }
}
