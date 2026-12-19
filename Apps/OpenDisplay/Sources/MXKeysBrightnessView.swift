#if os(macOS) && !PUBLIC_API_ONLY
import SwiftUI
import TopologyCore

/// Keep the undo token across Settings window closes, but never persist a keyboard identity.
@MainActor
final class MXKeysController: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var undoConnection: UInt64?

    func change(undo: Bool) async {
        guard !busy, !undo || undoConnection != nil else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let result = try await MXKeysDevice.change(undoConnection: undo ? undoConnection : nil)
            if undo {
                undoConnection = nil
                message = "Both brightness keys are routed to Logitech again."
            } else {
                if result.changed { undoConnection = result.connection }
                message = "Both keys reported native brightness mode. Try the brightness keys now."
            }
        } catch MXKeysDevice.Failure.noSingleKeyboard {
            message = "Connect exactly one supported MX Keys over Bluetooth and try again."
        } catch MXKeysDevice.Failure.connectionChanged {
            message = "The keyboard connection changed. Restart Options+ to reapply its assignments."
        } catch MXKeysBrightness.Failure.incompatibleMapping {
            message = "Unexpected key assignments or reporting flags. No changes made."
        } catch MXKeysBrightness.Failure.unsupported {
            message = "This keyboard does not report the supported HID++ feature version."
        } catch MXKeysBrightness.Failure.rolledBack {
            message = "The change failed. Both keys were verified in their previous mode."
        } catch MXKeysBrightness.Failure.unverified {
            message = "Could not verify both keys. Restart Options+ to reapply its assignments."
        } catch {
            message = "Could not read the keyboard. Check input permissions, wake the keyboard and try again."
        }
    }
}

struct MXKeysBrightnessView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: MXKeysController
    @State private var confirming = false

    var body: some View {
        if model.settings.mediaKeyInterceptionEnabled || controller.undoConnection != nil || controller.busy {
            DisclosureGroup("Logitech MX Keys (Bluetooth)") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("For the original MX Keys with both brightness keys set to their defaults in Options+. "
                         + "Reapply after reconnecting or restarting Options+ if needed.")
                    HStack {
                        Button("Use native brightness keys…") { confirming = true }
                            .disabled(!model.mediaKeysActive)
                        if controller.undoConnection != nil {
                            Button("Undo") { Task { await controller.change(undo: true) } }
                        }
                        if controller.busy { ProgressView().controlSize(.small) }
                    }
                    .disabled(controller.busy)
                    if let message = controller.message { Text(message) }
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .alert("Use native MX Keys brightness controls?", isPresented: $confirming) {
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
