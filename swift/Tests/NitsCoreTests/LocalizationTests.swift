import XCTest

final class LocalizationTests: XCTestCase {
    private func strings(_ language: String) throws -> [String: String] {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Resources/\(language).lproj/Localizable.strings").standardized
        let list = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
        return try XCTUnwrap(list as? [String: String])
    }

    /// The format specifiers of a string, such as %@ and %lld.
    private func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%(\d+\$)?(@|lld|d|f|%)/#).map { String($0.output.0) }.sorted()
    }

    func testBothLanguagesHaveTheSameKeysAndPlaceholders() throws {
        let english = try strings("en")
        let japanese = try strings("ja")
        XCTAssertFalse(english.isEmpty)
        XCTAssertEqual(Set(english.keys).symmetricDifference(japanese.keys), [])
        for (key, value) in english {
            XCTAssertEqual(placeholders(value), placeholders(key), key)
            XCTAssertEqual(japanese[key].map(placeholders), placeholders(key), key)
        }
    }
}
