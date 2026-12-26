import Foundation

/// Wall-clock time and delayed work. Tests inject a manual clock.
public protocol GuardClock: AnyObject {
    var now: Date { get }
    func schedule(after interval: TimeInterval, execute: @escaping () -> Void) -> GuardTimerToken
}

public protocol GuardTimerToken: AnyObject {
    func cancel()
}

public struct AccelerationSample: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var timestamp: Date

    public init(x: Double, y: Double, z: Double, timestamp: Date) {
        self.x = x
        self.y = y
        self.z = z
        self.timestamp = timestamp
    }
}

/// Physical-movement sensing. The app implementation talks to the Mac accelerometer.
public protocol MotionSensing: AnyObject {
    var isAvailable: Bool { get }
    var onSample: ((AccelerationSample) -> Void)? { get set }
    func probe() -> Bool
    func start()
    func stop()
}

/// Laptop lid open/close observation.
public protocol LidSensing: AnyObject {
    /// `true` closed, `false` open, `nil` when this Mac has no readable lid state.
    var isClosed: Bool? { get }
    var onLidOpened: (() -> Void)? { get set }
    func start()
    func stop()
}

/// Screen lock, screensaver, and successful unlock.
public protocol SessionLockSensing: AnyObject {
    /// Unlocked means the Mac is in interactive use: not locked and not showing the screensaver.
    var isUnlocked: Bool { get }
    var onUnlocked: (() -> Void)? { get set }
    func start()
    func stop()
    func refresh()
}

/// Keeps the Mac awake for the whole time guard mode is on.
public protocol AwakeAsserting: AnyObject {
    /// Returns true only when idle sleep is held and lid-close sleep is overridden.
    @discardableResult func holdAwake() -> Bool
    /// Re-applies the idle-sleep assertion and lid-close override.
    @discardableResult func refreshAwake() -> Bool
    func releaseAwake()
}

/// Delivers the moving alert. The MVP implementation sends a Telegram message to the user.
public protocol AlertDelivering: AnyObject {
    func sendMovingAlert(at date: Date)
    func sendGuardStarted(at date: Date)
}
