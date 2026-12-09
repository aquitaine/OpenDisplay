import XCTest
@testable import DisplayDomain

/// Issue #37: the built-in is found by raw id even when nothing lists it.
final class BuiltInDisplayProbeTests: XCTestCase {
    func testARememberedIdIsTriedBeforeTheScan() {
        var asked: [UInt32] = []
        let found = BuiltInDisplayProbe.find(remembered: [9], scanRange: 1..<20) { id in
            asked.append(id)
            return id == 9 || id == 2
        }
        XCTAssertEqual(found, 9)
        XCTAssertEqual(asked, [9], "a remembered id that answers ends the search")
    }

    func testAStaleRememberedIdFallsThroughToTheScan() {
        XCTAssertEqual(BuiltInDisplayProbe.find(remembered: [0, 40], scanRange: 1..<20) { $0 == 3 }, 3)
    }

    func testZeroIsNeverProbed() {
        var asked: [UInt32] = []
        _ = BuiltInDisplayProbe.find(remembered: [0], scanRange: 1..<3) { asked.append($0); return false }
        XCTAssertFalse(asked.contains(0))
    }

    func testADesktopMacHasNoBuiltIn() {
        XCTAssertNil(BuiltInDisplayProbe.find(remembered: [5]) { _ in false })
    }

    func testTheDefaultScanCoversSmallAndLargeIds() {
        XCTAssertTrue(BuiltInDisplayProbe.scanRange.contains(1))
        XCTAssertTrue(BuiltInDisplayProbe.scanRange.contains(4095))
    }

    /// Measured on a MacBook Pro: id 1 is the panel, id 3 a known-but-unplugged external, ids 4+
    /// name nothing and answer -1 with an all-ones vendor.
    func testOnlyARealPanelCountsAsBuiltIn() {
        XCTAssertTrue(BuiltInDisplayProbe.isRealBuiltIn(isBuiltinAnswer: 1, vendorNumber: 1552))
        XCTAssertFalse(BuiltInDisplayProbe.isRealBuiltIn(isBuiltinAnswer: 0, vendorNumber: 7789))
        XCTAssertFalse(BuiltInDisplayProbe.isRealBuiltIn(isBuiltinAnswer: -1, vendorNumber: .max),
                       "an unused id answers -1, which is non-zero but not a panel")
        XCTAssertFalse(BuiltInDisplayProbe.isRealBuiltIn(isBuiltinAnswer: 1, vendorNumber: .max))
    }
}
