import Foundation

/// A version such as 0.10.0, compared number by number.
public struct AppVersion: Comparable {
    private let numbers: [Int]
    /// Without a leading v.
    public let text: String

    /// Takes nothing but up to four numbers with dots, and a leading v, so that it is safe in a URL.
    public init?(_ text: String) {
        guard text.wholeMatch(of: #/v?[0-9]{1,6}(\.[0-9]{1,6}){0,3}/#) != nil else { return nil }
        self.text = text.hasPrefix("v") ? String(text.dropFirst()) : text
        var numbers = self.text.split(separator: ".").compactMap { Int($0) }
        // 1.2 is the same as 1.2.0.
        while numbers.last == 0 { numbers.removeLast() }
        self.numbers = numbers
    }

    public static func == (a: Self, b: Self) -> Bool { a.numbers == b.numbers }
    public static func < (a: Self, b: Self) -> Bool { a.numbers.lexicographicallyPrecedes(b.numbers) }
}

/// Asks GitHub for the newest published release. Downloads and installs nothing.
public struct UpdateCheck {
    public enum Outcome: Equatable {
        case latest
        case available(version: String, page: URL)
        case noRelease
        case failed
    }

    /// Returns the body and the HTTP status.
    public typealias Loader = (URLRequest) async throws -> (Data, Int)

    private let load: Loader

    public init(load: @escaping Loader = UpdateCheck.loadFromGitHub) { self.load = load }

    public func run(current: String) async -> Outcome {
        struct Release: Decodable { let tag_name: String }
        guard let current = AppVersion(current), let (data, status) = try? await load(Self.request) else { return .failed }
        if status == 404 { return .noRelease }
        guard status == 200, let tag = (try? JSONDecoder().decode(Release.self, from: data))?.tag_name,
              let newest = AppVersion(tag) else { return .failed }
        guard newest > current else { return .latest }
        // Built from the checked tag. An address in the answer is not trusted.
        let page = URL(string: "https://github.com/yamadashy/dispsync/releases/tag/\(tag)")!
        return .available(version: newest.text, page: page)
    }

    /// The headers replace those that would tell the system's version and languages.
    static let request: URLRequest = {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/yamadashy/dispsync/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("update-check", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }()

    public static func loadFromGitHub(_ request: URLRequest) async throws -> (Data, Int) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
