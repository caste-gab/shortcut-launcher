import Foundation

/// The language of the app. The texts in the code are the Italian ones: they are also the keys
/// of the files in Resources, one folder for each language.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    /// Follows the languages chosen in macOS.
    case automatic
    case english = "en"
    case italian = "it"
    case spanish = "es"

    public static let key = "appLanguage"
    /// English comes first because it is used when macOS prefers none of the others.
    public static let supported = ["en", "it", "es"]

    public var id: String { rawValue }

    /// Every language is written in its own words, so it can be recognized from any other.
    public var title: String {
        switch self {
        case .automatic: tr("Automatica")
        case .english: "English"
        case .italian: "Italiano"
        case .spanish: "Español"
        }
    }

    public static func value(from defaults: UserDefaults) -> AppLanguage {
        defaults.string(forKey: key).flatMap(AppLanguage.init) ?? .automatic
    }

    public func code(preferences: [String]) -> String {
        guard self == .automatic else { return rawValue }
        return Bundle.preferredLocalizations(from: Self.supported, forPreferences: preferences).first ?? "en"
    }

    /// Saves the choice. The panels and buttons drawn by macOS follow it from the next launch.
    public func save(to defaults: UserDefaults) {
        let system = defaults.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? []
        defaults.set(rawValue, forKey: Self.key)
        if self == .automatic {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([rawValue] + system.filter { $0 != rawValue }, forKey: "AppleLanguages")
        }
    }

    static func bundle(for code: String) -> Bundle? {
        Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
    }
}

/// The text in the language of the app. Every text the user can read goes through here:
/// LocalizationChecks looks for the ones that do not.
public func tr(_ text: String.LocalizationValue) -> String {
    translate(text, to: currentLanguageCode())
}

public func currentLanguageCode() -> String {
    let defaults = UserDefaults.standard
    return AppLanguage.value(from: defaults)
        .code(preferences: defaults.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages)
}

public func translate(_ text: String.LocalizationValue, to code: String, in resources: Bundle = .main) -> String {
    let bundle = resources.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
    return String(localized: text, bundle: bundle ?? resources)
}

/// The same text in every language of the app, to recognize what was saved in another one.
public func everyTranslation(of key: String) -> Set<String> {
    Set(AppLanguage.supported.compactMap { AppLanguage.bundle(for: $0) }
        .map { $0.localizedString(forKey: key, value: key, table: nil) } + [key])
}
