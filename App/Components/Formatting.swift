import Foundation

enum DisplayFormat {
    static func bytes(_ value: Int64) -> String {
        guard value > 0 else { return "0 Б" }
        if value < 1024 { return "\(value) Б" }

        let formatter = ByteCountFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.countStyle = .binary
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.isAdaptive = true
        formatter.includesUnit = true
        return formatter.string(fromByteCount: value)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond >= 1 else { return "0 Б/с" }
        return "\(bytes(Int64(bytesPerSecond)))/с"
    }

    /// Session timer as HH:MM:SS.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, secs)
    }

    static func dateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    /// Traffic summary from subscription-userinfo.
    static func trafficSummary(_ info: SubscriptionUserInfo) -> String {
        guard !info.isUnlimited else { return "Лимит не указан сервером" }
        return "Осталось \(bytes(info.remaining)) из \(bytes(info.total))"
    }

    /// Expiry summary with Russian pluralization and an urgency flag.
    static func expirySummary(_ info: SubscriptionUserInfo) -> (text: String, isUrgent: Bool) {
        guard let expire = info.expire else {
            return ("Срок действия не указан", false)
        }

        let dateText = day(expire)
        guard let days = info.daysUntilExpire else {
            return ("Действует до \(dateText)", false)
        }

        if days < 0 {
            return ("Истекла \(daysText(abs(days))) назад · \(dateText)", true)
        }
        if days == 0 {
            return ("Истекает сегодня · \(dateText)", true)
        }

        let mod10 = days % 10
        let mod100 = days % 100
        let word: String
        if mod10 == 1 && mod100 != 11 {
            word = "день"
        } else if (2...4).contains(mod10) && !(12...14).contains(mod100) {
            word = "дня"
        } else {
            word = "дней"
        }
        return ("Осталось \(days) \(word) · \(dateText)", days <= 3)
    }

    private static func daysText(_ days: Int) -> String {
        let mod10 = days % 10
        let mod100 = days % 100
        if mod10 == 1 && mod100 != 11 { return "\(days) день" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(days) дня" }
        return "\(days) дней"
    }
}
