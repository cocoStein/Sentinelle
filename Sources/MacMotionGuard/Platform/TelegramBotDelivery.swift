import Foundation
import MacMotionGuardCore

/// Sends Telegram messages for Sentinelle.
/// Token and chat id are read from ~/Library/Application Support/Sentinelle/.
final class TelegramBotDelivery: AlertDelivering {
    var onFailure: ((String) -> Void)?
    var onAccepted: (() -> Void)?
    var shouldRetry: (() -> Bool)?

    private let calendar: Calendar
    private let locale: Locale
    private let session: URLSession
    private let store: SettingsStore
    private let clock: GuardClock
    private let maxAttempts = 3
    private let retryDelay: TimeInterval = 2

    init(
        calendar: Calendar = .current,
        locale: Locale = .current,
        session: URLSession = .shared,
        store: SettingsStore = .shared,
        clock: GuardClock = SystemGuardClock()
    ) {
        self.calendar = calendar
        self.locale = locale
        self.session = session
        self.store = store
        self.clock = clock
    }

    func sendMovingAlert(at date: Date) {
        let settings = store.load()
        let text = AlertMessage.moving(
            at: date,
            message: settings.alertMessage,
            calendar: calendar,
            locale: locale
        )
        guard AlertMessage.fitsTelegramLimit(message: settings.alertMessage, at: date, calendar: calendar, locale: locale) else {
            fail("Alert text is too long")
            return
        }
        send(text: text, countsAsAlert: true, allowRetry: true)
    }

    func sendGuardStarted(at date: Date) {
        let text = AlertMessage.guardStarted(at: date, calendar: calendar, locale: locale)
        send(text: text, countsAsAlert: false, allowRetry: true)
    }

    func sendTestAlert(at date: Date = Date(), completion: @escaping (Bool) -> Void) {
        let settings = store.load()
        let text = AlertMessage.moving(
            at: date,
            message: settings.alertMessage,
            calendar: calendar,
            locale: locale
        )
        guard AlertMessage.fitsTelegramLimit(message: settings.alertMessage, at: date, calendar: calendar, locale: locale) else {
            completion(false)
            return
        }
        send(text: text, countsAsAlert: false, allowRetry: true, completion: completion)
    }

    /// Confirms Telegram accepts the token. Does not log the request URL.
    func verifyToken(_ token: String, completion: @escaping (TokenCheck) -> Void) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.missing)
            return
        }
        guard let url = apiURL(token: trimmed, method: "getMe") else {
            completion(.rejected)
            return
        }
        session.dataTask(with: url) { data, response, error in
            if error != nil {
                completion(.unreachable)
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || Self.responseRejectedToken(data) {
                completion(.rejected)
                return
            }
            completion(Self.responseOK(data) ? .accepted : .rejected)
        }.resume()
    }

    func verifySavedToken(completion: @escaping (TokenCheck) -> Void) {
        guard let token = store.savedToken() else {
            completion(.missing)
            return
        }
        verifyToken(token, completion: completion)
    }

    /// Calls getUpdates and saves the latest private chat id.
    func connect(completion: @escaping (Result<String, ConnectError>) -> Void) {
        guard let token = store.savedToken() else {
            completion(.failure(.tokenMissing))
            return
        }
        verifyToken(token) { check in
            switch check {
            case .missing:
                completion(.failure(.tokenMissing))
            case .rejected:
                completion(.failure(.tokenRejected))
            case .unreachable:
                completion(.failure(.tokenUnreachable))
            case .accepted:
                self.resolvePrivateChatId(token: token) { outcome in
                    switch outcome {
                    case .chat(let chatId):
                        do {
                            try self.store.saveChatId(chatId)
                            completion(.success(chatId))
                        } catch {
                            completion(.failure(.saveFailed))
                        }
                    case .missing:
                        completion(.failure(.chatMissing))
                    case .tokenRejected:
                        completion(.failure(.tokenRejected))
                    }
                }
            }
        }
    }

    enum TokenCheck {
        case accepted
        case missing
        case rejected
        case unreachable
    }

    enum ConnectError: Error {
        case tokenMissing
        case tokenRejected
        case tokenUnreachable
        case chatMissing
        case saveFailed
    }

    private func send(
        text: String,
        countsAsAlert: Bool,
        allowRetry: Bool,
        attempt: Int = 1,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard text.utf16.count <= AlertMessage.telegramTextLimit else {
            fail("Alert text is too long")
            completion?(false)
            return
        }
        guard let token = store.savedToken() else {
            fail("Telegram token missing")
            completion?(false)
            return
        }
        guard let chatId = store.savedChatId() else {
            fail("Telegram chat missing")
            completion?(false)
            return
        }
        postMessage(
            token: token,
            chatId: chatId,
            text: text,
            countsAsAlert: countsAsAlert,
            allowRetry: allowRetry,
            attempt: attempt,
            completion: completion
        )
    }

    private func postMessage(
        token: String,
        chatId: String,
        text: String,
        countsAsAlert: Bool,
        allowRetry: Bool,
        attempt: Int,
        completion: ((Bool) -> Void)?
    ) {
        guard let url = apiURL(token: token, method: "sendMessage") else {
            fail("Telegram send failed")
            completion?(false)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "chat_id": chatId,
            "text": text
        ])

        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let accepted = error == nil && status == 200 && Self.responseOK(data)
            if accepted {
                DispatchQueue.main.async {
                    if countsAsAlert {
                        self.onAccepted?()
                    }
                    completion?(true)
                }
                return
            }

            NSLog("Sentinelle: Telegram send failed")
            let canRetry = allowRetry
                && attempt < self.maxAttempts
                && (self.shouldRetry?() ?? true)
            if canRetry {
                _ = self.clock.schedule(after: self.retryDelay) { [weak self] in
                    self?.send(
                        text: text,
                        countsAsAlert: countsAsAlert,
                        allowRetry: allowRetry,
                        attempt: attempt + 1,
                        completion: completion
                    )
                }
                return
            }
            self.fail("Telegram send failed")
            completion?(false)
        }.resume()
    }

    private enum ChatLookup {
        case chat(String)
        case missing
        case tokenRejected
    }

    private func resolvePrivateChatId(token: String, completion: @escaping (ChatLookup) -> Void) {
        guard let url = apiURL(token: token, method: "getUpdates") else {
            completion(.tokenRejected)
            return
        }
        session.dataTask(with: url) { data, response, error in
            if error != nil {
                completion(.missing)
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || Self.responseRejectedToken(data) {
                completion(.tokenRejected)
                return
            }
            if let chatId = Self.latestPrivateChatId(from: data) {
                completion(.chat(chatId))
            } else {
                completion(.missing)
            }
        }.resume()
    }

    private func apiURL(token: String, method: String) -> URL? {
        URL(string: "https://api.telegram.org/bot\(token)/\(method)")
    }

    private func fail(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onFailure?(message)
        }
    }

    private static func responseOK(_ data: Data?) -> Bool {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return json["ok"] as? Bool == true
    }

    private static func responseRejectedToken(_ data: Data?) -> Bool {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        if json["ok"] as? Bool == true { return false }
        let code = json["error_code"] as? Int
        return code == 401 || code == 404
    }

    private static func latestPrivateChatId(from data: Data?) -> String? {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["ok"] as? Bool == true,
              let updates = json["result"] as? [[String: Any]]
        else { return nil }

        var found: String?
        for update in updates {
            let message = (update["message"] as? [String: Any])
                ?? (update["edited_message"] as? [String: Any])
            let member = (update["my_chat_member"] as? [String: Any])
                ?? (update["chat_member"] as? [String: Any])
            let chat = (message?["chat"] as? [String: Any])
                ?? (member?["chat"] as? [String: Any])
            guard let chat, chat["type"] as? String == "private" else { continue }
            if let id = chat["id"] as? Int {
                found = String(id)
            } else if let id = chat["id"] as? Int64 {
                found = String(id)
            } else if let id = chat["id"] as? NSNumber {
                found = id.stringValue
            }
        }
        return found
    }
}
