import Foundation
import IOKit
import IOKit.hid
import MacMotionGuardCore

/// Reads the Apple Silicon MacBook accelerometer exposed as AppleSPUHIDDevice.
/// Core Motion is unavailable on macOS, so this is the motion path for the M3 target.
final class SPUAccelerometerMotionSensor: MotionSensing {
    var onSample: ((AccelerationSample) -> Void)?
    private(set) var isAvailable = false

    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    private var lastSequenceBySender: [Int: UInt16] = [:]
    private let sampleHandlerQueue = DispatchQueue.main
    private var started = false

    func probe() -> Bool {
        if isAvailable { return true }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDPrimaryUsagePageKey: MotionReportDecoder.vendorUsagePage,
            kIOHIDPrimaryUsageKey: MotionReportDecoder.accelerometerUsage
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess,
              let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>
        else {
            return false
        }
        return !devices.isEmpty
    }

    func start() {
        guard !started else { return }
        started = true
        let thread = Thread { [weak self] in
            self?.runSensorLoop()
        }
        thread.name = "MacMotionGuard.SPUAccelerometer"
        thread.start()
        self.thread = thread
    }

    func stop() {
        started = false
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        thread = nil
        isAvailable = false
    }

    private func runSensorLoop() {
        runLoop = CFRunLoopGetCurrent()
        wakeSensors()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDPrimaryUsagePageKey: MotionReportDecoder.vendorUsagePage,
            kIOHIDPrimaryUsageKey: MotionReportDecoder.accelerometerUsage
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess,
              let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              !devices.isEmpty
        else {
            isAvailable = false
            NSLog("MacMotionGuard: no SPU accelerometer on this Mac")
            return
        }

        self.manager = manager
        let context = Unmanaged.passUnretained(self).toOpaque()
        var opened = 0
        for device in devices {
            guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                continue
            }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
            buffers.append(buffer)
            IOHIDDeviceRegisterInputReportCallback(
                device,
                buffer,
                64,
                { context, _, sender, _, _, report, length in
                    guard let context, length >= MotionReportDecoder.minimumReportLength else { return }
                    let sensor = Unmanaged<SPUAccelerometerMotionSensor>.fromOpaque(context).takeUnretainedValue()
                    sensor.handle(report: report, length: Int(length), sender: sender)
                },
                context
            )
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            opened += 1
        }

        isAvailable = opened > 0
        if opened == 0 {
            NSLog("MacMotionGuard: accelerometer devices were found but none opened")
            return
        }

        while started {
            CFRunLoopRunInMode(.defaultMode, 0.25, true)
        }

        for device in devices {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        buffers.forEach { $0.deallocate() }
        buffers.removeAll()
        self.manager = nil
        setSensorReporting(false)
    }

    private func handle(report: UnsafeMutablePointer<UInt8>, length: Int, sender: UnsafeMutableRawPointer?) {
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        if let sequence = MotionReportDecoder.sequenceNumber(report: bytes) {
            let key = Int(bitPattern: sender)
            for (otherKey, otherSequence) in lastSequenceBySender where otherKey != key && otherSequence == sequence {
                return
            }
            lastSequenceBySender[key] = sequence
        }
        guard let sample = MotionReportDecoder.decode(report: bytes, timestamp: Date()) else { return }
        sampleHandlerQueue.async { [weak self] in
            self?.onSample?(sample)
        }
    }

    private func wakeSensors() {
        setSensorReporting(true)
    }

    private func setSensorReporting(_ on: Bool) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"), &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            let flag = NSNumber(value: on ? 1 : 0)
            IORegistryEntrySetCFProperty(service, "SensorPropertyReportingState" as CFString, flag)
            IORegistryEntrySetCFProperty(service, "SensorPropertyPowerState" as CFString, flag)
            if on {
                IORegistryEntrySetCFProperty(service, "ReportInterval" as CFString, NSNumber(value: 20_000))
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }
}
