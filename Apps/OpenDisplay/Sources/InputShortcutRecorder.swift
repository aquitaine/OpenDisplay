#if os(macOS)
import AppKit
import Carbon.HIToolbox
import OpenDisplayDesignSystem
import SwiftUI
import TopologyCore

@MainActor
extension KeyBinding {
    init(event: NSEvent) {
        let flags = event.modifierFlags
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= Self.control }
        if flags.contains(.option) { mask |= Self.option }
        if flags.contains(.shift) { mask |= Self.shift }
        if flags.contains(.command) { mask |= Self.command }
        self.init(keyCode: UInt32(event.keyCode), modifiers: mask)
    }

    var shortcutLabel: String {
        var prefix = ""
        if modifiers & Self.control != 0 { prefix += "⌃" }
        if modifiers & Self.option != 0 { prefix += "⌥" }
        if modifiers & Self.shift != 0 { prefix += "⇧" }
        if modifiers & Self.command != 0 { prefix += "⌘" }
        return prefix + keyName
    }

    private static let functionKeys: [UInt32] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]

    private static let specialKeys: [UInt32: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 71: "Clear", 76: "⌤",
        114: "Help", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    private var keyName: String {
        if let special = Self.specialKeys[keyCode] { return special }
        if let index = Self.functionKeys.firstIndex(of: keyCode) { return "F\(index + 1)" }
        let fallback = "Key \(keyCode)"
        guard let code = UInt16(exactly: keyCode),
              let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        return withExtendedLifetime((source, data)) {
            guard let bytes = CFDataGetBytePtr(data) else { return fallback }
            let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
            var state: UInt32 = 0
            var length = 0
            var buffer = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, buffer.count,
                                        &length, &buffer)
            guard status == noErr, length > 0 else { return fallback }
            let name = String(decoding: buffer.prefix(length), as: UTF16.self).uppercased()
            let keypad = [65, 67, 69, 75, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92].contains(keyCode)
            return keypad ? "Keypad \(name)" : name
        }
    }
}

/// Only the active sheet listens for key presses. Already registered OpenDisplay shortcuts
/// arrive through Carbon instead, so recording one cannot accidentally switch the monitor.
struct InputShortcutRecorder: View {
    @EnvironmentObject private var model: AppModel
    @Binding var binding: KeyBinding
    @Binding var recording: Bool
    @Binding var registrationFailed: Bool
    let issue: InputShortcutIssue?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: ODSpacing.xs) {
            HStack {
                Menu(binding.shortcutLabel) {
                    ForEach(1...9, id: \.self) { digit in
                        let preset = HotkeyDigitChords.binding(forDigit: digit)
                        Button(preset.shortcutLabel) { select(preset) }
                    }
                }
                .accessibilityLabel("Shortcut presets")
                Button("Record…") { start() }
                    .disabled(recording)
            }
            Group {
                if recording {
                    Text("Press a shortcut with ⌃, ⌥ or ⌘. Press Esc to cancel.")
                } else if let message {
                    Text(message).foregroundStyle(ODColor.danger)
                } else if binding.modifiers == KeyBinding.command && binding.keyCode == UInt32(kVK_ANSI_Grave) {
                    Text("macOS normally uses this shortcut to switch windows. It may take precedence.")
                } else {
                    Text("Global shortcuts can override shortcuts in other apps.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
        .onDisappear { stop() }
    }

    private var message: String? {
        switch issue {
        case .missingModifier: return "Include Control, Option or Command."
        case .recovery: return "Reserved for Reconnect All Displays."
        case .alreadyAssigned: return "That shortcut is already assigned."
        case nil: return registrationFailed ? "macOS refused this shortcut. Try another combination." : nil
        }
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
            guard event.type == .keyDown else {
                stop()
                return event
            }
            let shortcut = KeyBinding(event: event)
            if shortcut == HotkeyAction.reconnectAll.defaultBinding { return event }
            if event.isARepeat { return nil }
            if event.keyCode == kVK_Escape {
                stop()
            } else {
                select(shortcut)
            }
            return nil
        }
        guard monitor != nil else { return }
        model.inputShortcutRecorder = select
        recording = true
    }

    private func select(_ shortcut: KeyBinding) {
        stop()
        registrationFailed = false
        binding = shortcut
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        model.inputShortcutRecorder = nil
        recording = false
    }
}
#endif
