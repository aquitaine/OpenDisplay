#if os(macOS) && !PUBLIC_API_ONLY
import DisplayDomain
import OpenDisplayDesignSystem
import SwiftUI

/// ControlsCard is only presented for external displays.
struct BrightnessControlPicker: View {
    @EnvironmentObject private var model: AppModel
    let display: DisplayObservation

    var body: some View {
        ODDivider()
        ODRow("Brightness control") {
            Picker("Brightness control", selection: Binding(
                get: { model.prefersSoftwareBrightness(display) },
                set: { model.setSoftwareBrightness($0, for: display) }
            )) {
                Text("Auto").tag(false)
                Text("Software").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 190)
        }
        if model.prefersSoftwareBrightness(display) {
            Text("Uses the Software dimming level. Returning to Auto may remove dimming and brighten the screen.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
