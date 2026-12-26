import Foundation
import MacMotionGuardCore

/// Checks that guard mode can actually run before the watch is armed.
enum ArmingPreflight {
    static func failureReason(
        store: SettingsStore,
        motion: MotionSensing,
        lid: LidSensing,
        awake: AwakeAsserting
    ) -> String? {
        if store.savedToken() == nil {
            return "Telegram token missing"
        }
        if store.savedChatId() == nil {
            return "Telegram chat missing"
        }
        let motionReady = motion.probe()
        let lidReady = lid.isClosed != nil
        if !motionReady && !lidReady {
            return "No accelerometer or lid sensor"
        }
        if !awake.holdAwake() {
            awake.releaseAwake()
            return "Could not keep Mac awake"
        }
        return nil
    }

    /// Same checks as arming, without leaving the awake hold on.
    static func readinessReason(
        store: SettingsStore,
        motion: MotionSensing,
        lid: LidSensing,
        awake: AwakeAsserting
    ) -> String? {
        let reason = failureReason(
            store: store,
            motion: motion,
            lid: lid,
            awake: awake
        )
        awake.releaseAwake()
        return reason
    }
}
