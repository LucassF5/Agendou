import Foundation
import Testing

@testable import AgendouCore

/// A cancellation and the extra that replaces its generated shift are one adjusted shift, wherever the
/// extra starts: linked by id ("Editar horário"), at the same start, or overlapping the cancelled shift.
struct AdjustmentPairingTests {
    private let category = UUID()
    private let other = UUID()
    private let scheduleID = UUID()

    private func at(_ day: Int, _ hour: Int) -> Int64 {
        CivilCalendar.instant(of: CivilDate(year: 2026, month: 10, day: day), hour: hour, minute: 0)
    }

    private func dayRange(_ day: Int) -> Range<Int64> {
        CivilCalendar.interval(of: CivilDate(year: 2026, month: 10, day: day))
    }

    /// 12x36 from Oct 1 at `hour`: Oct 1, 3, 5, ... lasting 12 hours.
    private func schedule(hour: Int = 7) -> ScheduleVersion {
        ScheduleVersion(
            id: scheduleID, categoryID: category, workSeconds: 43_200, restSeconds: 129_600,
            anchorAt: at(1, hour), startsAt: at(1, hour), endsAt: nil)
    }

    private func cancellation(_ start: Int64, id: UUID = UUID(), categoryID: UUID? = nil) -> Override {
        Override(
            id: id, categoryID: categoryID ?? category, kind: .cancellation, startsAt: start, endsAt: start + 43_200)
    }

    private func extra(_ start: Int64, _ end: Int64, id: UUID = UUID(), categoryID: UUID? = nil) -> Override {
        Override(id: id, categoryID: categoryID ?? category, kind: .extra, startsAt: start, endsAt: end)
    }

    @Test func aLinkedExtraAtAnotherTimeIsTheAdjustment() {
        let cut = cancellation(at(1, 7))
        let extra = extra(at(1, 9), at(1, 21), id: Override.adjustmentExtraID(for: cut.id))

        let day = ScheduleEngine.expand(schedules: [schedule()], overrides: [cut, extra], in: dayRange(1))

        #expect(
            day.occurrences == [
                Occurrence(
                    categoryID: category, startsAt: at(1, 9), endsAt: at(1, 21),
                    origin: .adjusted(overrideID: extra.id, scheduleID: scheduleID), movedFrom: at(1, 7))
            ])
        #expect(day.cancelled.isEmpty)
    }

    /// An extra marked by hand over a cancelled shift (overtime 13–19) is not its adjustment: the shift
    /// stays cancelled and the extra stays an extra.
    @Test func anUnlinkedOverlappingExtraIsNotTheAdjustment() {
        let extra = extra(at(1, 13), at(1, 19))
        let overrides = [cancellation(at(1, 7)), extra]

        let day = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(1))

        #expect(day.cancelled.map(\.startsAt) == [at(1, 7)])
        #expect(day.occurrences.map(\.origin) == [.extra(overrideID: extra.id)])
    }

    @Test func anAdjustmentKeepingTheStartHasNoMovedFrom() {
        let extra = extra(at(1, 7), at(1, 13))
        let day = ScheduleEngine.expand(
            schedules: [schedule()], overrides: [cancellation(at(1, 7)), extra], in: dayRange(1))

        #expect(day.occurrences.map(\.movedFrom) == [nil])
        #expect(day.occurrences.map(\.scheduledStartsAt) == [at(1, 7)])
    }

    @Test func aLinkedExtraOnAnotherDayIsStillTheAdjustment() {
        let cut = cancellation(at(1, 7))
        let extra = extra(at(2, 7), at(2, 19), id: Override.adjustmentExtraID(for: cut.id))
        let overrides = [cut, extra]

        let first = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(1))
        let second = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(2))

        #expect(first.occurrences.isEmpty)
        #expect(first.cancelled.isEmpty)
        #expect(
            second.occurrences == [
                Occurrence(
                    categoryID: category, startsAt: at(2, 7), endsAt: at(2, 19),
                    origin: .adjusted(overrideID: extra.id, scheduleID: scheduleID), movedFrom: at(1, 7))
            ])
    }

    @Test func anUnlinkedExtraOnAnotherDayIsALooseExtra() {
        let extra = extra(at(2, 7), at(2, 19))
        let overrides = [cancellation(at(1, 7)), extra]

        let first = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(1))
        let second = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(2))

        #expect(first.cancelled.map(\.startsAt) == [at(1, 7)])
        #expect(second.occurrences.map(\.origin) == [.extra(overrideID: extra.id)])
    }

    @Test func anOvernightShiftMovedPastMidnightBelongsToTheDayTheExtraStarts() {
        let cut = cancellation(at(1, 19))
        let extra = extra(at(2, 1), at(2, 13), id: Override.adjustmentExtraID(for: cut.id))
        let overrides = [cut, extra]

        let first = ScheduleEngine.expand(schedules: [schedule(hour: 19)], overrides: overrides, in: dayRange(1))
        let second = ScheduleEngine.expand(schedules: [schedule(hour: 19)], overrides: overrides, in: dayRange(2))

        #expect(first.occurrences.isEmpty)
        #expect(first.cancelled.isEmpty)
        #expect(second.occurrences.map(\.scheduledStartsAt) == [at(1, 19)])
    }

    /// An extra linked to one cancellation and starting where another cancelled shift starts adjusts only
    /// the one it is linked to.
    @Test func anExtraIsInOnePairOnly() {
        let first = cancellation(at(1, 7))
        let extra = extra(at(3, 7), at(3, 19), id: Override.adjustmentExtraID(for: first.id))
        let overrides = [cancellation(at(3, 7)), first, extra]
        let range = dayRange(1).lowerBound..<dayRange(3).upperBound

        let expansion = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: range)

        #expect(expansion.occurrences.map(\.scheduledStartsAt) == [at(1, 7)])
        #expect(expansion.cancelled.map(\.startsAt) == [at(3, 7)])
    }

    @Test func theLinkedExtraWinsOverOneAtTheSameStart() {
        let cut = cancellation(at(1, 7))
        let moved = extra(at(2, 7), at(2, 19), id: Override.adjustmentExtraID(for: cut.id))
        let marked = extra(at(1, 7), at(1, 19))
        let overrides = [cut, moved, marked]
        let range = dayRange(1).lowerBound..<dayRange(2).upperBound

        let expansion = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: range)

        #expect(
            expansion.occurrences.map(\.origin) == [
                .extra(overrideID: marked.id), .adjusted(overrideID: moved.id, scheduleID: scheduleID),
            ])
    }

    @Test func anotherCategorysExtraIsNeverTheAdjustment() {
        let overrides = [cancellation(at(1, 7)), extra(at(1, 9), at(1, 21), categoryID: other)]

        let day = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(1))

        #expect(day.cancelled.map(\.startsAt) == [at(1, 7)])
        #expect(day.occurrences.map(\.categoryID) == [other])
    }

    /// A cancellation no schedule generates (left by a changed rotation) adjusts nothing.
    @Test func anOrphanCancellationAdjustsNothing() {
        let extra = extra(at(1, 9), at(1, 21))
        let overrides = [cancellation(at(1, 8)), extra]

        let day = ScheduleEngine.expand(schedules: [schedule()], overrides: overrides, in: dayRange(1))

        #expect(day.occurrences.map(\.origin) == [.scheduled(scheduleID: scheduleID), .extra(overrideID: extra.id)])
    }

    @Test func adjustmentsListsEachPair() {
        let cut = cancellation(at(1, 7))
        let extra = extra(at(1, 7), at(1, 21))

        let pairs = ScheduleEngine.adjustments(schedules: [schedule()], overrides: [cut, extra])

        #expect(
            pairs == [
                Adjustment(
                    cancellationID: cut.id, extraID: extra.id, scheduleID: scheduleID, scheduledStartsAt: at(1, 7))
            ])
    }

    @Test func theLinkedIDDiffersFromTheCancellationsAndIsStable() {
        let id = UUID()
        #expect(Override.adjustmentExtraID(for: id) != id)
        #expect(Override.adjustmentExtraID(for: id) == Override.adjustmentExtraID(for: id))
    }
}
