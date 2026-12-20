@testable import TopologyCore
import XCTest

final class SystemBrightnessCheckTests: XCTestCase {
    func testAutoRequiresActiveHDRAndReadableSystemBrightness() {
        let auto = ExternalBrightnessMode.auto
        XCTAssertTrue(auto.usesDisplayServices(hdrEnabled: true, canChange: true, level: 0))
        XCTAssertFalse(auto.usesDisplayServices(hdrEnabled: false, canChange: true, level: 0.7))
        XCTAssertFalse(auto.usesDisplayServices(hdrEnabled: true, canChange: false, level: 1))
        for value: Float? in [nil, .nan, -1, 1.1] {
            XCTAssertFalse(auto.usesDisplayServices(hdrEnabled: true, canChange: true, level: value))
        }
    }

    func testManualModesOverrideAutomaticChoice() {
        let software = ExternalBrightnessMode.software
        let system = ExternalBrightnessMode.system
        XCTAssertFalse(software.usesDisplayServices(hdrEnabled: true, canChange: true, level: 1))
        XCTAssertTrue(system.usesDisplayServices(hdrEnabled: false, canChange: true, level: 0.5))
        XCTAssertFalse(system.usesDisplayServices(hdrEnabled: true, canChange: false, level: 0.5))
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
