import Foundation

package enum AppLanguage {
    // The main bundle caches its language at launch. Use a language-specific
    // resource bundle after a change, including when removing an override.
    private static let lock = NSLock()
    private static var active = Bundle.main
    package static var bundle: Bundle { lock.withLock { active } }

    package static func select(_ choice: String) {
        let defaults = UserDefaults.standard
        let preferences: [String]
        if choice == "system" {
            defaults.removeObject(forKey: "AppleLanguages")
            preferences = defaults.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] ?? ["en"]
        } else {
            defaults.set([choice], forKey: "AppleLanguages")
            preferences = [choice]
        }
        let code = Bundle.preferredLocalizations(from: ["en", "zh-Hans"], forPreferences: preferences).first ?? "en"
        let resources = Bundle.main.url(forResource: code, withExtension: "lproj").flatMap(Bundle.init(url:))
        lock.withLock { active = resources ?? .main }
    }
}

extension String {
    // Route the app's single-argument localized strings through the current bundle.
    package init(localized key: String.LocalizationValue) {
        self.init(localized: key, bundle: AppLanguage.bundle)
    }
}
