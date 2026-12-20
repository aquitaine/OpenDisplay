@testable import TopologyCore
import XCTest

final class MXKeysBrightnessTests: XCTestCase {
    private typealias Failure = MXKeysBrightness.Failure

    private final class Keyboard {
        var index: UInt8 = 0x12
        var version: UInt8 = 4
        var flags: [UInt8: UInt8] = [199: 1, 200: 1]
        var writes: [[UInt8]] = []
        var remap: UInt8 = 0
        var loseSecondReply = false
        var ignoreWrites = false
        var disconnect = false

        func exchange(_ operation: MXKeysBrightness.Operation, _ request: [UInt8]) throws -> [UInt8] {
            XCTAssertEqual(request.count, 20)
            XCTAssertEqual(Array(request.prefix(2)), [0x11, 0xFF])
            var reply = request
            if request[2] == 0 {
                XCTAssertEqual(operation, .discover)
                XCTAssertEqual(Array(request[3...5]), [0x0D, 0x1B, 0x04])
                reply[4...6] = [index, 0, version]
                return reply
            }
            XCTAssertEqual(request[2], index)
            let control = request[5]
            guard let value = flags[control], request[4] == 0 else { throw Failure.unsupported }
            if disconnect && !writes.isEmpty { throw Failure.invalidReply }
            switch request[3] {
            case 0x2D:
                XCTAssertEqual(operation, .read(control))
                reply[6] = value
                reply[8] = remap == 0 && value == 1 ? control : remap
            case 0x3D:
                XCTAssertEqual(operation, .write(control))
                writes.append(request)
                if !ignoreWrites { flags[control] = request[6] & 1 }
                if loseSecondReply && writes.count == 2 { throw Failure.invalidReply }
            default:
                XCTFail("Unexpected function")
            }
            return reply
        }
    }

    func testReplayOfMXKeysBLEReports() throws {
        // Payloads from the original keyboard, including identity maps that read back as zero.
        let replies: [[UInt8]] = [
            [0x00, 0x0D, 8, 0, 4],
            [0x08, 0x2D, 0, 199, 1, 0, 199], [0x08, 0x2D, 0, 200, 1, 0, 200],
            [0x08, 0x3D, 0, 199, 2, 0, 0], [0x08, 0x3D, 0, 200, 2, 0, 0],
            [0x08, 0x2D, 0, 199, 0, 0, 0], [0x08, 0x2D, 0, 200, 0, 0, 0]
        ]
        var cursor = replies.makeIterator()
        let changed = try MXKeysBrightness.setRoute(.native) { _, _ in
            guard let payload = cursor.next() else { throw Failure.invalidReply }
            return [0x11, 0xFF] + payload + Array(repeating: 0, count: 18 - payload.count)
        }
        XCTAssertTrue(changed)
        XCTAssertNil(cursor.next())
    }

    func testNativeThenUndoOnlyChangesTemporaryDiversion() throws {
        let keyboard = Keyboard()
        XCTAssertTrue(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange))
        XCTAssertFalse(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange))
        XCTAssertTrue(try MXKeysBrightness.setRoute(.diverted, exchange: keyboard.exchange))
        XCTAssertEqual(keyboard.writes.map { Array($0[4...8]) },
                       [[0, 199, 2, 0, 0], [0, 200, 2, 0, 0], [0, 199, 3, 0, 0], [0, 200, 3, 0, 0]])
        XCTAssertTrue(keyboard.writes.allSatisfy { $0.dropFirst(9).allSatisfy { $0 == 0 } })
    }

    func testPreflightRefusesUnknownFeatureOrCustomStateBeforeWriting() {
        for setup: (Keyboard) -> Void in [
            { $0.index = 0 }, { $0.index = 255 }, { $0.version = 3 }, { $0.flags[200] = 0 },
            { $0.flags[199] = 5 }, { $0.remap = 22 }
        ] {
            let keyboard = Keyboard()
            setup(keyboard)
            XCTAssertThrowsError(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange))
            XCTAssertTrue(keyboard.writes.isEmpty)
        }
    }

    func testDoesNotAcceptUnrelatedOrShortReports() {
        let request: [UInt8] = [17, 255, 8, 0x2D, 0, 199] + Array(repeating: 0, count: 14)
        XCTAssertFalse(MXKeysBrightness.matches([], request: request))
        for offset in 0...5 {
            var other = request
            other[offset] ^= 1
            XCTAssertFalse(MXKeysBrightness.matches(other, request: request))
        }
    }

    func testLostWriteReplyRestoresBothKeys() {
        let keyboard = Keyboard()
        keyboard.loseSecondReply = true
        XCTAssertThrowsError(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange)) {
            guard case MXKeysBrightness.RecoveryFailure.rolledBack(let cause) = $0 else {
                return XCTFail("Unexpected recovery result: \($0)")
            }
            XCTAssertEqual(cause as? Failure, .invalidReply)
        }
        XCTAssertEqual(keyboard.flags, [199: 1, 200: 1])
    }

    func testEchoWithoutStateChangeIsNotSuccess() {
        let keyboard = Keyboard()
        keyboard.ignoreWrites = true
        XCTAssertThrowsError(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange)) {
            guard case MXKeysBrightness.RecoveryFailure.rolledBack(let cause) = $0 else {
                return XCTFail("Unexpected recovery result: \($0)")
            }
            XCTAssertEqual(cause as? Failure, .verificationMismatch)
        }
    }

    func testDisconnectDuringWriteReportsUnverifiedState() {
        let keyboard = Keyboard()
        keyboard.disconnect = true
        XCTAssertThrowsError(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange)) {
            guard case MXKeysBrightness.RecoveryFailure.unverified(let cause) = $0 else {
                return XCTFail("Unexpected recovery result: \($0)")
            }
            XCTAssertEqual(cause as? Failure, .invalidReply)
        }
    }

    func testInputMonitoringIsRequestedOnlyForUnknownAccessOnSupportedHardware() {
        typealias Check = MXKeysBrightness.Preflight
        XCTAssertEqual(Check(secureInput: false, supported: true, access: .unknown), .requestAccess)
        XCTAssertEqual(Check(secureInput: false, supported: true, access: .denied), .openSettings)
        XCTAssertEqual(Check(secureInput: false, supported: true, access: .granted), .ready)
        for access in [MXKeysBrightness.InputAccess.unknown, .denied, .granted] {
            XCTAssertEqual(Check(secureInput: false, supported: false, access: access), .unsupportedKeyboard)
            XCTAssertEqual(Check(secureInput: true, supported: true, access: access), .secureInput)
        }
    }

    func testSecureInputTakesPrecedenceOverPermissionHints() {
        for granted in [false, true] {
            XCTAssertEqual(MXKeysBrightness.AccessHint(secureInput: true, listenAccessGranted: granted), .secureInput)
        }
    }

    func testOnlySuggestInputMonitoringWhenAccessIsNotGranted() {
        XCTAssertEqual(MXKeysBrightness.AccessHint(secureInput: false, listenAccessGranted: false),
                       .checkInputMonitoring)
        XCTAssertEqual(MXKeysBrightness.AccessHint(secureInput: false, listenAccessGranted: true), .retry)
    }

    func testAlreadyNativeDoesNotWriteOrOfferAnUndo() throws {
        let keyboard = Keyboard()
        keyboard.flags = [199: 0, 200: 0]
        XCTAssertFalse(try MXKeysBrightness.setRoute(.native, exchange: keyboard.exchange))
        XCTAssertTrue(keyboard.writes.isEmpty)
    }

    func testErrorReportMustBelongToOutstandingRequest() {
        let request: [UInt8] = [17, 255, 8, 0x2D, 0, 199] + Array(repeating: 0, count: 14)
        let reply: [UInt8] = [17, 255, 255, 8, 0x2D, 7] + Array(repeating: 0, count: 14)
        XCTAssertEqual(MXKeysBrightness.errorCode(reply, request: request), 7)
        XCTAssertFalse(MXKeysBrightness.matches(reply, request: request))
        XCTAssertNil(MXKeysBrightness.errorCode([], request: request))
        XCTAssertNil(MXKeysBrightness.errorCode(reply, request: []))
        for index in 0...4 {
            var unrelated = reply
            unrelated[index] ^= 1
            XCTAssertNil(MXKeysBrightness.errorCode(unrelated, request: request))
        }
    }

    func testPreflightFailureDoesNotTriggerRollbackOrWrites() {
        let keyboard = Keyboard()
        XCTAssertThrowsError(try MXKeysBrightness.setRoute(.native) { operation, request in
            if operation == .read(200) { throw Failure.invalidReply }
            return try keyboard.exchange(operation, request)
        }) { XCTAssertEqual($0 as? Failure, .invalidReply) }
        XCTAssertTrue(keyboard.writes.isEmpty)
    }
}
