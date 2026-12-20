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
            Text("100% removes software dimming. It does not raise hardware brightness or boost HDR. "
                 + "Returning to Auto may brighten the screen.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
