import XCTest
@testable import MacMotionGuardCore

final class GuardRuntimeTests: XCTestCase {
    func testDetectionStartsOnlyAfterArmingDelay() {
        let env = RuntimeEnvironment()
        env.runtime.startMonitoringSession()
        env.runtime.turnOn()
        XCTAssertFalse(env.motion.started)
        XCTAssertFalse(env.lid.started)

        env.clock.advance(by: 10)
        XCTAssertEqual(env.runtime.state, .guarding)
        XCTAssertTrue(env.motion.started)
        XCTAssertTrue(env.lid.started)
    }

    func testMovementDuringArmingIsIgnored() {
        let env = RuntimeEnvironment()
        env.runtime.turnOn()
        env.feedPickup()
        XCTAssertEqual(env.runtime.state, .arming)
        XCTAssertTrue(env.delivery.sent.isEmpty)
    }

    func testRuntimeUnlockDuringCheckSendsNothing() {
        let env = RuntimeEnvironment()
        env.session.isUnlocked = false
        env.runtime.turnOn()
        env.clock.advance(by: 10)
        env.feedPickup()
        XCTAssertEqual(env.runtime.state, .alertCheck)

        env.session.isUnlocked = true
        env.session.onUnlocked?()
        env.clock.advance(by: 10)
        XCTAssertEqual(env.runtime.state, .off)
        XCTAssertTrue(env.delivery.sent.isEmpty)
        XCTAssertFalse(env.motion.started)
    }

    func testLidOpenStartsTheSameCheckAsMovement() {
        let env = RuntimeEnvironment()
        env.session.isUnlocked = false
        env.runtime.turnOn()
        env.clock.advance(by: 10)
        env.lid.onLidOpened?()
        XCTAssertEqual(env.runtime.state, .alertCheck)
        env.clock.advance(by: 10)
        XCTAssertEqual(env.delivery.sent.count, 1)
    }
}

private final class RuntimeEnvironment {
    let clock = ManualGuardClock()
    let motion = FakeMotion()
    let lid = FakeLid()
    let session = FakeRuntimeSession()
    let awake = FakeRuntimeAwake()
    let delivery = FakeRuntimeDelivery()
    let runtime: GuardRuntime

    init() {
        runtime = GuardRuntime(
            clock: clock,
            motion: motion,
            lid: lid,
            session: session,
            awake: awake,
            delivery: delivery
        )
    }

    func feedPickup() {
        let start = clock.now
        motion.onSample?(AccelerationSample(x: 0, y: 0, z: -1, timestamp: start))
        for i in 1...8 {
            motion.onSample?(
                AccelerationSample(
                    x: 0.7,
                    y: 0.3,
                    z: -0.1,
                    timestamp: start.addingTimeInterval(Double(i) * 0.02)
                )
            )
        }
    }
}

private final class FakeMotion: MotionSensing {
    var isAvailable = true
    var onSample: ((AccelerationSample) -> Void)?
    var started = false
    func probe() -> Bool { isAvailable }
    func start() { started = true }
    func stop() { started = false }
}

private final class FakeLid: LidSensing {
    var isClosed: Bool? = true
    var onLidOpened: (() -> Void)?
    var started = false
    func start() { started = true }
    func stop() { started = false }
}

private final class FakeRuntimeSession: SessionLockSensing {
    var isUnlocked = true
    var onUnlocked: (() -> Void)?
    func start() {}
    func stop() {}
    func refresh() {}
}

private final class FakeRuntimeAwake: AwakeAsserting {
    func holdAwake() -> Bool { true }
    func refreshAwake() -> Bool { true }
    func releaseAwake() {}
}

private final class FakeRuntimeDelivery: AlertDelivering {
    var sent: [Date] = []
    func sendMovingAlert(at date: Date) { sent.append(date) }
    func sendGuardStarted(at date: Date) {}
}
