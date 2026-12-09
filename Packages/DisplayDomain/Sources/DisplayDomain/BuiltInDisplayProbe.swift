import Foundation

/// Finds the built-in panel's raw display id when nothing else can (issue #37).
///
/// A logically disabled display drops off every Core Graphics display list, and its CG UUID stops
/// resolving, so a safety net that looks the built-in up through either comes up empty in exactly
/// the state it exists for. The raw id outlives both: `CGDisplayIsBuiltin(id)` keeps answering
/// for a panel that is connected but disabled. So the last resort is to ask that question of the
/// ids directly — the ones we remember first, then the whole small range macOS hands out.
///
/// Pure and injected (`isBuiltIn` is `CGDisplayIsBuiltin` in the app) so the search order is tested
/// without a display.
public enum BuiltInDisplayProbe {
    /// The ids to scan when nothing remembered answers. macOS numbers displays from 1 and reuses
    /// small values; 4096 covers years of hot-plugging on one boot with room to spare, and each
    /// probe is a cheap in-process lookup.
    public static let scanRange: Range<UInt32> = 1..<4096

    /// Whether one id's Core Graphics answers describe a real built-in panel.
    ///
    /// `CGDisplayIsBuiltin` is a `boolean_t` that answers **-1**, not 0, for an id that names no
    /// display at all, alongside an all-ones vendor number. So "non-zero" accepts every unused id
    /// in the range (measured: 4…4095 on a MacBook Pro with one panel at id 1). Only exactly 1, with
    /// a vendor number that is not the error sentinel, is a panel. A connected-but-disabled
    /// built-in still answers this way, which is the whole point of the probe.
    public static func isRealBuiltIn(isBuiltinAnswer: Int32, vendorNumber: UInt32) -> Bool {
        isBuiltinAnswer == 1 && vendorNumber != UInt32.max
    }

    /// The first id that `isBuiltIn` accepts: each of `remembered` (non-zero, in order) first, then
    /// `scanRange`. Nil when no built-in panel answers at all — a desktop Mac, or a closed lid on a
    /// machine that reports the panel as gone.
    public static func find(remembered: [UInt32] = [],
                            scanRange: Range<UInt32> = BuiltInDisplayProbe.scanRange,
                            isBuiltIn: (UInt32) -> Bool) -> UInt32? {
        for id in remembered where id != 0 && isBuiltIn(id) { return id }
        return scanRange.first(where: isBuiltIn)
    }
}
