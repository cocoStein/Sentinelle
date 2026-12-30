import Foundation

/// Turns accelerometer samples into "movement happened" and "movement is still happening".
/// Gravity is tracked with a slow average so a still Mac on a desk stays quiet,
/// while a pickup, carry, or lid swing crosses the threshold.
public final class MovementDetector {
    public struct Configuration: Equatable {
        public var dynamicThresholdG: Double
        public var onsetSampleCount: Int
        public var stillHappeningWindow: TimeInterval
        public var gravityBlend: Double

        public init(
            dynamicThresholdG: Double = 0.08,
            onsetSampleCount: Int = 3,
            stillHappeningWindow: TimeInterval = 2.0,
            gravityBlend: Double = 0.02
        ) {
            self.dynamicThresholdG = dynamicThresholdG
            self.onsetSampleCount = onsetSampleCount
            self.stillHappeningWindow = stillHappeningWindow
            self.gravityBlend = gravityBlend
        }
    }

    public let configuration: Configuration
    private var gravityX = 0.0
    private var gravityY = 0.0
    private var gravityZ = -1.0
    private var hasGravity = false
    private var consecutiveHits = 0
    private var lastMovementAt: Date?
    private var repeatObservationStart: Date?

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// Ingests one sample. Returns `true` on the sample that confirms a new movement onset.
    @discardableResult
    public func ingest(_ sample: AccelerationSample) -> Bool {
        if !hasGravity {
            gravityX = sample.x
            gravityY = sample.y
            gravityZ = sample.z
            hasGravity = true
            return false
        }

        let blend = configuration.gravityBlend
        gravityX = gravityX * (1 - blend) + sample.x * blend
        gravityY = gravityY * (1 - blend) + sample.y * blend
        gravityZ = gravityZ * (1 - blend) + sample.z * blend

        let dx = sample.x - gravityX
        let dy = sample.y - gravityY
        let dz = sample.z - gravityZ
        let dynamic = (dx * dx + dy * dy + dz * dz).squareRoot()

        if dynamic >= configuration.dynamicThresholdG {
            consecutiveHits += 1
            lastMovementAt = sample.timestamp
            if consecutiveHits == configuration.onsetSampleCount {
                return true
            }
            return false
        }

        consecutiveHits = 0
        return false
    }

    /// Starts counting movement across the upcoming repeat wait.
    public func beginRepeatObservation(at date: Date) {
        repeatObservationStart = date
    }

    public func movementIsHappening(at date: Date) -> Bool {
        guard let lastMovementAt else { return false }
        if let repeatObservationStart {
            return lastMovementAt >= repeatObservationStart && lastMovementAt <= date
        }
        return date.timeIntervalSince(lastMovementAt) <= configuration.stillHappeningWindow
    }

    public func reset() {
        hasGravity = false
        consecutiveHits = 0
        lastMovementAt = nil
        repeatObservationStart = nil
        gravityX = 0
        gravityY = 0
        gravityZ = -1
    }
}
