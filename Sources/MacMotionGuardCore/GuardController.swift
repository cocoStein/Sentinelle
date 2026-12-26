import Foundation

/// Wires the state machine to clock, lock state, movement, awake assertion, and alert delivery.
public final class GuardController {
    public private(set) var machine: GuardStateMachine
    public var onStateChange: ((GuardState) -> Void)?

    private let clock: GuardClock
    private let session: SessionLockSensing
    private let movement: MovementObserving
    private let awake: AwakeAsserting
    private let delivery: AlertDelivering
    private var tokens: [GuardTimerToken] = []

    public var state: GuardState { machine.state }

    public init(
        clock: GuardClock,
        session: SessionLockSensing,
        movement: MovementObserving,
        awake: AwakeAsserting,
        delivery: AlertDelivering,
        timing: GuardTiming = GuardTiming()
    ) {
        self.clock = clock
        self.session = session
        self.movement = movement
        self.awake = awake
        self.delivery = delivery
        self.machine = GuardStateMachine(timing: timing)
    }

    public func updateTiming(_ timing: GuardTiming) {
        machine = GuardStateMachine(timing: timing, state: machine.state)
    }

    public func turnOn() {
        apply(machine.handle(.turnOn))
    }

    public func turnOff() {
        apply(machine.handle(.unlocked))
    }

    public func movementSensed() {
        apply(machine.handle(.movementSensed))
    }

    public func lidOpened() {
        apply(machine.handle(.lidOpened))
    }

    public func unlocked() {
        session.refresh()
        apply(machine.handle(.unlocked))
    }

    private func apply(_ effects: [GuardEffect]) {
        for effect in effects {
            perform(effect)
        }
        onStateChange?(machine.state)
    }

    private func perform(_ effect: GuardEffect) {
        switch effect {
        case .holdAwake:
            awake.holdAwake()
        case .releaseAwake:
            awake.releaseAwake()
        case .startDetection, .stopDetection:
            break
        case .scheduleArming:
            schedule(after: machine.timing.armingDelay) { [weak self] in
                self?.apply(self?.machine.handle(.armingElapsed) ?? [])
            }
        case .scheduleAlertCheck:
            schedule(after: machine.timing.alertCheckDelay) { [weak self] in
                guard let self else { return }
                self.session.refresh()
                self.apply(self.machine.handle(.alertCheckElapsed(macUnlocked: self.session.isUnlocked)))
            }
        case .scheduleRepeatCheck:
            movement.beginRepeatObservation(at: clock.now)
            schedule(after: machine.timing.repeatDelay) { [weak self] in
                guard let self else { return }
                let stillMoving = self.movement.movementIsHappening(at: self.clock.now)
                self.apply(self.machine.handle(.repeatCheckElapsed(movementStillHappening: stillMoving)))
            }
        case .cancelTimers:
            tokens.forEach { $0.cancel() }
            tokens.removeAll()
        case .sendFirstAlert, .sendSecondAlert:
            delivery.sendMovingAlert(at: clock.now)
        }
    }

    private func schedule(after interval: TimeInterval, execute: @escaping () -> Void) {
        let token = clock.schedule(after: interval, execute: execute)
        tokens.append(token)
    }
}

/// Lets the controller ask whether movement is still happening at the repeat check.
public protocol MovementObserving: AnyObject {
    func beginRepeatObservation(at date: Date)
    func movementIsHappening(at date: Date) -> Bool
}
