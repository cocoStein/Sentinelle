import Foundation
import IOKit
import MacMotionGuardCore

/// Observes lid open/close through IOPMrootDomain `AppleClamshellState`.
final class IOKitLidSensor: LidSensing {
    var onLidOpened: (() -> Void)?
    private var timer: DispatchSourceTimer?
    private var lastClosed: Bool?
    private let queue = DispatchQueue(label: "MacMotionGuard.Lid")

    var isClosed: Bool? {
        Self.readClamshellClosed()
    }

    func start() {
        stop()
        lastClosed = Self.readClamshellClosed()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func poll() {
        let closed = Self.readClamshellClosed()
        defer { lastClosed = closed }
        guard let closed, let lastClosed else { return }
        if lastClosed && !closed {
            DispatchQueue.main.async { [weak self] in
                self?.onLidOpened?()
            }
        }
    }

    static func readClamshellClosed() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(
            service,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }
        if let flag = value as? Bool {
            return flag
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return nil
    }
}
