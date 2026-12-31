import Foundation

/// The language of the app, as macOS keeps it: `AppleLanguages` in the app's own defaults domain.
/// System Settings > Language & Region > Applications writes the same key.
public enum LanguageChoice: String, CaseIterable {
    case system
    case english = "en"
    case japanese = "ja"

    private static let localizations = [english.rawValue, japanese.rawValue]

    /// `override` is the app's own list, nil when it follows the system.
    public init(override: [String]?) {
        guard let override, !override.isEmpty else {
            self = .system
            return
        }
        // A language the app does not have shows as the one that is used instead.
        self = LanguageChoice(rawValue: Self.localization(override: override, system: [])) ?? .system
    }

    /// The translation to use: "en" or "ja".
    public static func localization(override: [String]?, system: [String]) -> String {
        let wanted = override.flatMap { $0.isEmpty ? nil : $0 } ?? system
        return Bundle.preferredLocalizations(from: localizations, forPreferences: wanted).first ?? english.rawValue
    }
}

public struct LanguagePreference {
    private static let key = "AppleLanguages"
    private let defaults: UserDefaults
    private let domain: String

    /// `defaults` must write to `domain`.
    public init(defaults: UserDefaults, domain: String) {
        self.defaults = defaults
        self.domain = domain
    }

    /// Reads this domain only, because every domain inherits the system's list.
    public var override: [String]? {
        defaults.persistentDomain(forName: domain)?[Self.key] as? [String]
    }

    public func save(_ choice: LanguageChoice) {
        if choice == .system {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set([choice.rawValue], forKey: Self.key)
        }
    }
}
