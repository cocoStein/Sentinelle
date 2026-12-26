import Foundation
import IOKit
import IOKit.pwr_mgt
import MacMotionGuardCore

/// Holds an idle-sleep assertion for the whole guard session, and asks the
/// power manager not to sleep on lid close while guard mode is on.
final class IOPMAwakeAssertion: AwakeAsserting {
    private var assertionID: IOPMAssertionID = 0
    private var holding = false
    private var clamshellOverrideApplied = false
    private var rootDomainConnect: io_connect_t = 0

    @discardableResult
    func holdAwake() -> Bool {
        holding = true
        return refreshAwake()
    }

    @discardableResult
    func refreshAwake() -> Bool {
        guard holding else { return false }

        let assertionOK = ensureIdleSleepAssertion()
        clamshellOverrideApplied = setClamshellSleepDisabled(true)
        if !assertionOK {
            NSLog("Sentinelle: idle-sleep assertion is not held")
        }
        if !clamshellOverrideApplied {
            NSLog("Sentinelle: lid-close sleep override was not applied")
        }
        return assertionOK && clamshellOverrideApplied
    }

    func releaseAwake() {
        holding = false
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        _ = setClamshellSleepDisabled(false)
        clamshellOverrideApplied = false
        closeRootDomain()
    }

    deinit {
        releaseAwake()
    }

    private func ensureIdleSleepAssertion() -> Bool {
        if assertionID != 0, assertionIsActive() {
            return true
        }
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        let reason = "Sentinelle is watching this Mac" as CFString
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &assertionID
        )
        return result == kIOReturnSuccess && assertionID != 0
    }

    private func assertionIsActive() -> Bool {
        guard assertionID != 0 else { return false }
        guard let properties = IOPMAssertionCopyProperties(assertionID)?.takeRetainedValue() as? [String: Any] else {
            return false
        }
        if let level = properties[kIOPMAssertionLevelKey] as? Int {
            return level == kIOPMAssertionLevelOn
        }
        return true
    }

    private func setClamshellSleepDisabled(_ disabled: Bool) -> Bool {
        if rootDomainConnect == 0 {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
            guard service != 0 else { return false }
            defer { IOObjectRelease(service) }
            let opened = IOServiceOpen(service, mach_task_self_, 0, &rootDomainConnect)
            guard opened == KERN_SUCCESS else {
                rootDomainConnect = 0
                return false
            }
        }

        var input: UInt64 = disabled ? 1 : 0
        var outputCount: UInt32 = 0
        let result = IOConnectCallScalarMethod(
            rootDomainConnect,
            UInt32(kPMSetClamshellSleepState),
            &input,
            1,
            nil,
            &outputCount
        )
        return result == KERN_SUCCESS
    }

    private func closeRootDomain() {
        if rootDomainConnect != 0 {
            IOServiceClose(rootDomainConnect)
            rootDomainConnect = 0
        }
    }
}
