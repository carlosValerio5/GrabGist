import Foundation

/// Where GrabGist.app and the `grabgist` CLI keep settings, so both behave the same.
public enum SettingsStore {
    public static let domain = "dev.grabgist.GrabGist"
    static let key = "engineSettings"

    /// The app reads its own domain; anything else (the CLI, tests) reads the app's.
    public static func userDefaults() -> UserDefaults {
        if Bundle.main.bundleIdentifier == domain { return .standard }
        return UserDefaults(suiteName: domain) ?? .standard
    }

    public static func load(from defaults: UserDefaults = userDefaults()) -> EngineSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(EngineSettings.self, from: data)
        else { return .default }
        return settings
    }

    public static func save(_ settings: EngineSettings, to defaults: UserDefaults = userDefaults()) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}
