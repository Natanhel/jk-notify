import Foundation

/// User-configurable settings, persisted in UserDefaults. Kept deliberately small.
public struct Settings: Codable, Equatable, Sendable {
    public var opacity: Double            // floating-window opacity (0.3...1.0)
    public var pollIntervalSeconds: Int   // how often watched jobs refresh
    public var soundEnabled: Bool         // play the "Ting" on completion
    public var soundName: String          // which system sound is the success "Ting"
    public var notifyOnlyFailures: Bool   // only alert on failed/unstable/aborted
    public var alwaysOnByDefault: Bool    // pin the window above other apps on launch
    public var opaqueOnHover: Bool        // jump to 100% opacity while the mouse is over the panel

    public init(opacity: Double = 1.0,
                pollIntervalSeconds: Int = 5,
                soundEnabled: Bool = true,
                soundName: String = "Glass",
                notifyOnlyFailures: Bool = false,
                alwaysOnByDefault: Bool = false,
                opaqueOnHover: Bool = true) {
        self.opacity = opacity
        self.pollIntervalSeconds = pollIntervalSeconds
        self.soundEnabled = soundEnabled
        self.soundName = soundName
        self.notifyOnlyFailures = notifyOnlyFailures
        self.alwaysOnByDefault = alwaysOnByDefault
        self.opaqueOnHover = opaqueOnHover
    }

    /// Tolerant decoding: any key missing from older persisted data falls back to its
    /// default, so adding a setting never wipes the rest of the user's saved choices.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Settings.default
        opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? fallback.opacity
        pollIntervalSeconds = try container.decodeIfPresent(Int.self, forKey: .pollIntervalSeconds) ?? fallback.pollIntervalSeconds
        soundEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? fallback.soundEnabled
        soundName = try container.decodeIfPresent(String.self, forKey: .soundName) ?? fallback.soundName
        notifyOnlyFailures = try container.decodeIfPresent(Bool.self, forKey: .notifyOnlyFailures) ?? fallback.notifyOnlyFailures
        alwaysOnByDefault = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnByDefault) ?? fallback.alwaysOnByDefault
        opaqueOnHover = try container.decodeIfPresent(Bool.self, forKey: .opaqueOnHover) ?? fallback.opaqueOnHover
    }

    public static let `default` = Settings()

    /// Allowed poll intervals (seconds), surfaced as a picker in the UI.
    public static let pollIntervalChoices = [3, 5, 10, 30, 60]
    public static let minOpacity = 0.3
    public static let maxOpacity = 1.0

    /// Clamp values into valid ranges (guards against corrupt/old persisted data).
    public func normalized() -> Settings {
        var s = self
        s.opacity = Swift.min(Swift.max(opacity, Settings.minOpacity), Settings.maxOpacity)
        if !Settings.pollIntervalChoices.contains(pollIntervalSeconds) { s.pollIntervalSeconds = 5 }
        if s.soundName.trimmingCharacters(in: .whitespaces).isEmpty { s.soundName = "Glass" }
        return s
    }
}

/// Persists `Settings` to UserDefaults (one JSON blob).
public struct SettingsStore {
    private let defaults: UserDefaults
    private let key = "jk-notify.settings"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> Settings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(Settings.self, from: data)
        else { return .default }
        return decoded.normalized()
    }

    public func save(_ settings: Settings) {
        let normalized = settings.normalized()
        if let data = try? JSONEncoder().encode(normalized) {
            defaults.set(data, forKey: key)
        }
    }
}
