#if os(macOS) && !PUBLIC_API_ONLY
import Foundation
import IOKit.hid
import TopologyCore

/// One user-initiated HID++ transaction. All IOKit objects and callbacks stay on the
/// worker's run loop. No persistent device monitor, exclusive open or event injection.
enum MXKeysDevice {
    enum Failure: Error {
        case noSingleKeyboard, connectionChanged, noRunLoop
        case open(IOReturn)
        case send(MXKeysBrightness.Operation, IOReturn)
        case timeout(MXKeysBrightness.Operation)
        case rejected(MXKeysBrightness.Operation, UInt8)
    }

    struct Result: Sendable {
        let connection: UInt64
        let changed: Bool
    }

    static func change(undoConnection: UInt64?) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Swift.Result { try perform(undoConnection: undoConnection) })
            }
        }
    }

    static func hasSupportedKeyboard() -> Bool {
        let manager = matchingManager()
        return (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.count == 1
    }

    private static func matchingManager() -> IOHIDManager {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        let match: [String: Any] = [
            kIOHIDVendorIDKey: 0x046D, kIOHIDProductIDKey: 0xB35B, kIOHIDTransportKey: "Bluetooth Low Energy"
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        return manager
    }

    private static func perform(undoConnection: UInt64?) throws -> Result {
        let manager = matchingManager()
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              devices.count == 1, let device = devices.first else { throw Failure.noSingleKeyboard }
        var connection: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &connection) == KERN_SUCCESS,
              connection != 0, undoConnection == nil || connection == undoConnection else {
            throw Failure.connectionChanged
        }

        let channel = Channel(device: device)
        guard let loop = CFRunLoopGetCurrent() else { throw Failure.noRunLoop }
        let mode = CFRunLoopMode.defaultMode.rawValue
        let context = Unmanaged.passUnretained(channel).toOpaque()
        IOHIDManagerRegisterInputReportCallback(manager, { context, status, _, _, reportID, bytes, length in
            guard let context, status == kIOReturnSuccess, reportID == 0x11, length == 20 else { return }
            let channel = Unmanaged<Channel>.fromOpaque(context).takeUnretainedValue()
            let reply = Array(UnsafeBufferPointer(start: bytes, count: length))
            guard channel.reply == nil else { return }
            if MXKeysBrightness.matches(reply, request: channel.request)
                || MXKeysBrightness.errorCode(reply, request: channel.request) != nil {
                channel.reply = reply
            }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, loop, mode)
        defer {
            IOHIDManagerUnscheduleFromRunLoop(manager, loop, mode)
            IOHIDManagerRegisterInputReportCallback(manager, nil, nil)
            IOHIDManagerClose(manager, 0)
            withExtendedLifetime(channel) {}
        }
        let status = IOHIDManagerOpen(manager, 0)
        guard status == kIOReturnSuccess else { throw Failure.open(status) }
        let changed = try MXKeysBrightness.setRoute(undoConnection == nil ? .native : .diverted,
                                                    exchange: channel.exchange)
        return Result(connection: connection, changed: changed)
    }

    private final class Channel {
        let device: IOHIDDevice
        var request: [UInt8] = []
        var reply: [UInt8]?

        init(device: IOHIDDevice) { self.device = device }

        func exchange(_ operation: MXKeysBrightness.Operation, _ packet: [UInt8]) throws -> [UInt8] {
            request = packet
            reply = nil
            let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x11, packet, packet.count)
            guard result == kIOReturnSuccess else { throw Failure.send(operation, result) }
            let deadline = ProcessInfo.processInfo.systemUptime + 1.5
            while reply == nil && ProcessInfo.processInfo.systemUptime < deadline {
                CFRunLoopRunInMode(.defaultMode, 0.05, true)
            }
            guard let reply else { throw Failure.timeout(operation) }
            if let code = MXKeysBrightness.errorCode(reply, request: packet) {
                throw Failure.rejected(operation, code)
            }
            return reply
        }
    }
}
#endif
