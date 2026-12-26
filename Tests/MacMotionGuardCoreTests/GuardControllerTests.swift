import XCTest
@testable import MacMotionGuardCore

final class GuardControllerTests: XCTestCase {
    func testTenSecondArmingDelayThenDetectionWindow() {
        let env = TestEnvironment()
        env.controller.turnOn()
        XCTAssertEqual(env.controller.state, .arming)
        XCTAssertTrue(env.awake.holding)

        env.clock.advance(by: 9.9)
        XCTAssertEqual(env.controller.state, .arming)

        env.clock.advance(by: 0.1)
        XCTAssertEqual(env.controller.state, .guarding)
        XCTAssertTrue(env.delivery.sent.isEmpty)
    }

    func testUnlockDuringTenSecondCheckSendsNoAlertAndDisarms() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = false
        env.controller.movementSensed()
        XCTAssertEqual(env.controller.state, .alertCheck)

        env.clock.advance(by: 4)
        env.session.isUnlocked = true
        env.controller.unlocked()
        env.clock.advance(by: 10)

        XCTAssertEqual(env.controller.state, .off)
        XCTAssertTrue(env.delivery.sent.isEmpty)
        XCTAssertFalse(env.awake.holding)
    }

    func testLockedMacGetsFirstAlertAfterTenSeconds() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = false
        env.controller.lidOpened()

        env.clock.advance(by: 10)
        XCTAssertEqual(env.controller.state, .watchingAfterFirstAlert)
        XCTAssertEqual(env.delivery.sent.count, 1)
    }

    func testSecondAlertWhenMovementContinuesThirtySecondsLater() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = false
        env.controller.movementSensed()
        env.clock.advance(by: 10)
        XCTAssertEqual(env.delivery.sent.count, 1)

        env.movement.happening = true
        env.clock.advance(by: 30)
        XCTAssertEqual(env.delivery.sent.count, 2)
        XCTAssertEqual(env.controller.state, .watchingComplete)

        env.clock.advance(by: 60)
        XCTAssertEqual(env.delivery.sent.count, 2)
    }

    func testNoSecondAlertWhenMovementHasStopped() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = false
        env.controller.movementSensed()
        env.clock.advance(by: 10)
        env.movement.happening = false
        env.clock.advance(by: 30)
        XCTAssertEqual(env.delivery.sent.count, 1)
        XCTAssertEqual(env.controller.state, .watchingComplete)
    }

    func testSuccessfulUnlockDisarmsGuarding() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = true
        env.controller.unlocked()
        XCTAssertEqual(env.controller.state, .off)
        XCTAssertTrue(env.delivery.sent.isEmpty)
        XCTAssertFalse(env.awake.holding)
    }

    func testAlertTextIsMovingPlusTimeOnly() {
        let env = TestEnvironment()
        env.becomeGuarding()
        env.session.isUnlocked = false
        env.controller.movementSensed()
        env.clock.advance(by: 10)
        XCTAssertEqual(env.delivery.sent.count, 1)
        let text = AlertMessage.moving(at: env.delivery.sent[0], calendar: Calendar(identifier: .gregorian), locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertTrue(text.hasPrefix("The Mac is moving. "))
        XCTAssertFalse(text.lowercased().contains("lid"))
        XCTAssertFalse(text.lowercased().contains("stolen"))
    }
}

private final class TestEnvironment {
    let clock = ManualGuardClock()
    let session = FakeSession()
    let movement = FakeMovement()
    let awake = FakeAwake()
    let delivery = FakeDelivery()
    let controller: GuardController

    init() {
        controller = GuardController(
            clock: clock,
            session: session,
            movement: movement,
            awake: awake,
            delivery: delivery
        )
    }

    func becomeGuarding() {
        controller.turnOn()
        clock.advance(by: 10)
        XCTAssertEqual(controller.state, .guarding)
    }
}

private final class FakeSession: SessionLockSensing {
    var isUnlocked = true
    var onUnlocked: (() -> Void)?
    func start() {}
    func stop() {}
    func refresh() {}
}

private final class FakeMovement: MovementObserving {
    var happening = false
    func beginRepeatObservation(at date: Date) {}
    func movementIsHappening(at date: Date) -> Bool { happening }
}

private final class FakeAwake: AwakeAsserting {
    var holding = false
    func holdAwake() -> Bool {
        holding = true
        return true
    }
    func refreshAwake() -> Bool { holding }
    func releaseAwake() { holding = false }
}

private final class FakeDelivery: AlertDelivering {
    var sent: [Date] = []
    func sendMovingAlert(at date: Date) { sent.append(date) }
    func sendGuardStarted(at date: Date) {}
}
