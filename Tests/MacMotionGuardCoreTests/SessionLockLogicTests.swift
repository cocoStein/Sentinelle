import XCTest
@testable import MacMotionGuardCore

final class SessionLockLogicTests: XCTestCase {
    func testScreensaverEndDoesNotUnlockWhileMacStaysLocked() {
        var logic = SessionLockLogic(snapshot: SessionSnapshot(screenLocked: false, screensaverRunning: false))
        logic.screensaverDidStart()
        logic.screenDidLock()

        let disarmed = logic.screensaverDidStop(
            refreshed: SessionSnapshot(screenLocked: true, screensaverRunning: false)
        )

        XCTAssertFalse(disarmed)
        XCTAssertFalse(logic.isUnlocked)
        XCTAssertTrue(logic.snapshot.screenLocked)
    }

    func testScreensaverEndDoesNotUnlockIfRefreshStillShowsScreensaver() {
        var logic = SessionLockLogic()
        logic.screensaverDidStart()

        let disarmed = logic.screensaverDidStop(
            refreshed: SessionSnapshot(screenLocked: false, screensaverRunning: true)
        )

        XCTAssertFalse(disarmed)
        XCTAssertFalse(logic.isUnlocked)
    }

    func testScreensaverEndUnlocksOnlyWhenMacIsActuallyUnlocked() {
        var logic = SessionLockLogic()
        logic.screensaverDidStart()

        let disarmed = logic.screensaverDidStop(
            refreshed: SessionSnapshot(screenLocked: false, screensaverRunning: false)
        )

        XCTAssertTrue(disarmed)
        XCTAssertTrue(logic.isUnlocked)
    }

    func testSuccessfulUnlockNotificationDisarms() {
        var logic = SessionLockLogic(snapshot: SessionSnapshot(screenLocked: true, screensaverRunning: false))
        let disarmed = logic.screenDidUnlock(
            refreshed: SessionSnapshot(screenLocked: false, screensaverRunning: false)
        )
        XCTAssertTrue(disarmed)
        XCTAssertTrue(logic.isUnlocked)
    }

    func testUnknownLockStateIsNotUnlocked() {
        let snapshot = SessionSnapshot(
            screenLocked: false,
            screensaverRunning: false,
            lockStateKnown: false
        )
        XCTAssertFalse(snapshot.isUnlocked)
    }
}
