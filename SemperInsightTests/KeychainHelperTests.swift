import XCTest
@testable import SemperInsight

final class KeychainHelperTests: XCTestCase {

    private let testProvider = AIProviderType.openai

    override func tearDown() {
        // Clean up test keys
        try? KeychainHelper.deleteAPIKey(for: testProvider)
        super.tearDown()
    }

    func testSaveThenReadReturnsSameKey() throws {
        let key = "sk-test-\(UUID().uuidString)"
        try KeychainHelper.saveAPIKey(key, for: testProvider)

        let retrieved = KeychainHelper.getAPIKey(for: testProvider)
        XCTAssertEqual(retrieved, key)
    }

    func testReadForNonExistentProviderReturnsNil() {
        // Ensure clean state
        try? KeychainHelper.deleteAPIKey(for: testProvider)

        let result = KeychainHelper.getAPIKey(for: testProvider)
        XCTAssertNil(result)
    }

    func testSaveEmptyStringReturnsNil() throws {
        try KeychainHelper.saveAPIKey("", for: testProvider)

        let result = KeychainHelper.getAPIKey(for: testProvider)
        XCTAssertNil(result, "Empty string should be treated as nil")
    }

    func testDeleteThenReadReturnsNil() throws {
        try KeychainHelper.saveAPIKey("some-key", for: testProvider)
        try KeychainHelper.deleteAPIKey(for: testProvider)

        let result = KeychainHelper.getAPIKey(for: testProvider)
        XCTAssertNil(result)
    }

    func testSaveTwiceUpdatesKey() throws {
        try KeychainHelper.saveAPIKey("first-key", for: testProvider)
        try KeychainHelper.saveAPIKey("second-key", for: testProvider)

        let result = KeychainHelper.getAPIKey(for: testProvider)
        XCTAssertEqual(result, "second-key", "Second save should update the existing key")
    }
}
