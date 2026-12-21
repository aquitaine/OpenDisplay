#if os(macOS) && !PUBLIC_API_ONLY
import Carbon.HIToolbox
import IOKit.hidsystem
import SwiftUI
import TopologyCore

/// Keep the undo token across Settings window closes, but never persist a keyboard identity.
@MainActor
final class MXKeysController: ObservableObject {
    @Published private(set) var showInputMonitoring = false
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var undoConnection: UInt64?

    func change(undo: Bool) async {
        guard !busy, !undo || undoConnection != nil else { return }
        showInputMonitoring = false
        guard prepareKeyboard() else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let result = try await MXKeysDevice.change(undoConnection: undo ? undoConnection : nil)
            if undo {
                undoConnection = nil
                message = "Both brightness keys are routed to Logitech again."
            } else if result.changed {
                undoConnection = result.connection
                message = "Both brightness keys switched to native mode. Try them now."
            } else {
                if undoConnection != result.connection { undoConnection = nil }
                message = "Both brightness keys are already in native mode. No changes made."
            }
        } catch MXKeysBrightness.RecoveryFailure.rolledBack(let cause) {
            message = detail(cause) + " Both previous key settings were restored and verified."
        } catch MXKeysBrightness.RecoveryFailure.unverified(let cause) {
            message = detail(cause) + " Could not verify both keys. Restart Options+ to reapply its assignments."
        } catch {
            message = detail(error)
        }
    }

    // Called only for a confirmed action or Undo. Never resume a write from a permission callback.
    private func prepareKeyboard() -> Bool {
        let access: MXKeysBrightness.InputAccess
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: access = .granted
        case kIOHIDAccessTypeUnknown: access = .unknown
        default: access = .denied
        }
        let step = MXKeysBrightness.Preflight(secureInput: IsSecureEventInputEnabled(),
                                              supported: MXKeysDevice.hasSupportedKeyboard(), access: access)
        switch step {
        case .secureInput:
            message = "Secure Input is active. Finish the protected session and try again."
        case .unsupportedKeyboard:
            message = "Connect one supported Bluetooth keyboard and try again."
        case .requestAccess, .openSettings:
            if step == .requestAccess { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
            showInputMonitoring = true
            message = "Allow Input Monitoring for OpenDisplay, then retry. Relaunch if macOS asks."
        case .ready:
            return true
        }
        return false
    }

    private func detail(_ error: Error) -> String {
        switch error {
        case MXKeysDevice.Failure.noSingleKeyboard:
            return "Connect exactly one supported MX Keys over Bluetooth and try again."
        case MXKeysDevice.Failure.connectionChanged:
            return "Keyboard connection changed. Restart Options+ to reapply its assignments."
        case MXKeysDevice.Failure.noRunLoop:
            return "Could not start the keyboard response loop."
        case MXKeysDevice.Failure.open(let status):
            return "Could not open the keyboard (IOKit \(hex(status)))." + accessHint(status)
        case MXKeysDevice.Failure.send(let operation, let status):
            return "Could not send HID++ request to \(operation.label) (IOKit \(hex(status)))."
                + accessHint(status)
        case MXKeysDevice.Failure.timeout(let operation):
            return "No HID++ reply within 1.5 s while trying to \(operation.label). Wake the keyboard and retry."
        case MXKeysDevice.Failure.rejected(let operation, let code):
            return "Keyboard rejected the request to \(operation.label) (HID++ \(String(format: "0x%02X", code)))."
        case MXKeysBrightness.Failure.incompatibleMapping:
            return "Unexpected key assignments or reporting flags. No changes made."
        case MXKeysBrightness.Failure.unsupported:
            return "This keyboard does not report the supported HID++ feature version."
        case MXKeysBrightness.Failure.verificationMismatch:
            return "The keyboard did not confirm the requested brightness mode."
        default:
            return "Unexpected HID++ response from the keyboard."
        }
    }

    // Carbon requires the main thread. Check only after a real denial, including during Undo.
    private func accessHint(_ status: Int32) -> String {
        guard status == kIOReturnNotPermitted else { return "" }
        let hint = MXKeysBrightness.AccessHint(
            secureInput: IsSecureEventInputEnabled(),
            listenAccessGranted: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        )
        switch hint {
        case .secureInput:
            return " Secure Input is active. Finish entering passwords or close the app using secure input, then retry."
        case .checkInputMonitoring:
            showInputMonitoring = true
            return " Check OpenDisplay in Privacy & Security → Input Monitoring, then relaunch OpenDisplay."
        case .retry:
            return " macOS reports listening access is granted. Wake or reconnect the keyboard and retry."
        }
    }

    private func hex(_ status: Int32) -> String {
        String(format: "0x%08X", UInt32(bitPattern: status))
    }
}

private extension MXKeysBrightness.Operation {
    var label: String {
        switch self {
        case .discover: "discover the brightness controls"
        case .read(let control): "read CID \(control)"
        case .write(let control): "write CID \(control)"
        }
    }
}

struct MXKeysBrightnessView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: MXKeysController
    @State private var confirming = false
    private let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")

    var body: some View {
        if model.settings.mediaKeyInterceptionEnabled || controller.undoConnection != nil || controller.busy {
            DisclosureGroup("Keyboard brightness controls") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Optional fix for missing display brightness events. Skip it if your keys already work. "
                         + "Currently supported: original MX Keys over Bluetooth with default Options+ assignments. "
                         + "Direct keyboard access requires Input Monitoring.")
                    if !MediaKeyTap.isAccessibilityTrusted {
                        Button("Request Accessibility Access…") { MediaKeyTap.promptForAccessibility() }
                    } else if !model.mediaKeysActive && model.settings.mediaKeyInterceptionEnabled {
                        Text("Turn media keys off and on to restart the listener.")
                    }
                    HStack {
                        Button("Use native brightness keys…") { confirming = true }
                            .disabled(!model.mediaKeysActive)
                        if controller.undoConnection != nil {
                            Button("Undo") { Task { await controller.change(undo: true) } }
                        }
                        if controller.busy { ProgressView().controlSize(.small) }
                    }
                    .disabled(controller.busy)
                    if let message = controller.message { Text(message).textSelection(.enabled) }
                    if controller.showInputMonitoring, let url = settingsURL {
                        Button("Open Input Monitoring Settings…") { NSWorkspace.shared.open(url) }
                            .controlSize(.small)
                    }
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .alert("Use native brightness keys?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Use native keys") {
                    guard model.mediaKeysActive else { return }
                    Task { await controller.change(undo: false) }
                }
            } message: {
                Text("This temporarily bypasses Options+ for both brightness keys, including custom actions. "
                     + "OpenDisplay cannot check your Options+ profile. Undo here before quitting "
                     + "or restart Options+ to restore its assignments.")
            }
        }
    }
}
#endif
