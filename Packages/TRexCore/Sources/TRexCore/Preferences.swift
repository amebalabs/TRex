import Cocoa
import Combine
import OSLog
import SwiftUI
import TRexLLM

public class Preferences: ObservableObject {
    public nonisolated(unsafe) static let shared = Preferences()
    static let suiteName = "X93LWC49WV.TRex.preferences"
    nonisolated(unsafe) static let userDefaults = UserDefaults(suiteName: suiteName)!
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.ameba.TRex", category: "Preferences")

    /// Keychain storage for LLM API keys; UserDefaults never holds them.
    let apiKeyStore: APIKeyStore

    /// Set while the published key and model are being swapped for a newly selected
    /// provider, so their observers do not write the swapped-in values back.
    private var isLoadingLLMCredentials = false

    enum PreferencesKeys: String {
        case CaptureSound
        case ResultNotification
        case ShowMenuBarIcon
        case IgnoreLineBreaks
        case RecongitionLanguage
        case NeedsOnboarding
        case MenuBarIcon
        case AutoOpenCapturedURL
        case AutoOpenQRCodeURL
        case AutoOpenProvidedURL
        case AutoOpenProvidedURLAddNewLine
        case AutoRunShortcut
        case CustomWords
        case AutomaticLanguageDetection
        case OptionQuickAction
        case TesseractEnabled
        case TesseractLanguages
        case TesseractPath
        case IncludeBetaUpdates
        case LLMEnabled
        case LLMOCRProvider
        /// Legacy: single plain-text key shared by every provider. Read once by
        /// `migrateLegacyLLMSettings`, then removed.
        case LLMOCRAPIKey
        case LLMOCRCustomEndpoint
        case LLMPostProcessProvider
        /// Legacy, see `LLMOCRAPIKey`.
        case LLMPostProcessAPIKey
        case LLMPostProcessCustomEndpoint
        /// Legacy: single model name shared by every provider; migrated into `LLMOCRModels`.
        case LLMOCRModel
        /// Legacy, see `LLMOCRModel`.
        case LLMPostProcessModel
        /// Model name per provider, keyed by provider name.
        case LLMOCRModels
        case LLMPostProcessModels
        case LLMEnableOCR
        case LLMEnablePostProcessing
        case LLMOCRPrompt
        case LLMPostProcessPrompt
        case LLMFallbackToBuiltIn
        case TableDetectionEnabled
        case TableOutputFormat
        case CaptureHistoryEnabled
        case CaptureHistoryMaxEntries
        case WatchModePollingInterval
        case WatchModeDefaultOutputMode
        case FreezeScreenDuringSelection
    }

    public enum MenuBarIcon: String, CaseIterable {
        case Option1
        case Option2
        case Option3
        case Option4
        case Option5
        case Option6

        public func image() -> Image {
            Image(nsImage: nsImage())
        }

        public func nsImage() -> NSImage {
            var image: NSImage?
            let imageConfig = NSImage.SymbolConfiguration(pointSize: 50, weight: .heavy, scale: .large)
            switch self {
            case .Option1:
                image = NSImage(named: "trex")
            case .Option2:
                image = NSImage(systemSymbolName: "perspective", accessibilityDescription: nil)?.withSymbolConfiguration(imageConfig)
            case .Option3:
                image = NSImage(systemSymbolName: "crop", accessibilityDescription: nil)?.withSymbolConfiguration(imageConfig)
            case .Option4:
                image = NSImage(systemSymbolName: "textbox", accessibilityDescription: nil)?.withSymbolConfiguration(imageConfig)
            case .Option5:
                image = NSImage(systemSymbolName: "doc.text.fill.viewfinder", accessibilityDescription: nil)?.withSymbolConfiguration(imageConfig)
            case .Option6:
                image = NSImage(systemSymbolName: "text.cursor", accessibilityDescription: nil)?.withSymbolConfiguration(imageConfig)
            }
            let resolvedImage = image
                ?? NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "TRex")
                ?? NSImage(size: NSSize(width: 20, height: 20))
            resolvedImage.isTemplate = true
            return resolvedImage
        }
    }


    @Published public var needsOnboarding: Bool {
        didSet {
            Preferences.setValue(value: needsOnboarding, key: .NeedsOnboarding)
        }
    }

    @Published public var captureSound: Bool {
        didSet {
            Preferences.setValue(value: captureSound, key: .CaptureSound)
        }
    }

    @Published public var resultNotification: Bool {
        didSet {
            Preferences.setValue(value: resultNotification, key: .ResultNotification)
        }
    }

    @Published public var showMenuBarIcon: Bool {
        didSet {
            Preferences.setValue(value: showMenuBarIcon, key: .ShowMenuBarIcon)
        }
    }

    @Published public var ignoreLineBreaks: Bool {
        didSet {
            Preferences.setValue(value: ignoreLineBreaks, key: .IgnoreLineBreaks)
        }
    }

    @Published public var autoOpenCapturedURL: Bool {
        didSet {
            Preferences.setValue(value: autoOpenCapturedURL, key: .AutoOpenCapturedURL)
        }
    }

    @Published public var autoOpenQRCodeURL: Bool {
        didSet {
            Preferences.setValue(value: autoOpenQRCodeURL, key: .AutoOpenQRCodeURL)
        }
    }

    @Published public var autoOpenProvidedURL: String {
        didSet {
            Preferences.setValue(value: autoOpenProvidedURL, key: .AutoOpenProvidedURL)
        }
    }

    @Published public var autoOpenProvidedURLAddNewLine: Bool {
        didSet {
            Preferences.setValue(value: autoOpenProvidedURLAddNewLine, key: .AutoOpenProvidedURLAddNewLine)
        }
    }

    @Published public var autoRunShortcut: String {
        didSet {
            Preferences.setValue(value: autoRunShortcut, key: .AutoRunShortcut)
        }
    }

    @Published public var recognitionLanguageCode: String {
        didSet {
            Preferences.setValue(value: recognitionLanguageCode, key: .RecongitionLanguage)
        }
    }

    @Published public var menuBarIcon: MenuBarIcon {
        didSet {
            Preferences.setValue(value: menuBarIcon.rawValue, key: .MenuBarIcon)
        }
    }

    @Published public var customWords: String {
        didSet {
            Preferences.setValue(value: customWords, key: .CustomWords)
        }
    }

    public var customWordsList: [String] {
        customWords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @Published public var automaticLanguageDetection: Bool {
        didSet {
            Preferences.setValue(value: automaticLanguageDetection, key: .AutomaticLanguageDetection)
        }
    }
    
    @Published public var optionQuickAction: InvocationMode {
        didSet {
            Preferences.setValue(value: optionQuickAction.rawValue, key: .OptionQuickAction)
        }
    }
    
    @Published public var tesseractEnabled: Bool {
        didSet {
            Preferences.setValue(value: tesseractEnabled, key: .TesseractEnabled)
        }
    }
    
    @Published public var tesseractLanguages: [String] {
        didSet {
            Preferences.setValue(value: tesseractLanguages, key: .TesseractLanguages)
        }
    }
    
    @Published public var tesseractPath: String {
        didSet {
            Preferences.setValue(value: tesseractPath, key: .TesseractPath)
        }
    }
    
    @Published public var includeBetaUpdates: Bool {
        didSet {
            Preferences.setValue(value: includeBetaUpdates, key: .IncludeBetaUpdates)
        }
    }

    @Published public var llmEnabled: Bool {
        didSet {
            Preferences.setValue(value: llmEnabled, key: .LLMEnabled)
        }
    }

    /// Selecting a provider swaps `llmOCRAPIKey` and `llmOCRModel` to the values stored
    /// for that provider, so a key or model entered for one provider never reaches another.
    @Published public var llmOCRProvider: String {
        didSet {
            Preferences.setValue(value: llmOCRProvider, key: .LLMOCRProvider)
            loadLLMCredentials(for: .ocr)
        }
    }

    /// API key for the provider currently selected for LLM OCR. Stored in the keychain,
    /// one item per provider.
    @Published public var llmOCRAPIKey: String {
        didSet {
            storeLLMAPIKey(llmOCRAPIKey, feature: .ocr)
        }
    }

    @Published public var llmOCRCustomEndpoint: String {
        didSet {
            Preferences.setValue(value: llmOCRCustomEndpoint, key: .LLMOCRCustomEndpoint)
        }
    }

    /// See `llmOCRProvider`.
    @Published public var llmPostProcessProvider: String {
        didSet {
            Preferences.setValue(value: llmPostProcessProvider, key: .LLMPostProcessProvider)
            loadLLMCredentials(for: .postProcess)
        }
    }

    /// API key for the provider currently selected for post-processing. Stored in the
    /// keychain, one item per provider.
    @Published public var llmPostProcessAPIKey: String {
        didSet {
            storeLLMAPIKey(llmPostProcessAPIKey, feature: .postProcess)
        }
    }

    @Published public var llmPostProcessCustomEndpoint: String {
        didSet {
            Preferences.setValue(value: llmPostProcessCustomEndpoint, key: .LLMPostProcessCustomEndpoint)
        }
    }

    /// Model for the provider currently selected for LLM OCR. Stored per provider.
    @Published public var llmOCRModel: String {
        didSet {
            storeLLMModel(llmOCRModel, feature: .ocr)
        }
    }

    /// Model for the provider currently selected for post-processing. Stored per provider.
    @Published public var llmPostProcessModel: String {
        didSet {
            storeLLMModel(llmPostProcessModel, feature: .postProcess)
        }
    }

    @Published public var llmEnableOCR: Bool {
        didSet {
            Preferences.setValue(value: llmEnableOCR, key: .LLMEnableOCR)
        }
    }

    @Published public var llmEnablePostProcessing: Bool {
        didSet {
            Preferences.setValue(value: llmEnablePostProcessing, key: .LLMEnablePostProcessing)
        }
    }

    @Published public var llmOCRPrompt: String {
        didSet {
            Preferences.setValue(value: llmOCRPrompt, key: .LLMOCRPrompt)
        }
    }

    @Published public var llmPostProcessPrompt: String {
        didSet {
            Preferences.setValue(value: llmPostProcessPrompt, key: .LLMPostProcessPrompt)
        }
    }

    @Published public var llmFallbackToBuiltIn: Bool {
        didSet {
            Preferences.setValue(value: llmFallbackToBuiltIn, key: .LLMFallbackToBuiltIn)
        }
    }

    @Published public var captureHistoryEnabled: Bool {
        didSet {
            Preferences.setValue(value: captureHistoryEnabled, key: .CaptureHistoryEnabled)
        }
    }

    public static let captureHistoryMinEntries = 1
    public static let captureHistoryMaxEntriesLimit = 10_000

    private static func clampHistoryEntries(_ value: Int) -> Int {
        max(captureHistoryMinEntries, min(value, captureHistoryMaxEntriesLimit))
    }

    @Published public var captureHistoryMaxEntries: Int {
        didSet {
            let clamped = Self.clampHistoryEntries(captureHistoryMaxEntries)
            if clamped != captureHistoryMaxEntries {
                captureHistoryMaxEntries = clamped
                return
            }
            Preferences.setValue(value: clamped, key: .CaptureHistoryMaxEntries)
        }
    }

    @Published public var tableDetectionEnabled: Bool {
        didSet {
            Preferences.setValue(value: tableDetectionEnabled, key: .TableDetectionEnabled)
        }
    }

    @Published public var tableOutputFormat: TableOutputFormat {
        didSet {
            Preferences.setValue(value: tableOutputFormat.rawValue, key: .TableOutputFormat)
        }
    }

    public static let watchModePollingIntervalMin = 0.1
    public static let watchModePollingIntervalMax = 10.0

    private static func clampPollingInterval(_ value: Double) -> Double {
        max(watchModePollingIntervalMin, min(value, watchModePollingIntervalMax))
    }

    @Published public var watchModePollingInterval: Double {
        didSet {
            let clamped = Self.clampPollingInterval(watchModePollingInterval)
            if clamped != watchModePollingInterval {
                watchModePollingInterval = clamped
                return
            }
            Preferences.setValue(value: clamped, key: .WatchModePollingInterval)
        }
    }

    @Published public var watchModeDefaultOutputMode: WatchOutputMode {
        didSet {
            Preferences.setValue(value: watchModeDefaultOutputMode.rawValue, key: .WatchModeDefaultOutputMode)
        }
    }

    @Published public var freezeScreenDuringSelection: Bool {
        didSet {
            Preferences.setValue(value: freezeScreenDuringSelection, key: .FreezeScreenDuringSelection)
        }
    }

    init(apiKeyStore: APIKeyStore = APIKeyStore()) {
        self.apiKeyStore = apiKeyStore
        needsOnboarding = Preferences.getValue(key: .NeedsOnboarding) as? Bool ?? true
        captureSound = Preferences.getValue(key: .CaptureSound) as? Bool ?? true
        resultNotification = Preferences.getValue(key: .ResultNotification) as? Bool ?? false
        showMenuBarIcon = Preferences.getValue(key: .ShowMenuBarIcon) as? Bool ?? true
        ignoreLineBreaks = Preferences.getValue(key: .IgnoreLineBreaks) as? Bool ?? false
        autoOpenCapturedURL = Preferences.getValue(key: .AutoOpenCapturedURL) as? Bool ?? false
        autoOpenQRCodeURL = Preferences.getValue(key: .AutoOpenQRCodeURL) as? Bool ?? false
        autoOpenProvidedURL = Preferences.getValue(key: .AutoOpenProvidedURL) as? String ?? ""
        autoOpenProvidedURLAddNewLine = Preferences.getValue(key: .AutoOpenProvidedURLAddNewLine) as? Bool ?? true
        autoRunShortcut = Preferences.getValue(key: .AutoRunShortcut) as? String ?? ""
        if let storedArray = Preferences.getValue(key: .CustomWords) as? [String] {
            customWords = storedArray.joined(separator: ",")
        } else {
            customWords = Preferences.getValue(key: .CustomWords) as? String ?? ""
        }
        
        // Handle language preference - support both old enum rawValue and new language codes
        if let savedLanguage = Preferences.getValue(key: .RecongitionLanguage) as? String {
            // Check if it's an old enum rawValue (contains emoji)
            if savedLanguage.contains("🇺🇸") {
                recognitionLanguageCode = "en-US"
            } else if savedLanguage.contains("🇫🇷") {
                recognitionLanguageCode = "fr-FR"
            } else if savedLanguage.contains("🇮🇹") {
                recognitionLanguageCode = "it-IT"
            } else if savedLanguage.contains("🇩🇪") {
                recognitionLanguageCode = "de-DE"
            } else if savedLanguage.contains("🇪🇸") {
                recognitionLanguageCode = "es-ES"
            } else if savedLanguage.contains("🇵🇹") || savedLanguage.contains("Portuguese") {
                recognitionLanguageCode = "pt-BR"
            } else if savedLanguage.contains("🇨🇳") && savedLanguage.contains("Traditional") {
                recognitionLanguageCode = "zh-Hant"
            } else if savedLanguage.contains("🇨🇳") {
                recognitionLanguageCode = "zh-Hans"
            } else if savedLanguage.contains("🇰🇷") {
                recognitionLanguageCode = "ko-KR"
            } else if savedLanguage.contains("🇯🇵") {
                recognitionLanguageCode = "ja-JP"
            } else if savedLanguage.contains("🇺🇦") {
                recognitionLanguageCode = "uk-UA"
            } else if savedLanguage.contains("🇷🇺") {
                recognitionLanguageCode = "ru-RU"
            } else {
                // Already a proper language code
                recognitionLanguageCode = savedLanguage
            }
        } else {
            recognitionLanguageCode = "en-US"
        }
        
        automaticLanguageDetection = Preferences.getValue(key: .AutomaticLanguageDetection) as? Bool ?? false
        menuBarIcon = .Option1
        if let mbitem = Preferences.getValue(key: .MenuBarIcon) as? String {
            menuBarIcon = MenuBarIcon(rawValue: mbitem) ?? .Option1
        }
        optionQuickAction = .captureScreen
        if let optionQA = Preferences.getValue(key: .OptionQuickAction) as? String {
            optionQuickAction = InvocationMode(rawValue: optionQA) ?? .captureScreen
        }
        tesseractEnabled = Preferences.getValue(key: .TesseractEnabled) as? Bool ?? false
        tesseractLanguages = Preferences.getValue(key: .TesseractLanguages) as? [String] ?? ["eng"]
        tesseractPath = Preferences.getValue(key: .TesseractPath) as? String ?? ""
        includeBetaUpdates = Preferences.getValue(key: .IncludeBetaUpdates) as? Bool ?? false
        llmEnabled = Preferences.getValue(key: .LLMEnabled) as? Bool ?? false
        let ocrProvider = Preferences.getValue(key: .LLMOCRProvider) as? String ?? "OpenAI"
        llmOCRProvider = ocrProvider
        llmOCRCustomEndpoint = Preferences.getValue(key: .LLMOCRCustomEndpoint) as? String ?? ""
        let storedPostProcessProvider = Preferences.getValue(key: .LLMPostProcessProvider) as? String ?? "OpenAI"
        let postProcessProvider: String
        if storedPostProcessProvider == "Apple", #unavailable(macOS 26.0) {
            postProcessProvider = "OpenAI"
        } else {
            postProcessProvider = storedPostProcessProvider
        }
        llmPostProcessProvider = postProcessProvider
        llmPostProcessCustomEndpoint = Preferences.getValue(key: .LLMPostProcessCustomEndpoint) as? String ?? ""
        // Keys and models live per provider; older versions kept one plain-text key and
        // one model per feature, so move those first (issue #120).
        if BundleIdentifiers.isCLI {
            // The CLI never calls a language model. Reading the app's keychain items from a
            // differently signed binary would prompt for keychain access on every run.
            llmOCRAPIKey = ""
            llmPostProcessAPIKey = ""
        } else {
            Preferences.migrateLegacyLLMSettings(apiKeyStore: apiKeyStore)
            llmOCRAPIKey = Preferences.readAPIKey(from: apiKeyStore, feature: .ocr, provider: ocrProvider)
            llmPostProcessAPIKey = Preferences.readAPIKey(from: apiKeyStore, feature: .postProcess, provider: postProcessProvider)
        }
        llmOCRModel = Preferences.storedModel(feature: .ocr, provider: ocrProvider)
        llmPostProcessModel = Preferences.storedModel(feature: .postProcess, provider: postProcessProvider)
        llmEnableOCR = Preferences.getValue(key: .LLMEnableOCR) as? Bool ?? false
        llmEnablePostProcessing = Preferences.getValue(key: .LLMEnablePostProcessing) as? Bool ?? false
        llmOCRPrompt = Preferences.getValue(key: .LLMOCRPrompt) as? String ?? "Extract all visible text from this image. Preserve the layout and formatting as much as possible. Return only the extracted text without any additional commentary."
        llmPostProcessPrompt = Preferences.getValue(key: .LLMPostProcessPrompt) as? String ?? "You are given OCR output that may contain errors. Please:\n1. Correct any obvious spelling or recognition errors\n2. Fix formatting issues (spacing, line breaks)\n3. Preserve the original structure and meaning\n4. Return only the corrected text without explanations\n\nOCR Text:\n{text}"
        llmFallbackToBuiltIn = Preferences.getValue(key: .LLMFallbackToBuiltIn) as? Bool ?? true
        captureHistoryEnabled = Preferences.getValue(key: .CaptureHistoryEnabled) as? Bool ?? true
        let storedMaxEntries = Preferences.getValue(key: .CaptureHistoryMaxEntries) as? Int ?? 100
        captureHistoryMaxEntries = Self.clampHistoryEntries(storedMaxEntries)
        tableDetectionEnabled = Preferences.getValue(key: .TableDetectionEnabled) as? Bool ?? false
        if let rawFormat = Preferences.getValue(key: .TableOutputFormat) as? String,
           let format = TableOutputFormat(rawValue: rawFormat) {
            tableOutputFormat = format
        } else {
            tableOutputFormat = .markdown
        }
        let storedInterval = Preferences.getValue(key: .WatchModePollingInterval) as? Double ?? 1.0
        watchModePollingInterval = Self.clampPollingInterval(storedInterval)
        if let rawOutputMode = Preferences.getValue(key: .WatchModeDefaultOutputMode) as? String,
           let outputMode = WatchOutputMode(rawValue: rawOutputMode) {
            watchModeDefaultOutputMode = outputMode
        } else {
            watchModeDefaultOutputMode = .appendToClipboard
        }
        freezeScreenDuringSelection = Preferences.getValue(key: .FreezeScreenDuringSelection) as? Bool ?? true
    }

    static func removeAll() {
        userDefaults.removePersistentDomain(forName: suiteName)
        do {
            try shared.apiKeyStore.removeAll()
        } catch {
            logger.error("Failed to remove LLM API keys from the keychain: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func setValue(value: Any?, key: PreferencesKeys) {
        userDefaults.setValue(value, forKey: key.rawValue)
    }

    private static func getValue(key: PreferencesKeys) -> Any? {
        userDefaults.value(forKey: key.rawValue)
    }

    private static func removeValue(key: PreferencesKeys) {
        userDefaults.removeObject(forKey: key.rawValue)
    }

    // MARK: - LLM credentials and models, per provider (issue #120)

    private func provider(for feature: LLMFeature) -> String {
        switch feature {
        case .ocr: return llmOCRProvider
        case .postProcess: return llmPostProcessProvider
        }
    }

    /// Swap the published key and model to the ones stored for the feature's current provider.
    private func loadLLMCredentials(for feature: LLMFeature) {
        isLoadingLLMCredentials = true
        defer { isLoadingLLMCredentials = false }
        let provider = provider(for: feature)
        let key = Self.readAPIKey(from: apiKeyStore, feature: feature, provider: provider)
        let model = Self.storedModel(feature: feature, provider: provider)
        switch feature {
        case .ocr:
            llmOCRAPIKey = key
            llmOCRModel = model
        case .postProcess:
            llmPostProcessAPIKey = key
            llmPostProcessModel = model
        }
    }

    private func storeLLMAPIKey(_ key: String, feature: LLMFeature) {
        guard !isLoadingLLMCredentials else { return }
        let provider = provider(for: feature)
        do {
            try apiKeyStore.setKey(key, feature: feature, provider: provider)
        } catch {
            Self.logger.error("Failed to store the \(feature.rawValue, privacy: .public) API key for \(provider, privacy: .public) in the keychain: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func storeLLMModel(_ model: String, feature: LLMFeature) {
        guard !isLoadingLLMCredentials else { return }
        Self.storeModel(model, feature: feature, provider: provider(for: feature))
    }

    /// The model to start with for a provider that has none configured yet. Custom servers
    /// and Apple name their own models, so they start empty.
    public static func defaultModel(for provider: String) -> String {
        LLMProviderType(rawValue: provider)?.defaultModel ?? ""
    }

    static func modelsKey(for feature: LLMFeature) -> PreferencesKeys {
        feature == .ocr ? .LLMOCRModels : .LLMPostProcessModels
    }

    static func storedModel(feature: LLMFeature, provider: String, defaults: UserDefaults = userDefaults) -> String {
        let models = defaults.dictionary(forKey: modelsKey(for: feature).rawValue) as? [String: String] ?? [:]
        guard let model = models[provider] else { return defaultModel(for: provider) }
        // Resolve obsolete hosted IDs on read. Custom endpoints can reuse the same names.
        switch (provider, model) {
        case ("OpenAI", "gpt-4.1-mini"), ("OpenAI", "gpt-4.1-mini-2025-04-14"),
             ("OpenAI", "gpt-4-turbo"), ("OpenAI", "gpt-4"),
             ("Anthropic", "claude-sonnet-4-5-20250929"), ("Anthropic", "claude-sonnet-4-5"),
             ("Anthropic", "claude-sonnet-4-20250514"):
            return defaultModel(for: provider)
        default:
            return model
        }
    }

    static func storeModel(_ model: String, feature: LLMFeature, provider: String, defaults: UserDefaults = userDefaults) {
        var models = defaults.dictionary(forKey: modelsKey(for: feature).rawValue) as? [String: String] ?? [:]
        models[provider] = model
        defaults.set(models, forKey: modelsKey(for: feature).rawValue)
    }

    /// The stored key, or an empty string. A keychain failure is logged and treated as
    /// "no key" so the app keeps running; the provider then reports a missing key.
    static func readAPIKey(from store: APIKeyStore, feature: LLMFeature, provider: String) -> String {
        do {
            return try store.key(feature: feature, provider: provider) ?? ""
        } catch {
            logger.error("Failed to read the \(feature.rawValue, privacy: .public) API key for \(provider, privacy: .public) from the keychain: \(error.localizedDescription, privacy: .public)")
            return ""
        }
    }

    /// Which provider a key from the single legacy field belongs to.
    ///
    /// The legacy field was shared by every provider, so a user who entered an OpenAI or
    /// Anthropic key and then selected Custom had that key sent to the custom server. A
    /// hosted provider that is currently selected owns the key. Under Custom or Apple the
    /// key's prefix identifies its real owner; a key with no known prefix stays with the
    /// current provider, since the user may have entered it for that server on purpose.
    static func inferredProvider(forLegacyKey key: String, currentProvider: String) -> String {
        guard currentProvider == "Custom" || currentProvider == "Apple" else {
            return currentProvider
        }
        if key.hasPrefix("sk-ant-") {
            return "Anthropic"
        }
        if key.hasPrefix("sk-") {
            return "OpenAI"
        }
        return currentProvider
    }

    /// Move each feature's legacy plain-text API key into the keychain and its single model
    /// name into the per-provider table. The legacy values are removed once moved; a
    /// keychain failure keeps the legacy key in place so the next launch retries.
    static func migrateLegacyLLMSettings(defaults: UserDefaults = userDefaults, apiKeyStore: APIKeyStore) {
        for feature in LLMFeature.allCases {
            let providerKey: PreferencesKeys = feature == .ocr ? .LLMOCRProvider : .LLMPostProcessProvider
            let legacyAPIKeyKey: PreferencesKeys = feature == .ocr ? .LLMOCRAPIKey : .LLMPostProcessAPIKey
            let legacyModelKey: PreferencesKeys = feature == .ocr ? .LLMOCRModel : .LLMPostProcessModel
            let provider = defaults.string(forKey: providerKey.rawValue) ?? "OpenAI"

            if let legacyKey = defaults.string(forKey: legacyAPIKeyKey.rawValue) {
                let owner = inferredProvider(forLegacyKey: legacyKey, currentProvider: provider)
                do {
                    if !legacyKey.isEmpty, try apiKeyStore.key(feature: feature, provider: owner) == nil {
                        try apiKeyStore.setKey(legacyKey, feature: feature, provider: owner)
                    }
                    defaults.removeObject(forKey: legacyAPIKeyKey.rawValue)
                } catch {
                    logger.error("Failed to move the \(feature.rawValue, privacy: .public) API key for \(owner, privacy: .public) into the keychain; keeping the legacy value for the next launch: \(error.localizedDescription, privacy: .public)")
                }
            }

            if let legacyModel = defaults.string(forKey: legacyModelKey.rawValue) {
                let models = defaults.dictionary(forKey: modelsKey(for: feature).rawValue) as? [String: String] ?? [:]
                if !legacyModel.isEmpty, models[provider] == nil {
                    storeModel(legacyModel, feature: feature, provider: provider, defaults: defaults)
                }
                defaults.removeObject(forKey: legacyModelKey.rawValue)
            }
        }
    }
}
