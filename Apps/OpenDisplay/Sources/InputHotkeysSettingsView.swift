#if os(macOS)
import DisplayDomain
import OpenDisplayDesignSystem
import SwiftUI
import TopologyCore

/// Keep the original one-click digit presets alongside custom recording.
enum HotkeyDigitChords {
    /// Carbon ANSI virtual key codes for the digit row, keyed by the digit itself (1...9).
    private static let keyCodesByDigit: [Int: UInt32] = [
        1: 0x12, 2: 0x13, 3: 0x14, 4: 0x15, 5: 0x17, 6: 0x16, 7: 0x1A, 8: 0x1C, 9: 0x19
    ]
    private static let fallbackDigit = 1

    static func binding(forDigit digit: Int) -> KeyBinding {
        let keyCode = keyCodesByDigit[digit] ?? keyCodesByDigit[fallbackDigit] ?? 0
        return KeyBinding(keyCode: keyCode, modifiers: KeyBinding.controlOptionCommand)
    }
}

/// Settings → Health & Recovery section for input-switch hotkeys: lists the configured bindings and
/// lets the user add or remove one. Reuses `AppModel.setInputSource`'s DDC path end to end — this
/// view only edits which chord targets which (display, input code) pair.
struct InputHotkeySection: View {
    @EnvironmentObject private var model: AppModel
    @State private var isAddingBinding = false

    private var externalDisplays: [DisplayObservation] {
        model.displays.filter { $0.displayClass != .builtIn }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ODSpacing.sm) {
            Text("Input hotkeys").font(.title3)
            Text("Jump a display straight to an input (HDMI, DisplayPort, USB-C\u{2026}) with a global shortcut.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach(model.settings.hotkeyShortcuts.inputSwitchBindings) { entry in
                InputHotkeyRow(entry: entry)
            }

            Button {
                isAddingBinding = true
            } label: {
                Label("Add input hotkey\u{2026}", systemImage: "plus")
            }
            .disabled(externalDisplays.isEmpty)
        }
        .sheet(isPresented: $isAddingBinding) {
            InputHotkeySheet(isPresented: $isAddingBinding)
        }
    }
}

/// One configured binding: display name, input name, and its chord, with a remove button.
private struct InputHotkeyRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: InputSwitchBinding
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: ODSpacing.xs) {
            ODRow(rowLabel, secondary: entry.binding.shortcutLabel) {
                Button {
                    editing = true
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit shortcut for \(rowLabel)")
                .sheet(isPresented: $editing) {
                    InputHotkeySheet(isPresented: $editing, existing: entry)
                }
                Button {
                    model.removeInputSwitchHotkey(id: entry.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove shortcut for \(rowLabel)")
            }
            if model.unregisteredInputHotkeyIDs.contains(entry.id) {
                Label("macOS didn't register this shortcut. Another app may already use it.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(ODColor.danger)
            }
        }
    }

    private var rowLabel: String {
        let input = entry.command.inputName(entry.inputCode)
        let suffix = entry.command == .lgAlternate ? " (LG alternate)" : ""
        return "\(displayLabel) \u{2192} \(input)\(suffix)"
    }

    private var displayLabel: String {
        model.records[entry.displayID]?.displayName ?? entry.displayID.rawValue
    }
}

/// Editing only changes the chord, so even an offline monitor keeps its identity and custom code.
private struct InputHotkeySheet: View {
    @EnvironmentObject private var model: AppModel
    @Binding var isPresented: Bool

    @State private var selectedDisplayID: DisplayRecordID?
    @State private var selectedCommand: InputSwitchCommand = .standard
    /// A named input's code, or `customInputTag` when the user types their own hex value.
    @State private var selectedInputCode = InputSwitchCommand.standard.inputs.first?.code ?? 0
    @State private var customInputHex = ""
    let existing: InputSwitchBinding?
    @State private var candidateBinding: KeyBinding
    @State private var recording = false
    @State private var registrationFailed = false
    @State private var testStatus: String?
    @State private var isTesting = false

    private static let customInputTag = -1

    /// The value the binding will carry, or nil while a custom value doesn't parse as 0x00...0xFF.
    private var inputCode: Int? {
        guard selectedInputCode == Self.customInputTag else { return selectedInputCode }
        let trimmed = customInputHex.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = trimmed.hasPrefix("0x") ? String(trimmed.dropFirst(2)) : trimmed
        guard let value = Int(digits, radix: 16), (0...0xFF).contains(value) else { return nil }
        return value
    }

    private func candidate(displayID: DisplayRecordID, inputCode: Int) -> InputSwitchBinding {
        InputSwitchBinding(displayID: displayID, inputCode: inputCode, binding: candidateBinding,
                           command: selectedCommand)
    }

    private var externalDisplays: [DisplayObservation] {
        model.displays.filter { $0.displayClass != .builtIn }
    }

    init(isPresented: Binding<Bool>, existing: InputSwitchBinding? = nil) {
        _isPresented = isPresented
        self.existing = existing
        _candidateBinding = State(initialValue: existing?.binding ?? HotkeyDigitChords.binding(forDigit: 1))
    }

    private var issue: InputShortcutIssue? {
        model.settings.hotkeyShortcuts.inputShortcutIssue(candidateBinding, editing: existing?.id)
    }

    private var canSave: Bool {
        guard !recording, issue == nil, !isTesting else { return false }
        if let existing {
            return existing.binding != candidateBinding || model.unregisteredInputHotkeyIDs.contains(existing.id)
        }
        return selectedDisplayID != nil && inputCode != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ODSpacing.md) {
            if let existing {
                Text("Edit input hotkey").font(.headline)
                let name = model.records[existing.displayID]?.displayName ?? existing.displayID.rawValue
                Text("\(name) → \(existing.command.inputName(existing.inputCode))")
            } else {
                Text("Add input hotkey").font(.headline)
                inputFields
            }

            InputShortcutRecorder(binding: $candidateBinding, recording: $recording,
                                  registrationFailed: $registrationFailed, issue: issue)
            HStack {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Add" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(ODSpacing.lg)
        .frame(width: 380)
        .onAppear { selectedDisplayID = externalDisplays.first?.recordID }
    }

    private var inputFields: some View {
        Group {
            Picker("Display", selection: $selectedDisplayID) {
                ForEach(externalDisplays, id: \.recordID) { display in
                    Text(model.displayName(for: display)).tag(display.recordID as DisplayRecordID?)
                }
            }
            Picker("Command", selection: $selectedCommand) {
                ForEach(InputSwitchCommand.allCases, id: \.self) { command in
                    Text(command.label).tag(command)
                }
            }
            .onChange(of: selectedCommand) { _, command in
                selectedInputCode = command.inputs.first?.code ?? 0
                testStatus = nil
            }
            if selectedCommand == .lgAlternate {
                Text("For LG monitors that ignore the standard input command for some inputs, often USB-C. "
                     + "The USB-C value differs by model: if one doesn't work, try the other, or a custom value.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Input", selection: $selectedInputCode) {
                ForEach(selectedCommand.inputs, id: \.code) { input in
                    Text(String(format: "%@ (0x%02X)", input.name, input.code)).tag(input.code)
                }
                Divider()
                Text("Custom value\u{2026}").tag(Self.customInputTag)
            }
            .onChange(of: selectedInputCode) { _, _ in testStatus = nil }
            if selectedInputCode == Self.customInputTag {
                TextField("Hex value, e.g. 0xD2", text: $customInputHex)
                    .textFieldStyle(.roundedBorder)
                if !customInputHex.isEmpty, inputCode == nil {
                    Text("Enter a hex value from 0x00 to 0xFF.").font(.caption).foregroundStyle(ODColor.danger)
                }
            }
            HStack {
                Button("Test") { runTest() }
                    .disabled(selectedDisplayID == nil || inputCode == nil || isTesting)
                if let testStatus {
                    Text(testStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        let entry: InputSwitchBinding
        if var edited = existing {
            edited.binding = candidateBinding
            entry = edited
        } else {
            guard let displayID = selectedDisplayID, let inputCode else { return }
            entry = candidate(displayID: displayID, inputCode: inputCode)
        }
        if model.saveInputSwitchHotkey(entry) {
            isPresented = false
        } else {
            registrationFailed = true
        }
    }

    /// Sends the command once. Reports "Sent" rather than "Switched": a DDC write has no
    /// acknowledgement, so only the monitor itself can show whether it took.
    private func runTest() {
        guard let displayID = selectedDisplayID, let inputCode else { return }
        let entry = candidate(displayID: displayID, inputCode: inputCode)
        isTesting = true
        testStatus = "Sending\u{2026}"
        Task {
            let failure = await model.testInputSwitch(entry)
            testStatus = failure.map { "Not sent: display \($0)." }
                ?? "Sent. If the monitor didn't switch, try another value."
            isTesting = false
        }
    }
}
#endif
