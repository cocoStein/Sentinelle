import Foundation

public enum GuardState: String, Equatable, Sendable {
    case off
    case arming
    case guarding
    case alertCheck
    case watchingAfterFirstAlert
    case watchingComplete
}

public enum GuardEvent: Equatable, Sendable {
    case turnOn
    case armingElapsed
    case movementSensed
    case lidOpened
    case alertCheckElapsed(macUnlocked: Bool)
    case repeatCheckElapsed(movementStillHappening: Bool)
    case unlocked
}

public enum GuardEffect: Equatable, Sendable {
    case holdAwake
    case releaseAwake
    case startDetection
    case stopDetection
    case scheduleArming
    case scheduleAlertCheck
    case scheduleRepeatCheck
    case cancelTimers
    case sendFirstAlert
    case sendSecondAlert
}

public struct GuardTiming: Equatable, Sendable {
    public var armingDelay: TimeInterval
    public var alertCheckDelay: TimeInterval
    public var repeatDelay: TimeInterval

    public init(
        armingDelay: TimeInterval = 10,
        alertCheckDelay: TimeInterval = 10,
        repeatDelay: TimeInterval = 30
    ) {
        self.armingDelay = armingDelay
        self.alertCheckDelay = alertCheckDelay
        self.repeatDelay = repeatDelay
    }
}

/// Pure arming / detection / alert state machine. No hardware, timers, or Messages.
public struct GuardStateMachine: Equatable, Sendable {
    public private(set) var state: GuardState
    public let timing: GuardTiming

    public init(timing: GuardTiming = GuardTiming(), state: GuardState = .off) {
        self.timing = timing
        self.state = state
    }

    public mutating func handle(_ event: GuardEvent) -> [GuardEffect] {
        switch (state, event) {
        case (.off, .turnOn):
            state = .arming
            return [.holdAwake, .scheduleArming]

        case (.arming, .armingElapsed):
            state = .guarding
            return [.startDetection]

        case (.guarding, .movementSensed), (.guarding, .lidOpened):
            state = .alertCheck
            return [.scheduleAlertCheck]

        case (.alertCheck, .alertCheckElapsed(let macUnlocked)):
            if macUnlocked {
                return disarm()
            }
            state = .watchingAfterFirstAlert
            return [.sendFirstAlert, .scheduleRepeatCheck]

        case (.watchingAfterFirstAlert, .repeatCheckElapsed(let stillMoving)):
            state = .watchingComplete
            return stillMoving ? [.sendSecondAlert] : []

        case (_, .unlocked) where state != .off:
            return disarm()

        default:
            return []
        }
    }

    private mutating func disarm() -> [GuardEffect] {
        let shouldStopDetection = state != .arming && state != .off
        state = .off
        var effects: [GuardEffect] = [.cancelTimers, .releaseAwake]
        if shouldStopDetection {
            effects.insert(.stopDetection, at: 0)
        }
        return effects
    }
}
