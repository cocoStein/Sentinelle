import XCTest
@testable import MacMotionGuardCore

final class MovementAndDecoderTests: XCTestCase {
    func testDecoderReadsFixedPointAxes() {
        var report = [UInt8](repeating: 0, count: 22)
        writeInt32(-65536, into: &report, offset: 6)
        writeInt32(0, into: &report, offset: 10)
        writeInt32(32768, into: &report, offset: 14)
        let sample = MotionReportDecoder.decode(report: report, timestamp: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(sample?.x ?? 99, -1.0, accuracy: 0.0001)
        XCTAssertEqual(sample?.y ?? 99, 0.0, accuracy: 0.0001)
        XCTAssertEqual(sample?.z ?? 99, 0.5, accuracy: 0.0001)
    }

    func testDecoderRejectsShortReports() {
        XCTAssertNil(MotionReportDecoder.decode(report: [0, 1, 2], timestamp: Date()))
    }

    func testStillDeskDoesNotCountAsMovement() {
        let detector = MovementDetector()
        let start = Date(timeIntervalSince1970: 0)
        var onset = false
        for i in 0..<40 {
            let sample = AccelerationSample(
                x: 0.01,
                y: -0.02,
                z: -0.99,
                timestamp: start.addingTimeInterval(Double(i) * 0.02)
            )
            if detector.ingest(sample) { onset = true }
        }
        XCTAssertFalse(onset)
        XCTAssertFalse(detector.movementIsHappening(at: start.addingTimeInterval(1)))
    }

    func testPickupOnsetAndStillHappeningWindow() {
        let detector = MovementDetector()
        let start = Date(timeIntervalSince1970: 0)
        _ = detector.ingest(AccelerationSample(x: 0, y: 0, z: -1, timestamp: start))

        var onsetAt: Date?
        var lastMovingAt = start
        for i in 1...8 {
            let t = start.addingTimeInterval(Double(i) * 0.02)
            let sample = AccelerationSample(x: 0.6, y: 0.4, z: -0.2, timestamp: t)
            if detector.ingest(sample) {
                onsetAt = t
            }
            lastMovingAt = t
        }
        XCTAssertNotNil(onsetAt)
        XCTAssertTrue(detector.movementIsHappening(at: lastMovingAt.addingTimeInterval(1.0)))
        XCTAssertFalse(detector.movementIsHappening(at: lastMovingAt.addingTimeInterval(2.1)))
    }

    func testRepeatObservationCountsMovementAcrossTheWholeWait() {
        let detector = MovementDetector()
        let start = Date(timeIntervalSince1970: 0)
        _ = detector.ingest(AccelerationSample(x: 0, y: 0, z: -1, timestamp: start))

        detector.beginRepeatObservation(at: start.addingTimeInterval(1))
        XCTAssertFalse(detector.movementIsHappening(at: start.addingTimeInterval(20)))

        var lastMovingAt = start
        for i in 1...8 {
            let t = start.addingTimeInterval(10 + Double(i) * 0.02)
            let sample = AccelerationSample(x: 0.6, y: 0.4, z: -0.2, timestamp: t)
            _ = detector.ingest(sample)
            lastMovingAt = t
        }
        XCTAssertTrue(detector.movementIsHappening(at: start.addingTimeInterval(31)))
        XCTAssertGreaterThan(start.addingTimeInterval(31).timeIntervalSince(lastMovingAt), 2.0)
    }

    func testAlertMessageContainsOnlyMovingAndTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let text = AlertMessage.moving(at: date, calendar: calendar, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertTrue(text.hasPrefix("The Mac is moving. "))
        XCTAssertEqual(text.components(separatedBy: "The Mac is moving. ").count, 2)
    }

    private func writeInt32(_ value: Int32, into report: inout [UInt8], offset: Int) {
        let raw = UInt32(bitPattern: value)
        report[offset] = UInt8(raw & 0xFF)
        report[offset + 1] = UInt8((raw >> 8) & 0xFF)
        report[offset + 2] = UInt8((raw >> 16) & 0xFF)
        report[offset + 3] = UInt8((raw >> 24) & 0xFF)
    }
}
