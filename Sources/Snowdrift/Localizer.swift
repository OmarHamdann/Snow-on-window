import AppKit
import SnowCore

/// Supplies the app's words in the language in use, English or Arabic.
///
/// The words live in two string tables, `en.lproj` and `ar.lproj`, inside the app. This object
/// holds whichever one is in use and can swap it while the app is running, so a change of
/// language in Settings shows at once without relaunching.
@MainActor
final class Localizer: ObservableObject {
    static let shared = Localizer()

    /// Posted after the language in use has changed, so menus and windows can put up the new words.
    static let didChangeNotification = Notification.Name("SnowdriftLanguageDidChange")

    @Published private(set) var language: AppLanguage = .english
    private var table: Bundle?
    private var hasLoaded = false

    var isRightToLeft: Bool { language.isRightToLeft }

    /// The Mac's own ways with dates, times and numbers, in the language in use: what the
    /// user chose in System Settings, but with the words of the app's language.
    var locale: Locale {
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language.rawValue)
        return Locale(components: components)
    }

    /// The way menus and windows should be laid out for the language in use.
    var layoutDirection: NSUserInterfaceLayoutDirection {
        isRightToLeft ? .rightToLeft : .leftToRight
    }

    /// Switches to the user's choice of language. Returns whether the language actually changed.
    @discardableResult
    func use(_ preference: AppLanguage.Preference) -> Bool {
        let wanted = AppLanguage.resolve(preference, systemLanguages: Locale.preferredLanguages)
        guard wanted != language || !hasLoaded else { return false }
        hasLoaded = true
        table = Bundle.main.path(forResource: wanted.rawValue, ofType: "lproj").flatMap { Bundle(path: $0) }
        language = wanted
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        return true
    }

    /// The words for `key` in the language in use.
    ///
    /// - Parameter english: The English wording, written at the call site so the code reads
    ///   naturally. It is also what is shown if the string tables cannot be found.
    func text(_ key: String, _ english: String) -> String {
        guard let table else { return english }
        let missing = "\u{1}"
        let found = table.localizedString(forKey: key, value: missing, table: nil)
        return found == missing ? english : found
    }
}

/// Shorthand for looking up the app's words.
@MainActor
enum L10n {
    static func text(_ key: String, _ english: String) -> String {
        Localizer.shared.text(key, english)
    }

    /// Words with a gap in them, filled in with `argument`.
    static func format(_ key: String, _ english: String, _ argument: String) -> String {
        String(format: text(key, english), argument)
    }

    /// Words with two gaps in them, filled in in the order the gaps come.
    static func format(_ key: String, _ english: String, _ first: String, _ second: String) -> String {
        String(format: text(key, english), first, second)
    }
}
