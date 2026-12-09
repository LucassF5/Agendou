import Foundation

/// One reminder for a day with shifts: when to fire and the shifts that start that day.
public struct ShiftReminder: Equatable, Sendable {
    public var day: CivilDate
    public var fireAt: Int64
    /// The shifts that start on `day`, in the order they start.
    public var shifts: [Occurrence]
}

public enum ShiftReminders {
    /// How many days ahead reminders are scheduled; the app refreshes them every time it opens.
    public static let windowDays = 30

    /// The longest lead a reminder gets before the day's earliest shift starts.
    private static let maxLeadSeconds: Int64 = 3_600

    /// One reminder per day that has a shift starting in it, fired at `hour:minute` workplace time.
    ///
    /// The reminder never comes after the day's earliest shift starts: when that shift starts less than
    /// `maxLeadSeconds` after the chosen time, the reminder comes `maxLeadSeconds` before it instead,
    /// but never before 00:00 of that day.
    ///
    /// A shift belongs to the day it starts, so one that crosses midnight does not add a second day.
    /// The window is `windowDays` civil days from today; a reminder whose time has already passed is dropped.
    public static func plan(
        occurrences: [Occurrence], hour: Int, minute: Int, now: Int64, windowDays: Int = windowDays
    ) -> [ShiftReminder] {
        let today = CivilCalendar.date(containing: now)
        let last = today.adding(days: windowDays - 1)
        let byDay = Dictionary(grouping: occurrences, by: { CivilCalendar.date(containing: $0.startsAt) })
        return byDay.keys
            .filter { $0 >= today && $0 <= last }
            .sorted()
            .compactMap { day in
                guard let shifts = byDay[day], let earliest = shifts.map(\.startsAt).min() else { return nil }
                let chosen = CivilCalendar.instant(of: day, hour: hour, minute: minute)
                let beforeEarliest = earliest - maxLeadSeconds
                let midnight = CivilCalendar.instant(of: day, hour: 0, minute: 0)
                let fireAt = max(min(chosen, beforeEarliest), midnight)
                guard fireAt > now else { return nil }
                return ShiftReminder(
                    day: day, fireAt: fireAt,
                    shifts: shifts.sorted {
                        ($0.startsAt, $0.categoryID.uuidString) < ($1.startsAt, $1.categoryID.uuidString)
                    })
            }
    }
}
