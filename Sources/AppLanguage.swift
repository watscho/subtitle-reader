import Foundation

enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case russian = "ru"

    private static let preferenceKey = "subtitleReaderInterfaceLanguage"

    var title: String { self == .english ? "English" : "Русский" }
    var locale: Locale { Locale(identifier: rawValue) }
    var scriptPattern: String { self == .english ? "[A-Za-z]" : "[А-Яа-яЁё]" }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        if let value = defaults.string(forKey: preferenceKey), let language = Self(rawValue: value) {
            return language
        }
        return Locale.preferredLanguages.first?.hasPrefix("ru") == true ? .russian : .english
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
    }

    func text(_ english: String, _ russian: String) -> String {
        self == .english ? english : russian
    }
}

struct BilingualText: LocalizedError {
    let english: String
    let russian: String

    init(_ english: String, _ russian: String) {
        self.english = english
        self.russian = russian
    }

    var errorDescription: String? { english }
    func localized(in language: AppLanguage) -> String { language.text(english, russian) }
}
