import Foundation
import Observation

enum Language: String, Codable, CaseIterable {
    case simplified = "zh-Hans"
    case traditional = "zh-Hant"
    case english = "en"
    case japanese = "ja"

    var name: String {
        switch self {
        case .simplified: "简体中文"
        case .traditional: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        }
    }

    static func preferred(_ identifiers: [String]) -> Language {
        for identifier in identifiers {
            let language = Locale.Language(identifier: identifier)
            switch language.languageCode?.identifier {
            case "zh": return language.script?.identifier == "Hant" ? .traditional : .simplified
            case "ja": return .japanese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    static let system = preferred(Locale.preferredLanguages)
    static var current: Language { LanguageSettings.shared.selection ?? system }
    var locale: Locale { Locale(identifier: rawValue) }

    private static let bundles = Dictionary(uniqueKeysWithValues: allCases.compactMap { language -> (Language, Bundle)? in
        guard let resources = Bundle.main.resourceURL,
              let bundle = Bundle(url: resources.appendingPathComponent(language.rawValue + ".lproj")) else { return nil }
        return (language, bundle)
    })

    func text(_ key: String) -> String {
        Self.bundles[self]?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

@Observable final class LanguageSettings {
    static let shared = LanguageSettings()
    var selection = UserDefaults.standard.string(forKey: "interfaceLanguage").flatMap(Language.init(rawValue:)) {
        didSet { UserDefaults.standard.set(selection?.rawValue, forKey: "interfaceLanguage") }
    }
}

func tr(_ key: String, _ values: String...) -> String {
    let format = Language.current.text(key)
    return values.isEmpty ? format : String(format: format, arguments: values)
}

func quantity(_ key: String, _ count: Int) -> String {
    tr(count == 1 && Language.current == .english ? key + ".one" : key, String(count))
}

extension Checklist {
    func categoryName(_ key: String) -> String {
        let title = tr(key)
        if title != key || Language.current == .simplified { return title }
        return categoryNames?[key]?[Language.current.rawValue] ?? title
    }
}

extension Date {
    func localDate(_ date: Date.FormatStyle.DateStyle = .abbreviated, time: Date.FormatStyle.TimeStyle = .standard) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: Language.current.locale))
    }
}
