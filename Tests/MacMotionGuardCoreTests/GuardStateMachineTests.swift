import XCTest
@testable import MacMotionGuardCore

final class GuardStateMachineTests: XCTestCase {
    func testTurnOnEntersArmingAndKeepsAwake() {
        var machine = GuardStateMachine()
        let effects = machine.handle(.turnOn)
        XCTAssertEqual(machine.state, .arming)
        XCTAssertEqual(effects, [.holdAwake, .scheduleArming])
    }

    func testArmingIgnoresMovementAndLid() {
        var machine = GuardStateMachine()
        _ = machine.handle(.turnOn)
        XCTAssertEqual(machine.handle(.movementSensed), [])
        XCTAssertEqual(machine.handle(.lidOpened), [])
        XCTAssertEqual(machine.state, .arming)
    }

    func testArmingDelayLeadsToGuarding() {
        let machine = armedMachine()
        XCTAssertEqual(machine.state, .guarding)
    }

    func testMovementStartsAlertCheck() {
        var machine = guardingMachine()
        let effects = machine.handle(.movementSensed)
        XCTAssertEqual(machine.state, .alertCheck)
        XCTAssertEqual(effects, [.scheduleAlertCheck])
    }

    func testLidOpenUsesTheSameAlertRuleAsMovement() {
        var machine = guardingMachine()
        let effects = machine.handle(.lidOpened)
        XCTAssertEqual(machine.state, .alertCheck)
        XCTAssertEqual(effects, [.scheduleAlertCheck])
    }

    func testUnlockDuringAlertCheckSendsNoAlertAndDisarms() {
        var machine = guardingMachine()
        _ = machine.handle(.movementSensed)
        let effects = machine.handle(.alertCheckElapsed(macUnlocked: true))
        XCTAssertEqual(machine.state, .off)
        XCTAssertFalse(effects.contains(.sendFirstAlert))
        XCTAssertTrue(effects.contains(.releaseAwake))
        XCTAssertTrue(effects.contains(.stopDetection))
    }

    func testSuccessfulUnlockDisarmsFromGuarding() {
        var machine = guardingMachine()
        let effects = machine.handle(.unlocked)
        XCTAssertEqual(machine.state, .off)
        XCTAssertTrue(effects.contains(.releaseAwake))
        XCTAssertFalse(effects.contains(.sendFirstAlert))
    }

    func testLockedMacAfterCheckSendsFirstAlertAndSchedulesRepeat() {
        var machine = guardingMachine()
        _ = machine.handle(.lidOpened)
        let effects = machine.handle(.alertCheckElapsed(macUnlocked: false))
        XCTAssertEqual(machine.state, .watchingAfterFirstAlert)
        XCTAssertEqual(effects, [.sendFirstAlert, .scheduleRepeatCheck])
    }

    func testSecondAlertOnlyIfMovementIsStillHappening() {
        var machine = watchingAfterFirstAlert()
        let effects = machine.handle(.repeatCheckElapsed(movementStillHappening: true))
        XCTAssertEqual(machine.state, .watchingComplete)
        XCTAssertEqual(effects, [.sendSecondAlert])
    }

    func testNoSecondAlertIfMovementHasStopped() {
        var machine = watchingAfterFirstAlert()
        let effects = machine.handle(.repeatCheckElapsed(movementStillHappening: false))
        XCTAssertEqual(machine.state, .watchingComplete)
        XCTAssertEqual(effects, [])
    }

    func testNoFurtherAlertsAfterTheRepeatDecision() {
        var machine = watchingAfterFirstAlert()
        _ = machine.handle(.repeatCheckElapsed(movementStillHappening: true))
        XCTAssertEqual(machine.handle(.movementSensed), [])
        XCTAssertEqual(machine.handle(.lidOpened), [])
        XCTAssertEqual(machine.handle(.repeatCheckElapsed(movementStillHappening: true)), [])
        XCTAssertEqual(machine.state, .watchingComplete)
    }

    func testUnlockAfterFirstAlertDisarmsWithoutAnotherAlert() {
        var machine = watchingAfterFirstAlert()
        let effects = machine.handle(.unlocked)
        XCTAssertEqual(machine.state, .off)
        XCTAssertFalse(effects.contains(.sendSecondAlert))
    }

    func testTurnOnIsIgnoredWhileAlreadyOn() {
        var machine = GuardStateMachine()
        _ = machine.handle(.turnOn)
        XCTAssertEqual(machine.handle(.turnOn), [])
        XCTAssertEqual(machine.state, .arming)
    }

    private func armedMachine() -> GuardStateMachine {
        var machine = GuardStateMachine()
        _ = machine.handle(.turnOn)
        _ = machine.handle(.armingElapsed)
        return machine
    }

    private func guardingMachine() -> GuardStateMachine {
        armedMachine()
    }

    private func watchingAfterFirstAlert() -> GuardStateMachine {
        var machine = guardingMachine()
        _ = machine.handle(.movementSensed)
        _ = machine.handle(.alertCheckElapsed(macUnlocked: false))
        return machine
    }
}
