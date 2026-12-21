import Foundation
import Combine

enum AppLanguage:String,CaseIterable {
    case system, en, ru

    static func resolve(_ choice:Self, preferred:[String]) -> Self {
        guard choice == .system else { return choice }
        for tag in preferred {
            switch tag.lowercased().split(whereSeparator:{ $0 == "-" || $0 == "_" }).first {
            case "ru": return .ru
            case "en": return .en
            default: continue
            }
        }
        return .en
    }

    var name:String {
        switch self {
        case .system: return L("System", "Как в системе")
        case .en: return "English"
        case .ru: return "Русский"
        }
    }
}

// UI language never changes physical key codes, project data or DSP state.
final class LanguageSettings:ObservableObject {
    static let shared = LanguageSettings()
    private let defaults:UserDefaults
    private let key = "interfaceLanguage"
    @Published private(set) var choice:AppLanguage
    private(set) var resolved:AppLanguage
    var didChange:()->Void = {}

    init(_ defaults:UserDefaults = .standard) {
        self.defaults = defaults
        let value = AppLanguage(rawValue:defaults.string(forKey:key) ?? "") ?? .system
        choice = value
        resolved = AppLanguage.resolve(value, preferred:Locale.preferredLanguages)
    }

    func select(_ value:AppLanguage) {
        guard value != choice else { return }
        resolved = AppLanguage.resolve(value, preferred:Locale.preferredLanguages)
        defaults.set(value.rawValue, forKey:key)
        choice = value
        didChange()
    }
}

func L(_ english:String, _ russian:String) -> String {
    LanguageSettings.shared.resolved == .ru ? russian : english
}
