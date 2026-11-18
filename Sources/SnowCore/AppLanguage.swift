import Foundation

/// A language the app's own words can be shown in.
public enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case arabic = "ar"

    /// Arabic reads from right to left, so menus and windows are laid out mirrored.
    public var isRightToLeft: Bool { self == .arabic }

    /// What the user picked in Settings.
    public enum Preference: String, CaseIterable, Sendable {
        /// Follow the Mac's own language.
        case system
        case english
        case arabic
    }

    /// The language to use.
    ///
    /// - Parameter systemLanguages: The Mac's preferred languages, most preferred first (for example `["ar-SA", "en-GB"]`).
    public static func resolve(_ preference: Preference, systemLanguages: [String]) -> AppLanguage {
        switch preference {
        case .english: return .english
        case .arabic: return .arabic
        case .system:
            // The first of the user's languages that the app speaks; English if none of them is.
            for tag in systemLanguages {
                let code = tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
                if let language = AppLanguage(rawValue: code) { return language }
            }
            return .english
        }
    }
}
