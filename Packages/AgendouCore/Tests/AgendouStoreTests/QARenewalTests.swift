import AgendouCore
import Foundation
import Testing

@testable import AgendouStore

/// Regressions from the QA pass on renewing: months count from the start day, and a renewal after the end
/// counts from today.
struct QARenewalTests {
    private func agenda(anchor: Date, period: RepeatPeriod, now: Date) throws -> (TestAgenda, ShiftCategory) {
        let agenda = TestAgenda(now: now)
        let category = try agenda.store.createCategory(name: "UTI", color: .teal)
        try agenda.store.startFirstSchedule(
            for: category, workSeconds: 12 * hour, restSeconds: 36 * hour, anchorAt: anchor, startsAt: anchor,
            period: period)
        return (agenda, category)
    }

    /// What the renew form shows as "Vale até": the period's last day counted from `renewalStart`.
    private func previewedLastDay(_ agenda: TestAgenda, _ schedule: CategorySchedule, _ period: RepeatPeriod)
        -> CivilDate
    {
        period.lastDay(startingOn: agenda.store.renewalStart(of: schedule))
    }

    private func storedLastDay(_ schedule: CategorySchedule?) -> CivilDate? {
        schedule?.repeatsUntil.map { CivilCalendar.date(containing: $0.epochSeconds - 1) }
    }

    @Test func aCustomPeriodEndingOnTheThirtiethRenewedForAMonthGetsAWholeMonth() throws {
        let (agenda, category) = try agenda(
            anchor: at(2026, 10, 5, 7), period: .through(CivilDate(year: 2026, month: 10, day: 30)),
            now: at(2026, 10, 25, 12))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        #expect(agenda.store.schedulesNeedingRenewal().count == 1)

        try agenda.store.renewSchedule(schedule, period: .months(1))

        #expect(storedLastDay(schedule) == CivilDate(year: 2026, month: 11, day: 30))
        #expect(agenda.store.schedulesNeedingRenewal().isEmpty)
    }

    @Test func aFirstScheduleAnchoredOnTheThirtyFirstDoesNotAskForRenewalRightAway() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 31, 7), period: .months(1), now: at(2026, 10, 29, 12))
        #expect(storedLastDay(agenda.store.openSchedule(of: category)) == CivilDate(year: 2026, month: 11, day: 30))
        #expect(agenda.store.schedulesNeedingRenewal().isEmpty)
    }

    @Test func renewingTheEveningBeforeTheEndContinuesFromTheEnd() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 5, 7), period: .months(1), now: at(2026, 10, 5, 6))
        agenda.now = at(2026, 11, 4, 23)
        let schedule = try #require(agenda.store.openSchedule(of: category))

        try agenda.store.renewSchedule(schedule, period: .months(1))

        #expect(schedule.repeatsUntil == at(2026, 12, 5, 0))
        #expect(agenda.store.schedules(of: category).count == 1)
    }

    @Test func renewingOnTheDayItEndedHasNoGapToLeave() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 5, 7), period: .months(1), now: at(2026, 10, 5, 6))
        agenda.now = at(2026, 11, 5, 12)
        let schedule = try #require(agenda.store.openSchedule(of: category))

        try agenda.store.renewSchedule(schedule, period: .months(1))

        #expect(schedule.repeatsUntil == at(2026, 12, 5, 0))
        #expect(agenda.store.schedules(of: category).count == 1)
    }

    @Test func renewingAfterTheEndKeepsTodaysShiftInProgress() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 5, 7), period: .months(1), now: at(2026, 10, 5, 6))
        agenda.now = at(2027, 1, 11, 12)
        let schedule = try #require(agenda.store.openSchedule(of: category))

        try agenda.store.renewSchedule(schedule, period: .months(1))

        #expect(storedLastDay(agenda.store.openSchedule(of: category)) == CivilDate(year: 2027, month: 2, day: 10))
        #expect(agenda.store.currentOrNextShift()?.startsAt == at(2027, 1, 11, 7).epochSeconds)
        #expect(agenda.month(2027, 1).occurrences.first?.startsAt == at(2027, 1, 11, 7).epochSeconds)
    }

    @Test func deletingTheRenewalOfAnEndedScheduleBringsBackTheEndedOne() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 5, 7), period: .months(1), now: at(2026, 10, 5, 6))
        agenda.now = at(2027, 1, 10, 12)
        let schedule = try #require(agenda.store.openSchedule(of: category))
        let before = agenda.month(2026, 11)
        try agenda.store.renewSchedule(schedule, period: .months(1))
        let renewed = try #require(agenda.store.openSchedule(of: category))
        #expect(renewed.id != schedule.id)
        #expect(agenda.store.previousSchedule(of: renewed)?.id == schedule.id)

        try agenda.store.deleteSchedule(renewed)

        #expect(agenda.store.openSchedule(of: category)?.id == schedule.id)
        #expect(schedule.repeatsUntil == at(2026, 11, 5, 0))
        #expect(agenda.month(2026, 11) == before)
        #expect(agenda.month(2027, 1).occurrences.isEmpty)
    }

    @Test func anEndedScheduleCannotBeRenewedToADayBeforeToday() throws {
        let (agenda, category) = try agenda(anchor: at(2026, 10, 5, 7), period: .months(1), now: at(2026, 10, 5, 6))
        agenda.now = at(2027, 1, 10, 12)
        let schedule = try #require(agenda.store.openSchedule(of: category))

        #expect(throws: AgendaError.invalidRepeatEnd) {
            try agenda.store.renewSchedule(schedule, period: .through(CivilDate(year: 2026, month: 12, day: 31)))
        }
        // Today is an off day of this rhythm: a renewal through today would have no shift at all.
        #expect(throws: AgendaError.invalidRepeatEnd) {
            try agenda.store.renewSchedule(schedule, period: .through(CivilDate(year: 2027, month: 1, day: 10)))
        }
        #expect(agenda.store.schedules(of: category).count == 1)
        #expect(schedule.endsAt == nil)
    }

    /// The form's "Vale até" and the stored end come from the same start and the same function.
    @Test(arguments: [
        ("2026-10-25", RepeatPeriod.months(1)),
        ("2026-10-25", RepeatPeriod.months(6)),
        ("2026-11-05", RepeatPeriod.months(3)),
        ("2027-01-10", RepeatPeriod.months(1)),
        ("2027-03-31", RepeatPeriod.months(1)),
        ("2027-01-10", RepeatPeriod.through(CivilDate(year: 2027, month: 2, day: 14))),
    ])
    func thePreviewedLastDayIsTheOneSaved(today: String, period: RepeatPeriod) throws {
        let (agenda, category) = try agenda(
            anchor: at(2026, 10, 5, 7), period: .through(CivilDate(year: 2026, month: 10, day: 30)),
            now: at(2026, 10, 5, 6))
        let today = try #require(CivilDate(string: today))
        agenda.now = Date(epochSeconds: CivilCalendar.instant(of: today, hour: 12, minute: 0))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        let previewed = previewedLastDay(agenda, schedule, period)

        try agenda.store.renewSchedule(schedule, period: period)

        #expect(storedLastDay(agenda.store.openSchedule(of: category)) == previewed)
    }
}
