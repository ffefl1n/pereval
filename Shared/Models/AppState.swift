import Foundation

/// Persisted user selection (written to `state.json` in the App Group).
struct AppState: Codable, Equatable, Sendable {
    var activeSubscriptionID: String?
    var activeProfileID: String?

    init(activeSubscriptionID: String? = nil, activeProfileID: String? = nil) {
        self.activeSubscriptionID = activeSubscriptionID
        self.activeProfileID = activeProfileID
    }
}
