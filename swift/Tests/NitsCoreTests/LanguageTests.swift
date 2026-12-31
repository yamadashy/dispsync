import NitsCore
import XCTest

final class LanguageTests: XCTestCase {
    private let suite = "io.github.yamadashy.dispsync.language-tests"

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func testTheChoiceShowsTheOverride() {
        XCTAssertEqual(LanguageChoice(override: nil), .system)
        XCTAssertEqual(LanguageChoice(override: []), .system)
        XCTAssertEqual(LanguageChoice(override: ["ja"]), .japanese)
        // System Settings may add a region.
        XCTAssertEqual(LanguageChoice(override: ["ja-JP"]), .japanese)
        XCTAssertEqual(LanguageChoice(override: ["en-JP"]), .english)
        // Not translated, so English is what appears.
        XCTAssertEqual(LanguageChoice(override: ["fr-FR"]), .english)
    }

    func testTheOverrideWinsOverTheSystem() {
        XCTAssertEqual(LanguageChoice.localization(override: ["en"], system: ["ja-JP"]), "en")
        XCTAssertEqual(LanguageChoice.localization(override: nil, system: ["ja-JP", "en-JP"]), "ja")
        XCTAssertEqual(LanguageChoice.localization(override: [], system: ["ja-JP"]), "ja")
        XCTAssertEqual(LanguageChoice.localization(override: nil, system: ["fr-FR", "ja-JP"]), "ja")
        XCTAssertEqual(LanguageChoice.localization(override: nil, system: ["de-DE"]), "en")
    }

    func testSavingSetsAndRemovesTheKey() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let preference = LanguagePreference(defaults: defaults, domain: suite)
        XCTAssertNil(preference.override)
        preference.save(.japanese)
        XCTAssertEqual(preference.override, ["ja"])
        preference.save(.english)
        XCTAssertEqual(preference.override, ["en"])
        preference.save(.system)
        XCTAssertNil(preference.override)
    }
}
