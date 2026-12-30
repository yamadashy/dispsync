import Foundation

/// The translation in use. It can change while the app runs, so every text goes through `tr`.
enum Localization {
    private(set) static var bundle = Bundle.main

    static func use(_ language: String) {
        bundle = Bundle.main.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? .main
    }
}

func tr(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: Localization.bundle)
}
