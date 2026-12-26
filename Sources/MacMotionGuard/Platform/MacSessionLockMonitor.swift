import AppKit
import CoreGraphics
import Foundation
import MacMotionGuardCore

/// Tracks lock, screensaver, and successful unlock.
final class MacSessionLockMonitor: SessionLockSensing {
    var onUnlocked: (() -> Void)?

    private var logic = SessionLockLogic()
    private var observers: [NSObjectProtocol] = []
    private var started = false

    var isUnlocked: Bool {
        logic.isUnlocked
    }

    func start() {
        guard !started else { return }
        started = true
        refresh()

        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.logic.screenDidLock()
        })
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if self.logic.screenDidUnlock(refreshed: Self.readSnapshot()) {
                self.onUnlocked?()
            }
        })
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screensaver.didstart"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.logic.screensaverDidStart()
        })
        observers.append(distributed.addObserver(
            forName: Notification.Name("com.apple.screensaver.didstop"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // Screensaver ending is not an unlock unless the Mac is actually unlocked.
            if self.logic.screensaverDidStop(refreshed: Self.readSnapshot()) {
                self.onUnlocked?()
            }
        })
    }

    func stop() {
        let distributed = DistributedNotificationCenter.default()
        observers.forEach { distributed.removeObserver($0) }
        observers.removeAll()
        started = false
    }

    func refresh() {
        logic.refresh(Self.readSnapshot())
    }

    static func readSnapshot() -> SessionSnapshot {
        let lock = readScreenLocked()
        return SessionSnapshot(
            screenLocked: lock.locked,
            screensaverRunning: readScreensaverRunning(),
            lockStateKnown: lock.known
        )
    }

    /// Missing `CGSSessionScreenIsLocked` is normal while unlocked.
    /// A missing session dictionary is unknown and must not count as unlocked.
    static func readScreenLocked() -> (locked: Bool, known: Bool) {
        guard let values = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return (locked: true, known: false)
        }
        if let locked = values["CGSSessionScreenIsLocked"] as? Bool {
            return (locked: locked, known: true)
        }
        if let locked = values["CGSSessionScreenIsLocked"] as? NSNumber {
            return (locked: locked.boolValue, known: true)
        }
        return (locked: false, known: true)
    }

    static func readScreensaverRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.ScreenSaver.Engine"
        }
    }
}
