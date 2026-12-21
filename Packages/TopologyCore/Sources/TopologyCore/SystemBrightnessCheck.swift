public enum ExternalBrightnessMode: String, Sendable {
    case auto, software, system

    public func usesDisplayServices(canChange: Bool, level: Float?) -> Bool {
        self == .system && canChange && SystemBrightnessCheck.valid(level) != nil
    }
}

public enum SystemBrightnessCheck {
    public enum Result: Equatable, Sendable { case rejected, unavailable, different, matched }

    public static func valid(_ value: Float?) -> Float? {
        guard let value, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }

    public static func result(accepted: Bool, requested: Float, actual: Float?) -> Result {
        guard accepted else { return .rejected }
        guard let actual = valid(actual), let requested = valid(requested) else { return .unavailable }
        return abs(actual - requested) <= 0.005 ? .matched : .different
    }
}
