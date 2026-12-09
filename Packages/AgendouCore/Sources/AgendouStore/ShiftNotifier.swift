import AgendouCore
import Foundation
import Observation

/// A reminder ready to hand to the system: when it fires and what the day holds.
public struct PlannedReminder: Equatable, Sendable {
    public struct Shift: Equatable, Sendable {
        public var categoryName: String
        public var startsAt: Int64
        public var endsAt: Int64
    }

    public var day: CivilDate
    public var fireAt: Int64
    /// The shifts that start on `day`, in the order they start.
    public var shifts: [Shift]
}

/// Whether the system lets the app notify: `notDetermined` until the user answers the permission prompt.
public enum ReminderAuthorization: Equatable, Sendable {
    case notDetermined, denied, authorized
}

/// The system side of the reminders (local notifications), kept behind a protocol so it can be faked.
public protocol ReminderScheduling {
    /// What the system currently allows. Does not ask the user anything.
    func authorizationStatus() async -> ReminderAuthorization
    /// Asks the user for permission to notify; `true` when it is granted.
    func requestAuthorization() async -> Bool
    /// Removes every reminder scheduled before and schedules `reminders` in their place.
    func replaceAll(with reminders: [PlannedReminder]) async
}

/// The daily "you have a shift today" reminder: one per day with shifts, at a time the user picks.
///
/// Reminders are local and only cover the next `ShiftReminders.windowDays` days, so `resync()` runs
/// whenever the app opens or the agenda changes.
@Observable
public final class ShiftNotifier {
    @ObservationIgnored private let store: AgendaStore
    @ObservationIgnored private let scheduler: any ReminderScheduling
    @ObservationIgnored private let defaults: UserDefaults
    /// The last rebuild started; each new one waits for it, so rebuilds never overlap.
    @ObservationIgnored private var lastSync: Task<Void, Never>?

    public private(set) var isEnabled: Bool
    /// The system permission as last read, while the reminder is on. Lets the UI warn when iOS won't deliver.
    public private(set) var authorization = ReminderAuthorization.notDetermined
    public private(set) var hour: Int
    public private(set) var minute: Int

    private enum Key {
        static let enabled = "reminder.enabled"
        static let hour = "reminder.hour"
        static let minute = "reminder.minute"
    }

    public init(store: AgendaStore, scheduler: any ReminderScheduling, defaults: UserDefaults = .standard) {
        self.store = store
        self.scheduler = scheduler
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Key.enabled)
        hour = defaults.object(forKey: Key.hour) as? Int ?? 7
        minute = defaults.object(forKey: Key.minute) as? Int ?? 0
    }

    /// Turns the reminder on or off. Turning it on asks for permission first; when it is denied the
    /// reminder stays off and this returns `false`.
    @discardableResult
    public func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            let granted = await scheduler.requestAuthorization()
            authorization = granted ? .authorized : .denied
            if !granted {
                await resync()
                return false
            }
        }
        isEnabled = enabled
        defaults.set(enabled, forKey: Key.enabled)
        await resync()
        return true
    }

    /// Reads the system permission while the reminder is on, then reschedules. Asks for it only when it was
    /// never asked, so a reminder that is off never prompts. The preference is never changed here: a denied
    /// permission is reported through `authorization`, and the reminder stays on in case it is allowed later.
    public func refreshAuthorization() async {
        guard isEnabled else { return }
        var status = await scheduler.authorizationStatus()
        if status == .notDetermined {
            status = await scheduler.requestAuthorization() ? .authorized : .denied
        }
        authorization = status
        await resync()
    }

    public func setTime(hour: Int, minute: Int) async {
        self.hour = hour
        self.minute = minute
        defaults.set(hour, forKey: Key.hour)
        defaults.set(minute, forKey: Key.minute)
        await resync()
    }

    /// Rebuilds the scheduled reminders from the current agenda.
    ///
    /// Rebuilds run one after another. Each reads the settings and the agenda only once the previous one is
    /// done, so the last call always leaves the last state behind, with no stale reminders.
    public func resync() async {
        let previous = lastSync
        let sync = Task {
            await previous?.value
            await scheduler.replaceAll(with: isEnabled ? plannedReminders() : [])
        }
        lastSync = sync
        await sync.value
    }

    private func plannedReminders() -> [PlannedReminder] {
        let now = store.now
        let today = CivilCalendar.date(containing: now)
        let end = CivilCalendar.interval(of: today.adding(days: ShiftReminders.windowDays)).lowerBound
        let occurrences = store.expand(in: CivilCalendar.interval(of: today).lowerBound..<end).occurrences
        return ShiftReminders.plan(occurrences: occurrences, hour: hour, minute: minute, now: now)
            .map { reminder in
                PlannedReminder(
                    day: reminder.day, fireAt: reminder.fireAt,
                    shifts: reminder.shifts.map { shift in
                        PlannedReminder.Shift(
                            categoryName: store.category(id: shift.categoryID)?.name ?? "",
                            startsAt: shift.startsAt, endsAt: shift.endsAt)
                    })
            }
    }
}
