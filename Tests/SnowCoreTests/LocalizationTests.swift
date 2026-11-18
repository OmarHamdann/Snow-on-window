import Foundation
import Testing
@testable import SnowCore

@Suite("AppLanguage")
struct AppLanguageTests {
    @Test func anExplicitChoiceWinsOverTheMacsLanguage() {
        #expect(AppLanguage.resolve(.arabic, systemLanguages: ["en-US"]) == .arabic)
        #expect(AppLanguage.resolve(.english, systemLanguages: ["ar-SA"]) == .english)
    }

    @Test func followingTheMacPicksItsFirstLanguageTheAppSpeaks() {
        #expect(AppLanguage.resolve(.system, systemLanguages: ["ar-JO", "en-GB"]) == .arabic)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["en-JO", "en", "fr", "ar"]) == .english)
        // French is not offered, so the next language in the user's list is used.
        #expect(AppLanguage.resolve(.system, systemLanguages: ["fr-FR", "ar", "en"]) == .arabic)
    }

    @Test func regionAndScriptAreIgnoredWhenMatching() {
        #expect(AppLanguage.resolve(.system, systemLanguages: ["ar"]) == .arabic)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["ar_EG"]) == .arabic)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["AR-ae"]) == .arabic)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["en-Latn-US"]) == .english)
    }

    @Test func aLanguageThatOnlyStartsWithTheSameLettersIsNotAMatch() {
        // "arn" is Mapuche and "enm" is Middle English; neither is Arabic or English.
        #expect(AppLanguage.resolve(.system, systemLanguages: ["arn", "ar"]) == .arabic)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["arn-CL"]) == .english)
    }

    @Test func englishIsUsedWhenNothingMatches() {
        #expect(AppLanguage.resolve(.system, systemLanguages: []) == .english)
        #expect(AppLanguage.resolve(.system, systemLanguages: ["ja-JP", "de"]) == .english)
        #expect(AppLanguage.resolve(.system, systemLanguages: [""]) == .english)
    }

    @Test func onlyArabicReadsRightToLeft() {
        #expect(AppLanguage.arabic.isRightToLeft)
        #expect(!AppLanguage.english.isRightToLeft)
    }
}

/// Checks the two tables of words against each other and against the code that uses them, so a
/// missing or misspelt entry is caught here rather than showing up as English in an Arabic menu.
@Suite("Localization tables")
struct LocalizationTableTests {
    /// The project folder, found from where this file sits: Tests/SnowCoreTests/ThisFile.swift.
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func table(_ language: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Support/Localization/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        let parsed = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(parsed as? [String: String])
    }

    /// Every `L10n.text("key", "English")` and `L10n.format("key", "English", …)` in the app's code.
    private static func usesInCode() throws -> [(key: String, english: String, file: String)] {
        let folder = root.appendingPathComponent("Sources/Snowdrift")
        let pattern = try NSRegularExpression(
            pattern: #"L10n\.(?:text|format)\(\s*"([^"\\]+)",\s*"((?:[^"\\]|\\.)*)""#
        )
        var uses: [(key: String, english: String, file: String)] = []
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            let whole = NSRange(source.startIndex..., in: source)
            for match in pattern.matches(in: source, range: whole) {
                guard let key = Range(match.range(at: 1), in: source),
                      let english = Range(match.range(at: 2), in: source) else { continue }
                uses.append((String(source[key]), String(source[english]), file.lastPathComponent))
            }
        }
        return uses
    }

    /// The gaps to be filled in, in order: "%@", "%d" and so on.
    private static func placeholders(in text: String) -> [String] {
        guard let pattern = try? NSRegularExpression(pattern: #"%(?:\d+\$)?[@dfs]"#) else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    @Test func bothLanguagesHaveExactlyTheSameEntries() throws {
        let english = try Self.table("en")
        let arabic = try Self.table("ar")
        #expect(!english.isEmpty)
        #expect(Set(english.keys).subtracting(arabic.keys).sorted() == [])
        #expect(Set(arabic.keys).subtracting(english.keys).sorted() == [])
    }

    @Test func noEntryIsEmpty() throws {
        for language in ["en", "ar"] {
            let empty = try Self.table(language).filter {
                $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            #expect(empty.keys.sorted() == [])
        }
    }

    @Test func theGapsToFillInMatchBetweenLanguages() throws {
        let english = try Self.table("en")
        let arabic = try Self.table("ar")
        for (key, text) in english {
            let wanted = Self.placeholders(in: text)
            let found = Self.placeholders(in: arabic[key] ?? "")
            #expect(wanted == found, "\(key): English has \(wanted), Arabic has \(found)")
        }
    }

    @Test func theArabicEntriesAreInArabic() throws {
        let arabic = try Self.table("ar")
        // The one entry that is English on purpose: the name of the English language, shown in English.
        let exceptions: Set<String> = ["language.english"]
        let arabicLetters = CharacterSet(charactersIn: "\u{0600}"..."\u{06FF}")
        let untranslated = arabic.filter { key, text in
            !exceptions.contains(key) && text.unicodeScalars.allSatisfy { !arabicLetters.contains($0) }
        }
        #expect(untranslated.keys.sorted() == [])
        #expect(arabic["language.english"] == "English")
    }

    @Test func everyStringTheCodeAsksForIsInBothTables() throws {
        let english = try Self.table("en")
        let arabic = try Self.table("ar")
        let uses = try Self.usesInCode()
        // A sanity check on the search itself: the app has well over fifty of these.
        #expect(uses.count > 50)

        for use in uses {
            #expect(english[use.key] != nil, "\(use.file) asks for \"\(use.key)\", which en.lproj lacks")
            #expect(arabic[use.key] != nil, "\(use.file) asks for \"\(use.key)\", which ar.lproj lacks")
        }
    }

    @Test func theEnglishWrittenInTheCodeMatchesTheEnglishTable() throws {
        // The code carries the English wording as a fallback. If the two drift apart, the app
        // would say one thing when run from the build folder and another when installed.
        let english = try Self.table("en")
        for use in try Self.usesInCode() {
            guard let inTable = english[use.key] else { continue }
            #expect(inTable == use.english, "\(use.file): \"\(use.key)\" is worded differently in code and table")
        }
    }

    @Test func noEntryIsLeftOverFromCodeThatHasGone() throws {
        let used = Set(try Self.usesInCode().map(\.key))
        let unused = Set(try Self.table("en").keys).subtracting(used)
        #expect(unused.sorted() == [])
    }

    @Test func theAppDeclaresBothLanguages() throws {
        let url = Self.root.appendingPathComponent("Support/Info.plist")
        let parsed = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let info = try #require(parsed as? [String: Any])
        #expect(info["CFBundleLocalizations"] as? [String] == ["en", "ar"])
        #expect(info["CFBundleIconFile"] as? String == "AppIcon")
        #expect(info["LSUIElement"] as? Bool == true)
    }
}
