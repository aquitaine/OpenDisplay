import Foundation

/// Tells a running app that something outside its own controls (the CLI, a Shortcuts intent) wrote a
/// display's brightness (issue #51). Carries no payload on purpose: any process can post a
/// distributed notification, so it is only ever a hint to re-read the hardware, never a value to
/// trust.
public enum ExternalBrightnessChange {
    /// The `DistributedNotificationCenter` name the app listens on.
    public static let notificationName = "dev.opendisplay.brightnessChanged"

    #if os(macOS)
    /// Call after a brightness write that bypassed the app's model.
    public static func post() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(notificationName), object: nil, userInfo: nil, deliverImmediately: true)
    }
    #endif
}
