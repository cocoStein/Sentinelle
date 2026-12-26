import Foundation

public struct SessionSnapshot: Equatable, Sendable {
    public var screenLocked: Bool
    public var screensaverRunning: Bool
    /// False when the session dictionary could not be read. Unknown is not unlocked.
    public var lockStateKnown: Bool

    public init(screenLocked: Bool, screensaverRunning: Bool, lockStateKnown: Bool = true) {
        self.screenLocked = screenLocked
        self.screensaverRunning = screensaverRunning
        self.lockStateKnown = lockStateKnown
    }

    /// Unlocked means interactive use: lock state is known, not locked, and not showing the screensaver.
    public var isUnlocked: Bool {
        lockStateKnown && !screenLocked && !screensaverRunning
    }
}

/// Pure lock / screensaver rules. Screensaver ending is not an unlock unless
/// the refreshed session is actually unlocked.
public struct SessionLockLogic: Equatable, Sendable {
    public private(set) var snapshot: SessionSnapshot

    public init(snapshot: SessionSnapshot = SessionSnapshot(screenLocked: false, screensaverRunning: false)) {
        self.snapshot = snapshot
    }

    public var isUnlocked: Bool { snapshot.isUnlocked }

    public mutating func refresh(_ snapshot: SessionSnapshot) {
        self.snapshot = snapshot
    }

    public mutating func screenDidLock() {
        snapshot.screenLocked = true
    }

    public mutating func screensaverDidStart() {
        snapshot.screensaverRunning = true
    }

    /// Returns `true` only when this unlock notification leaves the Mac actually unlocked.
    public mutating func screenDidUnlock(refreshed: SessionSnapshot) -> Bool {
        let wasUnlocked = snapshot.isUnlocked
        snapshot = refreshed
        return !wasUnlocked && snapshot.isUnlocked
    }

    /// Screensaver stop never disarms by itself. Disarm only if the Mac is actually unlocked.
    public mutating func screensaverDidStop(refreshed: SessionSnapshot) -> Bool {
        let wasUnlocked = snapshot.isUnlocked
        snapshot = refreshed
        return !wasUnlocked && snapshot.isUnlocked
    }
}
