#if os(macOS) && !PUBLIC_API_ONLY
import DisplayDomain
import OpenDisplayDesignSystem
import SwiftUI
import TopologyCore

/// ControlsCard is only presented for external displays.
struct BrightnessControlPicker: View {
    @EnvironmentObject private var model: AppModel
    let display: DisplayObservation

    var body: some View {
        ODDivider()
        ODRow("Brightness control") {
            Picker("Brightness control", selection: Binding(
                get: { model.externalBrightnessMode(display) },
                set: { model.selectBrightnessMode($0, for: display) }
            )) {
                Text("Auto").tag(ExternalBrightnessMode.auto)
                Text("Software").tag(ExternalBrightnessMode.software)
                Text("macOS").tag(ExternalBrightnessMode.system)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 220)
        }
        if let note = model.systemBrightnessNote[display.recordID] {
            Text(note).font(.caption).padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
        if model.usesSystemBrightness(display) {
            Text("Uses the macOS slider. Keep Software dimming at 100% for the full range.")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
                .fixedSize(horizontal: false, vertical: true)
        } else if model.prefersSoftwareBrightness(display) {
            Text("100% removes software dimming. It does not raise hardware brightness or boost HDR. "
                 + "Returning to Auto may brighten the screen.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
