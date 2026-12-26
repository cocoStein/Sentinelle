import Foundation

/// Decodes Apple Silicon SPU accelerometer HID reports.
/// Layout used by AppleSPUHIDDevice usage page 0xFF00 / usage 3:
/// 22-byte reports, little-endian Int32 x/y/z at offsets 6, 10, and 14, units of 1/65536 g.
public enum MotionReportDecoder {
    public static let vendorUsagePage = 0xFF00
    public static let accelerometerUsage = 3
    public static let minimumReportLength = 18
    public static let scale = 65536.0

    public static func decode(report: [UInt8], timestamp: Date) -> AccelerationSample? {
        guard report.count >= minimumReportLength else { return nil }
        return AccelerationSample(
            x: axis(report, offset: 6),
            y: axis(report, offset: 10),
            z: axis(report, offset: 14),
            timestamp: timestamp
        )
    }

    public static func sequenceNumber(report: [UInt8]) -> UInt16? {
        guard report.count >= 2 else { return nil }
        return UInt16(report[0]) | (UInt16(report[1]) << 8)
    }

    private static func axis(_ report: [UInt8], offset: Int) -> Double {
        let raw = UInt32(report[offset])
            | (UInt32(report[offset + 1]) << 8)
            | (UInt32(report[offset + 2]) << 16)
            | (UInt32(report[offset + 3]) << 24)
        return Double(Int32(bitPattern: raw)) / scale
    }
}
