import XCTest
@testable import NitsCore

final class UpdateCheckTests: XCTestCase {
    private func outcome(_ body: String, status: Int = 200, current: String = "0.9.0") async -> UpdateCheck.Outcome {
        await UpdateCheck { _ in (Data(body.utf8), status) }.run(current: current)
    }

    func testVersionsCompareByNumber() throws {
        func version(_ text: String) throws -> AppVersion { try XCTUnwrap(AppVersion(text), text) }
        XCTAssertLessThan(try version("0.9.0"), try version("0.10.0"))
        XCTAssertLessThan(try version("0.9.9"), try version("v1"))
        XCTAssertLessThan(try version("1.2"), try version("1.2.1"))
        XCTAssertEqual(try version("v1.2"), try version("1.2.0"))
        for text in ["", "v", "1.", ".1", "1..2", "1.2-beta", "vv1", "1.2.3.4.5", "1/../2", "1.2\n", "１.２", "-1", "9999999"] {
            XCTAssertNil(AppVersion(text), text)
        }
    }

    func testANewerReleaseIsOfferedWithItsOwnPageWhateverTheAnswerLinksTo() async {
        let outcome = await outcome(#"{"tag_name": "v0.10.0", "html_url": "https://example.com/"}"#)
        XCTAssertEqual(outcome, .available(
            version: "0.10.0", page: URL(string: "https://github.com/yamadashy/dispsync/releases/tag/v0.10.0")!))
    }

    func testTheSameOrAnOlderReleaseIsNotOffered() async {
        for tag in ["v0.9.0", "0.9", "0.8.12"] {
            let outcome = await outcome(#"{"tag_name": "\#(tag)"}"#)
            XCTAssertEqual(outcome, .latest, tag)
        }
    }

    func testNotFoundMeansNoReleaseYet() async {
        let outcome = await outcome(#"{"message": "Not Found"}"#, status: 404)
        XCTAssertEqual(outcome, .noRelease)
    }

    func testAnythingElseIsAFailure() async {
        let good = #"{"tag_name": "v1.0.0"}"#
        for (body, status) in [
            ("", 200), ("<html>", 200), ("[]", 200), ("{}", 200), (#"{"tag_name": 1}"#, 200),
            (#"{"tag_name": "nightly"}"#, 200), (#"{"tag_name": "1.0/../../evil"}"#, 200), (good, 403), (good, 500), (good, 0),
        ] {
            let outcome = await outcome(body, status: status)
            XCTAssertEqual(outcome, .failed, "\(status) \(body)")
        }
        let unknownVersion = await outcome(good, current: "")
        XCTAssertEqual(unknownVersion, .failed)
        let offline = await UpdateCheck { _ in throw URLError(.notConnectedToInternet) }.run(current: "0.9.0")
        XCTAssertEqual(offline, .failed)
    }

    func testTheRequestTellsNothingAboutTheMac() {
        let request = UpdateCheck.request
        XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/yamadashy/dispsync/releases/latest")
        XCTAssertEqual(request.allHTTPHeaderFields, [
            "Accept": "application/vnd.github+json", "User-Agent": "update-check", "Accept-Language": "en",
        ])
    }
}
