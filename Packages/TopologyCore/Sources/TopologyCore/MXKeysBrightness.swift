/// HID++ 2.0 REPROG_CONTROLS_V4, scoped to the two brightness controls on the BLE MX Keys.
/// The caller supplies one short-lived connection. No keyboard events are needed.
public enum MXKeysBrightness {
    public enum Failure: Error, Equatable {
        case unsupported, invalidReply, incompatibleMapping, verificationMismatch
    }

    /// Keep the first failure even when recovery itself encounters another error.
    public enum RecoveryFailure: Error {
        case rolledBack(any Error)
        case unverified(any Error)
    }

    /// A failed HID operation is not evidence that the user denied Input Monitoring.
    public enum AccessHint: Equatable, Sendable {
        case secureInput
        case checkInputMonitoring
        case retry

        public init(secureInput: Bool, listenAccessGranted: Bool) {
            if secureInput {
                self = .secureInput
            } else {
                self = listenAccessGranted ? .retry : .checkInputMonitoring
            }
        }
    }

    public enum InputAccess: Sendable { case granted, denied, unknown }

    public enum Preflight: Equatable, Sendable {
        case secureInput, unsupportedKeyboard, requestAccess, openSettings, ready

        public init(secureInput: Bool, supported: Bool, access: InputAccess) {
            if secureInput {
                self = .secureInput
            } else if !supported {
                self = .unsupportedKeyboard
            } else {
                switch access {
                case .unknown: self = .requestAccess
                case .denied: self = .openSettings
                case .granted: self = .ready
                }
            }
        }
    }

    public enum Operation: Equatable, Sendable {
        case discover
        case read(UInt8)
        case write(UInt8)
    }

    /// Only match a HID++ 2.0 error for our device, feature and function/software ID.
    public static func errorCode(_ reply: [UInt8], request: [UInt8]) -> UInt8? {
        guard request.count == 20, reply.count == 20, reply[0] == 0x11,
              reply[1] == request[1], reply[2] == 0xFF,
              reply[3] == request[2], reply[4] == request[3] else { return nil }
        return reply[5]
    }

    public enum Route: UInt8, Sendable {
        case native = 0
        case diverted = 1
    }

    private static let controls: [UInt8] = [0xC7, 0xC8]
    private static let header: [UInt8] = [0x11, 0xFF] // Long report, directly connected device.
    private static let softwareID: UInt8 = 0x0D

    /// A shared HID connection can also receive notifications and replies to other clients.
    public static func matches(_ reply: [UInt8], request: [UInt8]) -> Bool {
        guard reply.count == 20, request.count == 20, reply.prefix(4) == request.prefix(4) else { return false }
        return request[2] == 0 || reply[4...5] == request[4...5]
    }

    /// Returns true only for a verified change. Refuse mixed routes, non-identity mappings
    /// and other reporting flags: these can represent intentional customizations.
    @discardableResult
    public static func setRoute(_ target: Route, exchange: (Operation, [UInt8]) throws -> [UInt8]) throws -> Bool {
        func send(_ operation: Operation, _ index: UInt8, _ function: UInt8, _ payload: [UInt8]) throws -> [UInt8] {
            var request = header + [index, function | softwareID] + payload
            request += [UInt8](repeating: 0, count: 20 - request.count)
            let reply = try exchange(operation, request)
            guard matches(reply, request: request) else { throw Failure.invalidReply }
            return reply
        }

        // Resolve the feature on every connection. Its index is device-specific.
        let feature = try send(.discover, 0, 0, [0x1B, 0x04])
        let index = feature[4]
        guard index != 0, index != 0xFF, feature[6] == 4 else { throw Failure.unsupported }

        func read(_ control: UInt8) throws -> Route {
            let reply = try send(.read(control), index, 0x20, [0, control])
            guard let route = Route(rawValue: reply[6]), reply[9] == 0,
                  reply[7] == 0, reply[8] == 0 || reply[8] == control else {
                throw Failure.incompatibleMapping
            }
            return route
        }

        func write(_ control: UInt8, _ route: Route) throws {
            // Only the temporary DivertValid bit and requested value. Leave remapping and
            // all persistent reporting flags alone. Verify by reading the device separately.
            _ = try send(.write(control), index, 0x30, [0, control, 0x02 | route.rawValue, 0, 0])
        }

        let original = try controls.map(read)
        guard original[0] == original[1] else { throw Failure.incompatibleMapping }
        guard original[0] != target else { return false }
        var attempted: [UInt8] = []
        do {
            for control in controls {
                attempted.append(control) // A timed-out write may have reached the device.
                try write(control, target)
            }
            guard try controls.allSatisfy({ try read($0) == target }) else { throw Failure.verificationMismatch }
            return true
        } catch {
            for control in attempted.reversed() where (try? read(control)) == target {
                try? write(control, original[0])
            }
            guard (try? controls.map(read)) == original else { throw RecoveryFailure.unverified(error) }
            throw RecoveryFailure.rolledBack(error)
        }
    }
}
