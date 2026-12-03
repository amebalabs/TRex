import XCTest

@testable import TRexCore

/// Exercises `APIKeyStore` against the real login keychain under a throwaway service name,
/// so nothing the app stores is read or modified.
final class APIKeyStoreTests: XCTestCase {
    private var store: APIKeyStore!

    override func setUp() {
        super.setUp()
        store = APIKeyStore(service: "com.ameba.TRex.tests.\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try store.removeAll()
        store = nil
        try super.tearDownWithError()
    }

    func testAccountNamesFeatureAndProvider() {
        XCTAssertEqual(APIKeyStore.account(feature: .ocr, provider: "OpenAI"), "ocr.OpenAI")
        XCTAssertEqual(APIKeyStore.account(feature: .postProcess, provider: "Custom"), "postProcess.Custom")
    }

    func testMissingKeyReadsAsNil() throws {
        XCTAssertNil(try store.key(feature: .ocr, provider: "OpenAI"))
    }

    func testStoredKeyRoundTripsAndUpdates() throws {
        try store.setKey("sk-first", feature: .ocr, provider: "OpenAI")
        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-first")

        try store.setKey("sk-second", feature: .ocr, provider: "OpenAI")
        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-second")
    }

    /// The whole point of the store: a key for one provider or feature is never visible
    /// under another.
    func testKeysAreIsolatedPerFeatureAndProvider() throws {
        try store.setKey("sk-openai", feature: .ocr, provider: "OpenAI")
        try store.setKey("sk-ant-anthropic", feature: .ocr, provider: "Anthropic")
        try store.setKey("post-openai", feature: .postProcess, provider: "OpenAI")

        XCTAssertEqual(try store.key(feature: .ocr, provider: "OpenAI"), "sk-openai")
        XCTAssertEqual(try store.key(feature: .ocr, provider: "Anthropic"), "sk-ant-anthropic")
        XCTAssertEqual(try store.key(feature: .postProcess, provider: "OpenAI"), "post-openai")
        XCTAssertNil(try store.key(feature: .ocr, provider: "Custom"))
        XCTAssertNil(try store.key(feature: .postProcess, provider: "Anthropic"))
    }

    func testEmptyKeyRemovesTheItem() throws {
        try store.setKey("sk-openai", feature: .ocr, provider: "OpenAI")
        try store.setKey("", feature: .ocr, provider: "OpenAI")

        XCTAssertNil(try store.key(feature: .ocr, provider: "OpenAI"))
    }

    func testRemoveKeyTolerateMissingItem() throws {
        XCTAssertNoThrow(try store.removeKey(feature: .ocr, provider: "OpenAI"))
    }

    func testRemoveAllClearsOnlyThisService() throws {
        let other = APIKeyStore(service: "com.ameba.TRex.tests.\(UUID().uuidString)")
        defer { try? other.removeAll() }
        try store.setKey("sk-openai", feature: .ocr, provider: "OpenAI")
        try store.setKey("post-openai", feature: .postProcess, provider: "OpenAI")
        try other.setKey("elsewhere", feature: .ocr, provider: "OpenAI")

        try store.removeAll()

        XCTAssertNil(try store.key(feature: .ocr, provider: "OpenAI"))
        XCTAssertNil(try store.key(feature: .postProcess, provider: "OpenAI"))
        XCTAssertEqual(try other.key(feature: .ocr, provider: "OpenAI"), "elsewhere")
    }

    func testKeychainErrorDescribesStatus() {
        let error = APIKeyStoreError.keychain(errSecItemNotFound)
        XCTAssertTrue(error.localizedDescription.contains("\(errSecItemNotFound)"))
    }
}
