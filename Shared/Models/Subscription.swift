import Foundation

/// Parsed `subscription-userinfo` header:
/// `upload=123; download=456; total=789; expire=1790000000`
struct SubscriptionUserInfo: Codable, Hashable, Sendable {
    var upload: Int64
    var download: Int64
    var total: Int64
    var expire: Date?

    init(upload: Int64 = 0, download: Int64 = 0, total: Int64 = 0, expire: Date? = nil) {
        self.upload = upload
        self.download = download
        self.total = total
        self.expire = expire
    }

    var used: Int64 { max(0, upload) + max(0, download) }
    var remaining: Int64 { total > 0 ? max(0, total - used) : 0 }
    var isUnlimited: Bool { total <= 0 }

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(used) / Double(total)))
    }

    var isExpired: Bool {
        guard let expire else { return false }
        return expire <= Date()
    }

    /// Whole days until `expire` (can be negative when the subscription has already expired).
    var daysUntilExpire: Int? {
        guard let expire else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: Date())
        let end = calendar.startOfDay(for: expire)
        return calendar.dateComponents([.day], from: start, to: end).day
    }
}

/// Metadata of a saved subscription. The heavy Xray configs live in separate files
/// (`profiles/<subscriptionID>/<profileID>.json`), never in this JSON.
struct Subscription: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var url: URL
    var title: String
    var updatedAt: Date
    var userInfo: SubscriptionUserInfo?
    var profileCount: Int
    var skippedCount: Int
    var updateIntervalHours: Int?
    var supportURL: String?
    var webPageURL: String?

    init(
        id: String,
        url: URL,
        title: String,
        updatedAt: Date,
        userInfo: SubscriptionUserInfo?,
        profileCount: Int,
        skippedCount: Int = 0,
        updateIntervalHours: Int? = nil,
        supportURL: String? = nil,
        webPageURL: String? = nil
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.updatedAt = updatedAt
        self.userInfo = userInfo
        self.profileCount = profileCount
        self.skippedCount = skippedCount
        self.updateIntervalHours = updateIntervalHours
        self.supportURL = supportURL
        self.webPageURL = webPageURL
    }

    var host: String {
        url.host ?? url.absoluteString
    }
}
