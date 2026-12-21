@testable import TopologyCore
import XCTest

final class SystemBrightnessCheckTests: XCTestCase {
    func testThirdPartySystemBrightnessRequiresExplicitSelection() {
        for mode in [ExternalBrightnessMode.auto, .software] {
            XCTAssertFalse(mode.usesDisplayServices(canChange: true, level: 0.5))
        }
    }

    func testSystemRequiresAdjustableValidLevel() {
        let system = ExternalBrightnessMode.system
        for value: Float in [0, 0.5, 1] {
            XCTAssertTrue(system.usesDisplayServices(canChange: true, level: value))
        }
        XCTAssertFalse(system.usesDisplayServices(canChange: false, level: 0.5))
        for value: Float? in [nil, .nan, .infinity, -1, 1.1] {
            XCTAssertFalse(system.usesDisplayServices(canChange: true, level: value))
        }
        XCTAssertEqual(ExternalBrightnessMode(rawValue: system.rawValue), system)
    }

    func testReadbackMustFollowSuccessfulWrite() {
        XCTAssertEqual(SystemBrightnessCheck.result(accepted: false, requested: 1, actual: 1), .rejected)
        XCTAssertEqual(SystemBrightnessCheck.result(accepted: true, requested: 1, actual: 0.2), .different)
        XCTAssertEqual(SystemBrightnessCheck.result(accepted: true, requested: 0.5, actual: 0.502), .matched)
    }

    func testInvalidReadbacksAndEndpoints() {
        for value: Float? in [nil, .nan, .infinity, -1, 1.01] {
            XCTAssertEqual(SystemBrightnessCheck.result(accepted: true, requested: 0, actual: value), .unavailable)
        }
        for value: Float in [0, 1] {
            XCTAssertEqual(SystemBrightnessCheck.result(accepted: true, requested: value, actual: value), .matched)
        }
    }
}
