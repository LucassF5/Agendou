/// The usual shift of a category, offered when days are marked by hand on one without a schedule.
public nonisolated struct DefaultShiftTime: Equatable, Sendable {
    /// A week, the most the app's time fields offer.
    static let maxDurationMinutes = 7 * 24 * 60

    /// Minutes after midnight, workplace time.
    public var startMinute: Int
    public var durationMinutes: Int

    public init(startMinute: Int, durationMinutes: Int) {
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
    }

    var isValid: Bool {
        (0..<24 * 60).contains(startMinute) && (1...Self.maxDurationMinutes).contains(durationMinutes)
    }
}

extension ShiftCategory {
    public internal(set) var defaultTime: DefaultShiftTime? {
        get {
            guard let defaultStartMinute, let defaultDurationMinutes else { return nil }
            return DefaultShiftTime(startMinute: defaultStartMinute, durationMinutes: defaultDurationMinutes)
        }
        set {
            defaultStartMinute = newValue?.startMinute
            defaultDurationMinutes = newValue?.durationMinutes
        }
    }
}
