import Foundation

/// Alert text: the configured message, plus the time. Default remains that the Mac is moving.
public enum AlertMessage {
    public static let defaultText = "The Mac is moving."
    /// Telegram sendMessage accepts at most 4096 characters.
    public static let telegramTextLimit = 4096

    public static func moving(
        at date: Date,
        message: String = defaultText,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let body = normalizedBody(message)
        return "\(body) \(formattedTime(at: date, calendar: calendar, locale: locale))"
    }

    public static func normalizedBody(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultText : trimmed
    }

    public static func fitsTelegramLimit(
        message: String,
        at date: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> Bool {
        moving(at: date, message: message, calendar: calendar, locale: locale).utf16.count <= telegramTextLimit
    }

    public static func maxBodyLength(
        at date: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> Int {
        let suffix = " \(formattedTime(at: date, calendar: calendar, locale: locale))"
        return max(1, telegramTextLimit - suffix.utf16.count)
    }

    public static func clampedBody(
        _ message: String,
        at date: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let body = normalizedBody(message)
        let limit = maxBodyLength(at: date, calendar: calendar, locale: locale)
        if body.utf16.count <= limit { return body }
        var end = body.startIndex
        var used = 0
        while end < body.endIndex {
            let next = body.index(after: end)
            let piece = body[end..<next].utf16.count
            if used + piece > limit { break }
            used += piece
            end = next
        }
        let clamped = String(body[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        return clamped.isEmpty ? defaultText : clamped
    }

    private static func formattedTime(
        at date: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    public static func guardStarted(
        at date: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return "Guard is on. \(formatter.string(from: date))"
    }
}
