import Foundation

final class GifSettingsStore {
    private let defaults: UserDefaults
    private let settingsKey = "video_to_gif_editor_settings_v1"
    private let legacySettingsKey = "mp4_to_gif_editor_settings_v1"
    private let subscriptionKey = "video_to_gif_subscription_state_v1"
    private let legacySubscriptionKey = "mp4_to_gif_subscription_state_v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadDraftSettings() -> GifDraftSettings {
        let data = defaults.data(forKey: settingsKey) ?? defaults.data(forKey: legacySettingsKey)
        guard let data,
              let settings = try? JSONDecoder().decode(GifDraftSettings.self, from: data)
        else {
            return .default
        }

        return settings
    }

    func saveDraftSettings(_ settings: GifDraftSettings) {
        guard let data = try? JSONEncoder().encode(settings) else {
            return
        }
        defaults.set(data, forKey: settingsKey)
    }

    func loadEntitlements() -> SubscriptionEntitlementState {
        let data = defaults.data(forKey: subscriptionKey) ?? defaults.data(forKey: legacySubscriptionKey)
        guard let data,
              let state = try? JSONDecoder().decode(SubscriptionEntitlementState.self, from: data)
        else {
            return SubscriptionEntitlementState()
        }
        return state
    }

    func saveEntitlements(_ state: SubscriptionEntitlementState) {
        guard let data = try? JSONEncoder().encode(state) else {
            return
        }
        defaults.set(data, forKey: subscriptionKey)
    }
}
