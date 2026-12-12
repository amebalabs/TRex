import XCTest

@testable import TRexCore

/// Issue #120: one API key field was shared by every provider, so a key entered for OpenAI
/// or Anthropic was forwarded to a Custom endpoint, and keys sat in UserDefaults as plain
/// text. Keys now live in the keychain and keys and models are kept per provider.
final class LLMCredentialTests: XCTestCase {
    private var store: APIKeyStore!

    /// Preferences persist to the shared UserDefaults suite; snapshot every key these tests
    /// touch and restore it so the developer's settings and pending migration survive.
    private let sharedKeys: [Preferences.PreferencesKeys] = [
        .LLMOCRProvider, .LLMPostProcessProvider,
        .LLMOCRAPIKey, .LLMPostProcessAPIKey,
        .LLMOCRModel, .LLMPostProcessModel,
        .LLMOCRModels, .LLMPostProcessModels,
    ]
    private var sharedSnapshot: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        store = APIKeyStore(service: "com.ameba.TRex.tests.\(UUID().uuidString)")
        for key in sharedKeys {
            if let value = Preferences.userDefaults.object(forKey: key.rawValue) {
                sharedSnapshot[key.rawValue] = value
            }
        }
    }

    override func tearDownWithError() throws {
        for key in sharedKeys {
            if let value = sharedSnapshot[key.rawValue] {
                Preferences.userDefaults.set(value, forKey: key.rawValue)
            } else {
                Preferences.userDefaults.removeObject(forKey: key.rawValue)
            }
        }
        try store.removeAll()
        store = nil
        try super.tearDownWithError()
    }

    private func makeThrowawayDefaults() throws -> UserDefaults {
        let suite = "com.ameba.TRex.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        return defaults
    }

    // MARK: - Unit: provider inference and defaults

    func testHostedProviderOwnsItsLegacyKey() {
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "anything", currentProvider: "OpenAI"), "OpenAI")
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "sk-ant-x", currentProvider: "OpenAI"), "OpenAI")
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "sk-x", currentProvider: "Anthropic"), "Anthropic")
    }

    func testLegacyKeyUnderCustomIsReturnedToItsRealOwner() {
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "sk-ant-api03-abc", currentProvider: "Custom"), "Anthropic")
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "sk-proj-abc", currentProvider: "Custom"), "OpenAI")
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "sk-ant-api03-abc", currentProvider: "Apple"), "Anthropic")
        XCTAssertEqual(Preferences.inferredProvider(forLegacyKey: "openrouter-token", currentProvider: "Custom"), "Custom")
    }

    func testRetiredModelResolutionIsProviderSpecific() throws {
        let defaults = try makeThrowawayDefaults()
        for feature in LLMFeature.allCases {
            Preferences.storeModel("gpt-4.1-mini", feature: feature, provider: "OpenAI", defaults: defaults)
            Preferences.storeModel("claude-sonnet-4-5-20250929", feature: feature, provider: "Anthropic", defaults: defaults)
            Preferences.storeModel("gpt-4.1-mini", feature: feature, provider: "Custom", defaults: defaults)
            XCTAssertEqual(Preferences.storedModel(feature: feature, provider: "OpenAI", defaults: defaults), "gpt-6-luna")
            XCTAssertEqual(Preferences.storedModel(feature: feature, provider: "Anthropic", defaults: defaults), "claude-sonnet-5-5")
            XCTAssertEqual(Preferences.storedModel(feature: feature, provider: "Custom", defaults: defaults), "gpt-4.1-mini")
            Preferences.storeModel("gpt-5.2", feature: feature, provider: "OpenAI", defaults: defaults)
            XCTAssertEqual(Preferences.storedModel(feature: feature, provider: "OpenAI", defaults: defaults), "gpt-5.2")
        }
    }

    func testDefaultModelsPerProvider() {
        XCTAssertEqual(Preferences.defaultModel(for: "OpenAI"), "gpt-6-luna")
        XCTAssertFalse(Preferences.defaultModel(for: "Anthropic").isEmpty)
        XCTAssertTrue(Preferences.defaultModel(for: "Anthropic").hasPrefix("claude-"))
        XCTAssertEqual(Preferences.defaultModel(for: "Custom"), "")
        XCTAssertEqual(Preferences.defaultModel(for: "Apple"), "")
    }

    // MARK: - Integration: migration out of UserDefaults

    func testLegacyKeyMovesIntoKeychainForItsProvider() throws {
        let defaults = try makeThrowawayDefaults()
        defaults.set("OpenAI", forKey: Preferences.PreferencesKeys.LLMOCRProvider.rawValue)
        defaults.set("sk-legacy", forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue)
        defaults.set("Anthropic", forKey: Preferences.PreferencesKeys.LLMPostProcessProvider.rawValue)
        defaults.set("sk-ant-legacy", forKey: Preferences.PreferencesKeys.LLMPostProcessAPIKey.rawValue)

        Preferences.migrateLegacyLLMSettings(defaults: defaults, apiKeyStore: store)

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-legacy")
        XCTAssertEqual(try store.key(feature: .postProcess, provider: "Anthropic"), "sk-ant-legacy")
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue), "Plain-text key must be removed")
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMPostProcessAPIKey.rawValue), "Plain-text key must be removed")
    }

    /// The reported bug: an OpenAI key entered earlier, then Custom selected. The key must
    /// end up under OpenAI, and Custom must start with no key.
    func testLegacyHostedKeyUnderCustomIsNotGivenToTheCustomEndpoint() throws {
        let defaults = try makeThrowawayDefaults()
        defaults.set("Custom", forKey: Preferences.PreferencesKeys.LLMOCRProvider.rawValue)
        defaults.set("sk-proj-legacy", forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue)

        Preferences.migrateLegacyLLMSettings(defaults: defaults, apiKeyStore: store)

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-proj-legacy")
        XCTAssertNil(try store.key(feature: .ocr, provider: "Custom"))
    }

    func testMigrationKeepsAnExistingKeychainKey() throws {
        let defaults = try makeThrowawayDefaults()
        defaults.set("OpenAI", forKey: Preferences.PreferencesKeys.LLMOCRProvider.rawValue)
        defaults.set("sk-legacy", forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue)
        try store.setKey("sk-already-migrated", feature: .ocr, provider: "OpenAI")

        Preferences.migrateLegacyLLMSettings(defaults: defaults, apiKeyStore: store)

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-already-migrated")
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue))
    }

    func testLegacyModelMovesIntoThePerProviderTable() throws {
        let defaults = try makeThrowawayDefaults()
        defaults.set("Anthropic", forKey: Preferences.PreferencesKeys.LLMOCRProvider.rawValue)
        defaults.set("claude-legacy", forKey: Preferences.PreferencesKeys.LLMOCRModel.rawValue)
        defaults.set("OpenAI", forKey: Preferences.PreferencesKeys.LLMPostProcessProvider.rawValue)
        defaults.set("gpt-legacy", forKey: Preferences.PreferencesKeys.LLMPostProcessModel.rawValue)

        Preferences.migrateLegacyLLMSettings(defaults: defaults, apiKeyStore: store)

        XCTAssertEqual(Preferences.storedModel(feature: .ocr, provider: "Anthropic", defaults: defaults), "claude-legacy")
        XCTAssertEqual(Preferences.storedModel(feature: .postProcess, provider: "OpenAI", defaults: defaults), "gpt-legacy")
        XCTAssertEqual(Preferences.storedModel(feature: .ocr, provider: "OpenAI", defaults: defaults), "gpt-6-luna",
                       "Other providers keep their default model")
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMOCRModel.rawValue))
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMPostProcessModel.rawValue))
    }

    func testMigrationWithoutLegacyValuesChangesNothing() throws {
        let defaults = try makeThrowawayDefaults()
        defaults.set("OpenAI", forKey: Preferences.PreferencesKeys.LLMOCRProvider.rawValue)

        Preferences.migrateLegacyLLMSettings(defaults: defaults, apiKeyStore: store)

        XCTAssertNil(try store.key(feature: .ocr, provider: "OpenAI"))
        XCTAssertNil(defaults.object(forKey: Preferences.PreferencesKeys.LLMOCRModels.rawValue))
    }

    // MARK: - Integration: switching providers in Preferences

    @MainActor
    func testSwitchingProviderSwapsKeyAndModel() throws {
        let preferences = Preferences(apiKeyStore: store)

        preferences.llmOCRProvider = "OpenAI"
        preferences.llmOCRAPIKey = "sk-openai-test"
        preferences.llmOCRModel = "gpt-test"

        preferences.llmOCRProvider = "Custom"
        XCTAssertEqual(preferences.llmOCRAPIKey, "", "Custom must not inherit the OpenAI key")
        XCTAssertEqual(preferences.llmOCRModel, "", "Custom must not inherit the OpenAI model")
        preferences.llmOCRAPIKey = "custom-token"
        preferences.llmOCRModel = "llama3.2"

        preferences.llmOCRProvider = "OpenAI"
        XCTAssertEqual(preferences.llmOCRAPIKey, "sk-openai-test")
        XCTAssertEqual(preferences.llmOCRModel, "gpt-test")

        preferences.llmOCRProvider = "Custom"
        XCTAssertEqual(preferences.llmOCRAPIKey, "custom-token")
        XCTAssertEqual(preferences.llmOCRModel, "llama3.2")

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-openai-test")
        XCTAssertEqual(try store.key(feature: .ocr, provider: "Custom"), "custom-token")
        XCTAssertNil(Preferences.userDefaults.object(forKey: Preferences.PreferencesKeys.LLMOCRAPIKey.rawValue),
                     "Keys must not be written to UserDefaults")
    }

    @MainActor
    func testKeysAreKeptPerFeature() throws {
        let preferences = Preferences(apiKeyStore: store)

        preferences.llmOCRProvider = "OpenAI"
        preferences.llmPostProcessProvider = "OpenAI"
        preferences.llmOCRAPIKey = "sk-ocr"
        preferences.llmPostProcessAPIKey = "sk-post"

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-ocr")
        XCTAssertEqual(try store.key(feature: .postProcess, provider: "OpenAI"), "sk-post")
    }

    @MainActor
    func testClearingTheFieldRemovesTheKeychainItem() throws {
        let preferences = Preferences(apiKeyStore: store)
        preferences.llmOCRProvider = "Anthropic"
        preferences.llmOCRAPIKey = "sk-ant-test"
        XCTAssertEqual(try store.key(feature: .ocr, provider: "Anthropic"), "sk-ant-test")

        preferences.llmOCRAPIKey = ""

        XCTAssertNil(try store.key(feature: .ocr, provider: "Anthropic"))
    }

    // MARK: - End to end: the configuration handed to the provider layer

    /// With Custom selected, the configuration must carry Custom's own (absent) key, not the
    /// OpenAI key stored alongside it.
    @MainActor
    func testConfigurationSendsOnlyTheSelectedProvidersKey() throws {
        let preferences = Preferences(apiKeyStore: store)
        preferences.llmOCRProvider = "OpenAI"
        preferences.llmOCRAPIKey = "sk-openai-test"
        preferences.llmOCRModel = "gpt-test"
        preferences.llmPostProcessProvider = "Anthropic"
        preferences.llmPostProcessAPIKey = "sk-ant-test"

        preferences.llmOCRProvider = "Custom"
        let customConfiguration = TRex.makeLLMConfiguration(from: preferences)
        XCTAssertEqual(customConfiguration.ocrProvider, .custom)
        XCTAssertNil(customConfiguration.ocrAPIKey)
        XCTAssertEqual(customConfiguration.ocrModel, "")
        XCTAssertEqual(customConfiguration.postProcessProvider, .anthropic)
        XCTAssertEqual(customConfiguration.postProcessAPIKey, "sk-ant-test")

        preferences.llmOCRProvider = "OpenAI"
        let openAIConfiguration = TRex.makeLLMConfiguration(from: preferences)
        XCTAssertEqual(openAIConfiguration.ocrAPIKey, "sk-openai-test")
        XCTAssertEqual(openAIConfiguration.ocrModel, "gpt-test")
    }
}
