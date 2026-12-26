import Foundation
import MacMotionGuardCore

/// User settings for Sentinelle. Secrets stay in their own 600-mode files.
struct SentinelleSettings: Equatable {
    var alertMessage: String
    var armingWaitSeconds: Double
    var alertWaitSeconds: Double
    var repeatWaitSeconds: Double
    var launchAtLogin: Bool
    var notifyWhenGuardStarts: Bool

    static let `default` = SentinelleSettings(
        alertMessage: AlertMessage.defaultText,
        armingWaitSeconds: 10,
        alertWaitSeconds: 10,
        repeatWaitSeconds: 30,
        launchAtLogin: false,
        notifyWhenGuardStarts: true
    )

    var timing: GuardTiming {
        GuardTiming(
            armingDelay: armingWaitSeconds,
            alertCheckDelay: alertWaitSeconds,
            repeatDelay: repeatWaitSeconds
        )
    }
}

enum WaitLimits {
    static let minimum = 1.0
    static let maximum = 300.0

    static func sanitized(_ value: Double, fallback: Double) -> Double {
        guard value.isFinite, value >= minimum, value <= maximum else { return fallback }
        return value
    }

    static func isAllowed(_ value: Double) -> Bool {
        value.isFinite && value >= minimum && value <= maximum
    }
}

/// Loads and saves settings under ~/Library/Application Support/Sentinelle/.
final class SettingsStore {
    static let shared = SettingsStore()

    let supportDirectory: URL
    private let fileManager: FileManager

    init(
        supportDirectory: URL = SettingsStore.defaultSupportDirectory(),
        fileManager: FileManager = .default
    ) {
        self.supportDirectory = supportDirectory
        self.fileManager = fileManager
    }

    static func defaultSupportDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Sentinelle", isDirectory: true)
    }

    var settingsURL: URL {
        supportDirectory.appendingPathComponent("settings.json")
    }

    var tokenURL: URL {
        supportDirectory.appendingPathComponent("telegram-bot-token")
    }

    var chatIdURL: URL {
        supportDirectory.appendingPathComponent("telegram-chat-id")
    }

    func load() -> SentinelleSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? JSONDecoder().decode(StoredSettings.self, from: data)
        else {
            return .default
        }
        return decoded.asSettings()
    }

    func save(_ settings: SentinelleSettings) throws {
        try ensureSupportDirectory()
        let stored = StoredSettings(settings)
        let data = try JSONEncoder.pretty.encode(stored)
        try writeFile(data, to: settingsURL, mode: 0o600)
    }

    func hasSavedToken() -> Bool {
        readSecret(at: tokenURL) != nil
    }

    func savedToken() -> String? {
        readSecret(at: tokenURL)
    }

    /// Writes a new token. An empty value keeps the saved token.
    func saveTokenIfProvided(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try writeSecret(trimmed, to: tokenURL)
    }

    func savedChatId() -> String? {
        readSecret(at: chatIdURL)
    }

    func saveChatId(_ chatId: String) throws {
        try writeSecret(chatId, to: chatIdURL)
    }

    func isChatConnected() -> Bool {
        savedChatId() != nil
    }

    private func ensureSupportDirectory() throws {
        try fileManager.createDirectory(
            at: supportDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: supportDirectory.path)
    }

    private func readSecret(at url: URL) -> String? {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func writeSecret(_ value: String, to url: URL) throws {
        try ensureSupportDirectory()
        guard let data = value.appending("\n").data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try writeFile(data, to: url, mode: 0o600)
    }

    /// Writes through a 600-mode temp file so the secret is never briefly world-readable.
    private func writeFile(_ data: Data, to url: URL, mode: Int) throws {
        let temp = url.appendingPathExtension("tmp")
        if fileManager.fileExists(atPath: temp.path) {
            try fileManager.removeItem(at: temp)
        }
        guard fileManager.createFile(
            atPath: temp.path,
            contents: data,
            attributes: [.posixPermissions: mode]
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if fileManager.fileExists(atPath: url.path) {
            _ = try fileManager.replaceItemAt(url, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: url)
        }
        try fileManager.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
}

private struct StoredSettings: Codable {
    var alertMessage: String
    var armingWaitSeconds: Double
    var alertWaitSeconds: Double
    var repeatWaitSeconds: Double
    var launchAtLogin: Bool?
    var notifyWhenGuardStarts: Bool?

    init(_ settings: SentinelleSettings) {
        alertMessage = settings.alertMessage
        armingWaitSeconds = settings.armingWaitSeconds
        alertWaitSeconds = settings.alertWaitSeconds
        repeatWaitSeconds = settings.repeatWaitSeconds
        launchAtLogin = settings.launchAtLogin
        notifyWhenGuardStarts = settings.notifyWhenGuardStarts
    }

    func asSettings() -> SentinelleSettings {
        let fallback = SentinelleSettings.default
        let message = AlertMessage.clampedBody(alertMessage)
        return SentinelleSettings(
            alertMessage: message,
            armingWaitSeconds: WaitLimits.sanitized(armingWaitSeconds, fallback: fallback.armingWaitSeconds),
            alertWaitSeconds: WaitLimits.sanitized(alertWaitSeconds, fallback: fallback.alertWaitSeconds),
            repeatWaitSeconds: WaitLimits.sanitized(repeatWaitSeconds, fallback: fallback.repeatWaitSeconds),
            launchAtLogin: launchAtLogin ?? fallback.launchAtLogin,
            notifyWhenGuardStarts: notifyWhenGuardStarts ?? fallback.notifyWhenGuardStarts
        )
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
