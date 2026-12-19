/// Validation for newly recorded shortcuts. Loading a saved registry stays backwards compatible.
public enum InputShortcutIssue: Equatable, Sendable {
    case missingModifier
    case recovery
    case alreadyAssigned
}

extension KeyboardShortcutRegistry {
    public func inputShortcutIssue(_ combo: KeyBinding, editing id: String? = nil) -> InputShortcutIssue? {
        // Reserve the rescue chord even if recovery has been disabled or overridden.
        if combo == HotkeyAction.reconnectAll.defaultBinding { return .recovery }
        guard combo.modifiers & (KeyBinding.command | KeyBinding.control | KeyBinding.option) != 0 else {
            return .missingModifier
        }
        if mergedWithDefaults().inputSwitchBindingConflicts(combo, excludingInputSwitchID: id) {
            return .alreadyAssigned
        }
        return nil
    }
}
