import Foundation
import IOKit
import IOKit.hid

public enum HIDDeviceEvent: Sendable {
    case connected(InterfaceDiagnostic)
    case disconnected(interfaceNumber: Int)
    case report(interfaceNumber: Int, bytes: [UInt8], reportRateHz: Double, diagnostic: InterfaceDiagnostic)
    case rateSnapshot([Int: Double])
}

public final class HIDDeviceManager: @unchecked Sendable {
    public typealias EventHandler = @Sendable (HIDDeviceEvent) -> Void

    private let lock = NSLock()
    private var worker: HIDRunLoopWorker?
    private var thread: Thread?

    public init() {}

    public func start(onEvent: @escaping EventHandler) {
        lock.lock()
        guard worker == nil else {
            lock.unlock()
            return
        }
        let newWorker = HIDRunLoopWorker(onEvent: onEvent)
        self.worker = newWorker
        let newThread = Thread {
            newWorker.run()
        }
        newThread.name = "com.local.twinpad.hid"
        newThread.qualityOfService = .userInteractive
        self.thread = newThread
        lock.unlock()

        newThread.start()
    }

    public func stop() {
        lock.lock()
        let activeWorker = worker
        worker = nil
        thread = nil
        lock.unlock()

        activeWorker?.stop()
    }

    deinit {
        stop()
    }
}

private final class HIDRunLoopWorker: @unchecked Sendable {
    private static let reportBufferCapacity = 64
    private static let maxReportHistorySeconds: CFAbsoluteTime = 1.0

    private final class ActiveInterface {
        let device: IOHIDDevice
        let interfaceNumber: Int
        let buffer: UnsafeMutablePointer<UInt8>
        var diagnostic: InterfaceDiagnostic
        var timestamps: [CFAbsoluteTime] = []
        var lastBytes: [UInt8]?

        init(device: IOHIDDevice, interfaceNumber: Int, diagnostic: InterfaceDiagnostic) {
            self.device = device
            self.interfaceNumber = interfaceNumber
            self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: HIDRunLoopWorker.reportBufferCapacity)
            self.buffer.initialize(repeating: 0, count: HIDRunLoopWorker.reportBufferCapacity)
            self.diagnostic = diagnostic
        }

        deinit {
            buffer.deinitialize(count: HIDRunLoopWorker.reportBufferCapacity)
            buffer.deallocate()
        }

        func recordReport(at now: CFAbsoluteTime, hex: String?) -> Double {
            timestamps.append(now)
            prune(now: now)
            let rate = Double(timestamps.count)
            diagnostic.reportRateHz = rate
            if let hex {
                diagnostic.rawHex = hex
            }
            diagnostic.connected = true
            return rate
        }

        func prune(now: CFAbsoluteTime) {
            let cutoff = now - HIDRunLoopWorker.maxReportHistorySeconds
            if let firstValid = timestamps.firstIndex(where: { $0 >= cutoff }) {
                if firstValid > 0 {
                    timestamps.removeFirst(firstValid)
                }
            } else if !timestamps.isEmpty {
                timestamps.removeAll(keepingCapacity: true)
            }
            diagnostic.reportRateHz = Double(timestamps.count)
        }
    }

    private let onEvent: HIDDeviceManager.EventHandler
    private let runLoopLock = NSLock()
    private var runLoop: CFRunLoop?
    private var stopped = false
    private var stopSemaphore: DispatchSemaphore?

    // All properties below are accessed exclusively on `runLoop`'s thread.
    private var manager: IOHIDManager?
    private var rateTimer: CFRunLoopTimer?
    private var interfacesByNumber: [Int: ActiveInterface] = [:]
    private var interfaceByDevice: [ObjectIdentifier: Int] = [:]
    private var lastEmittedRates: [Int: Int] = [:]

    init(onEvent: @escaping HIDDeviceManager.EventHandler) {
        self.onEvent = onEvent
    }

    func run() {
        let currentRL = CFRunLoopGetCurrent()!

        runLoopLock.lock()
        if stopped {
            runLoopLock.unlock()
            return
        }
        runLoop = currentRL
        runLoopLock.unlock()

        setupManager(on: currentRL)
        setupRateTimer(on: currentRL)

        CFRunLoopRun()

        teardownOnRunLoopThread(on: currentRL)

        runLoopLock.lock()
        runLoop = nil
        let sem = stopSemaphore
        stopSemaphore = nil
        runLoopLock.unlock()
        sem?.signal()
    }

    func stop() {
        runLoopLock.lock()
        if stopped {
            let sem = stopSemaphore
            runLoopLock.unlock()
            _ = sem?.wait(timeout: .now() + 2.0)
            return
        }
        stopped = true
        guard let targetRL = runLoop else {
            runLoopLock.unlock()
            return
        }
        let sem = DispatchSemaphore(value: 0)
        stopSemaphore = sem
        runLoopLock.unlock()

        CFRunLoopPerformBlock(targetRL, CFRunLoopMode.defaultMode.rawValue) {
            CFRunLoopStop(targetRL)
        }
        CFRunLoopWakeUp(targetRL)
        _ = sem.wait(timeout: .now() + 2.0)
    }

    private func setupManager(on rl: CFRunLoop) {
        let hidManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: DefaultProfiles.vendorID,
            kIOHIDProductIDKey as String: DefaultProfiles.productID,
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_GamePad
        ]
        IOHIDManagerSetDeviceMatching(hidManager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(hidManager, Self.deviceMatchedCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(hidManager, Self.deviceRemovedCallback, context)

        IOHIDManagerScheduleWithRunLoop(hidManager, rl, CFRunLoopMode.defaultMode.rawValue)
        let openResult = IOHIDManagerOpen(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult != kIOReturnSuccess {
            // Leave manager scheduled so if permissions change or reopen is possible later it fails safely.
            self.manager = hidManager
            return
        }
        self.manager = hidManager

        if let deviceSet = IOHIDManagerCopyDevices(hidManager) as? Set<IOHIDDevice> {
            for device in deviceSet {
                handleDeviceMatched(device)
            }
        }
    }

    private func setupRateTimer(on rl: CFRunLoop) {
        let context = UnsafeMutablePointer<CFRunLoopTimerContext>.allocate(capacity: 1)
        context.initialize(to: CFRunLoopTimerContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        ))
        defer {
            context.deinitialize(count: 1)
            context.deallocate()
        }

        let timer = CFRunLoopTimerCreate(
            kCFAllocatorDefault,
            CFAbsoluteTimeGetCurrent() + 0.5,
            0.5,
            0,
            0,
            Self.rateTimerCallback,
            context
        )
        if let timer {
            CFRunLoopAddTimer(rl, timer, CFRunLoopMode.defaultMode)
            self.rateTimer = timer
        }
    }

    private func teardownOnRunLoopThread(on rl: CFRunLoop) {
        if let timer = rateTimer {
            CFRunLoopTimerInvalidate(timer)
            CFRunLoopRemoveTimer(rl, timer, CFRunLoopMode.defaultMode)
            rateTimer = nil
        }

        for (_, active) in interfacesByNumber {
            IOHIDDeviceRegisterInputReportCallback(
                active.device,
                active.buffer,
                Self.reportBufferCapacity,
                nil,
                nil
            )
            IOHIDDeviceClose(active.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        interfacesByNumber.removeAll()
        interfaceByDevice.removeAll()
        lastEmittedRates.removeAll()

        if let hidManager = manager {
            IOHIDManagerRegisterDeviceMatchingCallback(hidManager, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(hidManager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(hidManager, rl, CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        guard let interfaceNumber = Self.resolveUSBInterfaceNumber(for: device),
              DefaultProfiles.supportedInterfaces.contains(interfaceNumber) else {
            return
        }

        // Replace existing entry for this interface number if hot-replugged rapidly.
        if let previous = interfacesByNumber[interfaceNumber] {
            if CFEqual(previous.device, device) {
                return
            }
            removeActiveInterface(previous, emitDisconnect: false)
        }

        let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            return
        }

        let diagnostic = Self.readDiagnostic(device: device, interfaceNumber: interfaceNumber)
        let active = ActiveInterface(device: device, interfaceNumber: interfaceNumber, diagnostic: diagnostic)
        interfacesByNumber[interfaceNumber] = active
        interfaceByDevice[ObjectIdentifier(device)] = interfaceNumber

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            active.buffer,
            Self.reportBufferCapacity,
            Self.inputReportCallback,
            context
        )

        onEvent(.connected(diagnostic))
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        let deviceKey = ObjectIdentifier(device)
        if let ifNum = interfaceByDevice[deviceKey], let active = interfacesByNumber[ifNum] {
            removeActiveInterface(active, emitDisconnect: true)
            return
        }

        for (_, active) in interfacesByNumber where CFEqual(active.device, device) {
            removeActiveInterface(active, emitDisconnect: true)
            return
        }
    }

    private func removeActiveInterface(_ active: ActiveInterface, emitDisconnect: Bool) {
        IOHIDDeviceRegisterInputReportCallback(
            active.device,
            active.buffer,
            Self.reportBufferCapacity,
            nil,
            nil
        )
        IOHIDDeviceClose(active.device, IOOptionBits(kIOHIDOptionsTypeNone))
        interfacesByNumber.removeValue(forKey: active.interfaceNumber)
        interfaceByDevice.removeValue(forKey: ObjectIdentifier(active.device))
        lastEmittedRates.removeValue(forKey: active.interfaceNumber)
        if emitDisconnect {
            onEvent(.disconnected(interfaceNumber: active.interfaceNumber))
        }
    }

    private func handleInputReport(device: IOHIDDevice, reportPtr: UnsafeMutablePointer<UInt8>, reportLength: CFIndex) {
        guard reportLength > 0 else { return }
        let deviceKey = ObjectIdentifier(device)
        guard let ifNum = interfaceByDevice[deviceKey],
              let active = interfacesByNumber[ifNum] else {
            return
        }

        let count = min(Int(reportLength), Self.reportBufferCapacity)
        let bytes = Array(UnsafeBufferPointer(start: reportPtr, count: count))
        let now = CFAbsoluteTimeGetCurrent()

        if active.lastBytes == bytes {
            _ = active.recordReport(at: now, hex: nil)
            return
        }

        active.lastBytes = bytes
        let hexSource = count >= HIDReportDecoder.expectedReportLength
            ? Array(bytes.prefix(HIDReportDecoder.expectedReportLength))
            : bytes
        let hex = HIDReportDecoder.formatHex(hexSource)
        let rate = active.recordReport(at: now, hex: hex)

        onEvent(.report(interfaceNumber: ifNum, bytes: bytes, reportRateHz: rate, diagnostic: active.diagnostic))
    }

    private func handleRateTimer() {
        let now = CFAbsoluteTimeGetCurrent()
        var snapshot: [Int: Double] = [:]
        var roundedSnapshot: [Int: Int] = [:]
        for (ifNum, active) in interfacesByNumber {
            active.prune(now: now)
            let rate = active.diagnostic.reportRateHz
            snapshot[ifNum] = rate
            roundedSnapshot[ifNum] = Int(rate.rounded())
        }
        guard roundedSnapshot != lastEmittedRates else { return }
        lastEmittedRates = roundedSnapshot
        guard !snapshot.isEmpty else { return }
        onEvent(.rateSnapshot(snapshot))
    }

    private static let deviceMatchedCallback: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        let worker = Unmanaged<HIDRunLoopWorker>.fromOpaque(context).takeUnretainedValue()
        worker.handleDeviceMatched(device)
    }

    private static let deviceRemovedCallback: IOHIDDeviceCallback = { context, _, _, device in
        guard let context else { return }
        let worker = Unmanaged<HIDRunLoopWorker>.fromOpaque(context).takeUnretainedValue()
        worker.handleDeviceRemoved(device)
    }

    private static let inputReportCallback: IOHIDReportCallback = { context, _, sender, _, _, report, reportLength in
        guard let context, let sender else { return }
        let worker = Unmanaged<HIDRunLoopWorker>.fromOpaque(context).takeUnretainedValue()
        let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
        worker.handleInputReport(device: device, reportPtr: report, reportLength: reportLength)
    }

    private static let rateTimerCallback: CFRunLoopTimerCallBack = { _, info in
        guard let info else { return }
        let worker = Unmanaged<HIDRunLoopWorker>.fromOpaque(info).takeUnretainedValue()
        worker.handleRateTimer()
    }

    private static func resolveUSBInterfaceNumber(for device: IOHIDDevice) -> Int? {
        let service = IOHIDDeviceGetService(device)
        guard service != IO_OBJECT_NULL else { return nil }

        var fallbackInterfaceNumber: Int?
        var current = service
        var ownsCurrent = false

        for _ in 0..<10 {
            let cfProp = IORegistryEntryCreateCFProperty(
                current,
                "bInterfaceNumber" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue()

            if let num = cfProp as? NSNumber {
                let value = num.intValue
                if IOObjectConformsTo(current, "IOUSBHostInterface") != 0 {
                    if ownsCurrent { IOObjectRelease(current) }
                    return value
                }
                if fallbackInterfaceNumber == nil {
                    fallbackInterfaceNumber = value
                }
            }

            var parent: io_registry_entry_t = IO_OBJECT_NULL
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            if ownsCurrent {
                IOObjectRelease(current)
            }
            guard status == KERN_SUCCESS, parent != IO_OBJECT_NULL else {
                break
            }
            current = parent
            ownsCurrent = true
        }

        if ownsCurrent {
            IOObjectRelease(current)
        }
        return fallbackInterfaceNumber
    }

    private static func readDiagnostic(device: IOHIDDevice, interfaceNumber: Int) -> InterfaceDiagnostic {
        let service = IOHIDDeviceGetService(device)
        var registryID: UInt64 = 0
        if service != IO_OBJECT_NULL {
            IORegistryEntryGetRegistryEntryID(service, &registryID)
        }

        let locationID = (IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? NSNumber)?.uint32Value ?? 0
        let productName = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "Twin USB Joystick"
        let vendorID = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? DefaultProfiles.vendorID
        let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? DefaultProfiles.productID
        let gcSupported = readGameControllerSupported(device: device, service: service)

        return InterfaceDiagnostic(
            id: interfaceNumber,
            interfaceNumber: interfaceNumber,
            registryID: registryID,
            locationID: locationID,
            connected: true,
            reportRateHz: 0,
            gameControllerSupported: gcSupported,
            productName: productName,
            vendorID: vendorID,
            productID: productID,
            rawHex: "--"
        )
    }

    private static func readGameControllerSupported(device: IOHIDDevice, service: io_service_t) -> Bool? {
        let key = "GameControllerSupportedHIDDevice" as CFString
        if let prop = IOHIDDeviceGetProperty(device, key) {
            if let boolValue = prop as? Bool { return boolValue }
            if let numValue = prop as? NSNumber { return numValue.boolValue }
        }
        guard service != IO_OBJECT_NULL else { return nil }
        if let prop = IORegistryEntryCreateCFProperty(service, key, kCFAllocatorDefault, 0)?.takeRetainedValue() {
            if let boolValue = prop as? Bool { return boolValue }
            if let numValue = prop as? NSNumber { return numValue.boolValue }
        }
        var parent: io_registry_entry_t = IO_OBJECT_NULL
        if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS, parent != IO_OBJECT_NULL {
            defer { IOObjectRelease(parent) }
            if let prop = IORegistryEntryCreateCFProperty(parent, key, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                if let boolValue = prop as? Bool { return boolValue }
                if let numValue = prop as? NSNumber { return numValue.boolValue }
            }
        }
        return nil
    }
}
