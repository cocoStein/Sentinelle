import Foundation

/// Owns sensing start/stop around the controller. Platform objects stay behind the protocols.
public final class GuardRuntime {
    public let controller: GuardController
    public let detector: MovementDetector

    private let motion: MotionSensing
    private let lid: LidSensing
    private let session: SessionLockSensing
    private var detecting = false
    private var stateHandler: ((GuardState) -> Void)?

    public var onStateChange: ((GuardState) -> Void)? {
        get { stateHandler }
        set { stateHandler = newValue }
    }

    public var onGuardStarted: (() -> Void)?
    public var shouldNotifyGuardStarted: (() -> Bool)?

    public var state: GuardState { controller.state }
    public var motionSensorAvailable: Bool { motion.isAvailable }

    public init(
        clock: GuardClock,
        motion: MotionSensing,
        lid: LidSensing,
        session: SessionLockSensing,
        awake: AwakeAsserting,
        delivery: AlertDelivering,
        detector: MovementDetector = MovementDetector(),
        timing: GuardTiming = GuardTiming()
    ) {
        self.motion = motion
        self.lid = lid
        self.session = session
        self.detector = detector
        let observer = DetectorObserver(detector: detector)
        self.controller = GuardController(
            clock: clock,
            session: session,
            movement: observer,
            awake: awake,
            delivery: delivery,
            timing: timing
        )
        observer.runtime = self

        motion.onSample = { [weak self] sample in
            self?.handleSample(sample)
        }
        lid.onLidOpened = { [weak self] in
            self?.controller.lidOpened()
        }
        session.onUnlocked = { [weak self] in
            self?.handleUnlocked()
        }
        controller.onStateChange = { [weak self] state in
            self?.syncDetection(for: state)
            if state == .guarding, self?.shouldNotifyGuardStarted?() ?? false {
                self?.onGuardStarted?()
            }
            self?.stateHandler?(state)
        }
    }

    public func startMonitoringSession() {
        session.start()
    }

    public func updateTiming(_ timing: GuardTiming) {
        controller.updateTiming(timing)
    }

    public func turnOn() {
        session.refresh()
        controller.turnOn()
    }

    public func turnOff() {
        controller.turnOff()
        detector.reset()
    }

    public func shutdown() {
        if controller.state != .off {
            controller.unlocked()
        }
        stopDetection()
        session.stop()
    }

    private func handleSample(_ sample: AccelerationSample) {
        guard detecting else { return }
        if detector.ingest(sample) {
            controller.movementSensed()
        }
    }

    private func handleUnlocked() {
        detector.reset()
        controller.unlocked()
    }

    private func syncDetection(for state: GuardState) {
        switch state {
        case .guarding, .alertCheck, .watchingAfterFirstAlert, .watchingComplete:
            startDetection()
        case .off, .arming:
            stopDetection()
        }
    }

    private func startDetection() {
        guard !detecting else { return }
        detecting = true
        detector.reset()
        motion.start()
        lid.start()
    }

    private func stopDetection() {
        guard detecting else { return }
        detecting = false
        motion.stop()
        lid.stop()
        detector.reset()
    }
}

private final class DetectorObserver: MovementObserving {
    let detector: MovementDetector
    weak var runtime: GuardRuntime?

    init(detector: MovementDetector) {
        self.detector = detector
    }

    func beginRepeatObservation(at date: Date) {
        detector.beginRepeatObservation(at: date)
    }

    func movementIsHappening(at date: Date) -> Bool {
        detector.movementIsHappening(at: date)
    }
}
