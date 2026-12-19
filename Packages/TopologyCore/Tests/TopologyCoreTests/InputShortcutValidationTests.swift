import DisplayDomain
@testable import TopologyCore
import XCTest

final class InputShortcutValidationTests: XCTestCase {
    private let grave = KeyBinding(keyCode: 0x32, modifiers: KeyBinding.command)
    private let preset = KeyBinding(keyCode: 0x12, modifiers: KeyBinding.controlOptionCommand)

    func testProtectsTypingButAllowsCustomChords() {
        let registry = KeyboardShortcutRegistry()
        for mask in [0, KeyBinding.shift] {
            XCTAssertEqual(registry.inputShortcutIssue(.init(keyCode: 0, modifiers: mask)), .missingModifier)
        }
        for mask in [KeyBinding.option, KeyBinding.control, KeyBinding.command | KeyBinding.shift] {
            XCTAssertNil(registry.inputShortcutIssue(.init(keyCode: 0, modifiers: mask)))
        }
        XCTAssertNil(registry.inputShortcutIssue(grave))
    }

    func testReservesRecoveryEvenWithIncompleteOrOverriddenDefaults() throws {
        let recovery = try XCTUnwrap(HotkeyAction.reconnectAll.defaultBinding)
        var registry = KeyboardShortcutRegistry()
        XCTAssertEqual(registry.inputShortcutIssue(recovery), .recovery)
        registry.setBinding(grave, for: .reconnectAll)
        XCTAssertEqual(registry.inputShortcutIssue(recovery), .recovery)
        XCTAssertEqual(registry.inputShortcutIssue(grave), .alreadyAssigned)
    }

    func testEditExcludesOnlyItsOwnID() {
        var registry = KeyboardShortcutRegistry(bindings: [.faceLight: grave])
        registry.addInputSwitchBinding(.init(id: "desk", displayID: .init(rawValue: "monitor"),
                                             inputCode: 0x11, binding: preset))
        XCTAssertNil(registry.inputShortcutIssue(preset, editing: "desk"))
        XCTAssertEqual(registry.inputShortcutIssue(preset), .alreadyAssigned)
        XCTAssertEqual(registry.inputShortcutIssue(preset, editing: "other"), .alreadyAssigned)
        XCTAssertEqual(registry.inputShortcutIssue(grave, editing: "desk"), .alreadyAssigned)
    }

    func testRebindingPreservesLGTargetAndOtherPresetsAcrossRelaunch() throws {
        let display = DisplayRecordID(rawValue: "desk")
        var entry = InputSwitchBinding(displayID: display, inputCode: 0xD4, binding: preset, command: .lgAlternate)
        let other = InputSwitchBinding(displayID: display, inputCode: 0x11,
                                       binding: .init(keyCode: 0x13, modifiers: KeyBinding.controlOptionCommand))
        var registry = KeyboardShortcutRegistry(inputSwitchBindings: [entry, other])
        entry.binding = grave
        registry.addInputSwitchBinding(entry)
        let data = try JSONEncoder().encode(registry)
        let loaded = try JSONDecoder().decode(KeyboardShortcutRegistry.self, from: data)
        XCTAssertEqual(loaded.inputSwitchBindings, [entry, other])
        XCTAssertNil(loaded.inputShortcutIssue(preset))
        XCTAssertEqual(loaded.inputShortcutIssue(grave), .alreadyAssigned)
    }
}
