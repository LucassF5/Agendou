import AgendouCore
import Foundation

extension AgendaStore {
    /// The day a renewal counts from: the day after the current last day while the period runs (or on the
    /// day it ended), and today once it has ended or for versions without one. The renew form previews
    /// the period from this same day.
    public func renewalStart(of schedule: CategorySchedule) -> CivilDate {
        _ = revision
        let today = CivilCalendar.date(containing: now)
        guard let end = schedule.repeatsUntil else { return today }
        return max(CivilCalendar.date(containing: end.epochSeconds), today)
    }

    /// Extends the open version, keeping its rhythm. Only the future changes, so it works on versions
    /// that are no longer editable. Before the end it continues from the end. After the end it counts
    /// from today and the days in between stay without shifts: the version is closed at the first
    /// shift from today on and a new one, in the same phase, starts there.
    public func renewSchedule(_ schedule: CategorySchedule, period: RepeatPeriod) throws {
        guard schedule.endsAt == nil else { throw AgendaError.noOpenSchedule }
        if let category = schedule.category { try requireActive(category) }
        let start = renewalStart(of: schedule)
        let end = period.end(startingOn: start)
        guard end > max(schedule.repeatsUntil?.epochSeconds ?? now, now) else { throw AgendaError.invalidRepeatEnd }

        if let until = schedule.repeatsUntil, start > CivilCalendar.date(containing: until.epochSeconds) {
            try restart(schedule, on: start, until: end)
        } else {
            schedule.repeatsUntil = Date(epochSeconds: end)
        }
        try save()
    }

    /// Closes `schedule` and opens a copy of its rhythm from its first shift on `day` or later.
    private func restart(_ schedule: CategorySchedule, on day: CivilDate, until end: Int64) throws {
        guard var rhythm = version(of: schedule) else { throw AgendaError.noOpenSchedule }
        rhythm.endsAt = nil
        let dayStart = CivilCalendar.interval(of: day).lowerBound
        guard let anchor = rhythm.firstOccurrenceStart(atOrAfter: dayStart), anchor < end else {
            throw AgendaError.invalidRepeatEnd
        }
        schedule.endsAt = Date(epochSeconds: anchor)
        context.insert(
            CategorySchedule(
                category: schedule.category, workSeconds: schedule.workSeconds, restSeconds: schedule.restSeconds,
                anchorAt: Date(epochSeconds: anchor), startsAt: Date(epochSeconds: anchor),
                repeatsUntil: Date(epochSeconds: end), createdAt: Date(epochSeconds: now)))
    }

    /// Open versions of active categories whose period ends within 7 days or has already ended, soonest
    /// first.
    public func schedulesNeedingRenewal() -> [CategorySchedule] {
        let now = self.now
        return activeCategories().compactMap(openSchedule(of:))
            .filter { schedule in
                guard let end = schedule.repeatsUntil?.epochSeconds else { return false }
                return end - now <= 7 * 86_400
            }
            .sorted { ($0.repeatsUntil ?? .distantFuture) < ($1.repeatsUntil ?? .distantFuture) }
    }
}
