import AgendouCore
import Foundation
import Testing

@testable import AgendouStore

/// "Editar horário" moving a scheduled shift: one adjusted shift, wherever it goes.
struct QAMovedShiftTests {
    @Test func movingTheStartShowsOneAdjustedShift() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let scheduleID = try #require(agenda.store.openSchedule(of: category)).id
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)

        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 20))

        let day = agenda.day(2026, 10, 1)
        let extra = try #require(category.overrides.first { $0.kindRaw == Override.Kind.extra.rawValue })
        #expect(
            day.occurrences == [
                Occurrence(
                    categoryID: category.id, startsAt: at(2026, 10, 1, 8).epochSeconds,
                    endsAt: at(2026, 10, 1, 20).epochSeconds,
                    origin: .adjusted(overrideID: extra.id, scheduleID: scheduleID), movedFrom: shift.startsAt)
            ])
        #expect(day.cancelled.isEmpty)
    }

    @Test func movingToAnotherDayLeavesNothingCancelledBehind() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)

        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))

        #expect(agenda.day(2026, 10, 1).occurrences.isEmpty)
        #expect(agenda.day(2026, 10, 1).cancelled.isEmpty)
        let moved = try #require(agenda.day(2026, 10, 2).occurrences.first)
        #expect(moved.scheduledStartsAt == shift.startsAt)
    }

    @Test func undoingAMoveBringsTheOriginalBack() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))
        let moved = try #require(agenda.day(2026, 10, 2).occurrences.first)

        try agenda.store.undoAdjustment(moved)

        #expect(agenda.day(2026, 10, 1).occurrences == [shift])
        #expect(agenda.day(2026, 10, 2).occurrences.isEmpty)
        #expect(category.overrides.isEmpty)
    }

    @Test func editingAMovedShiftAgainKeepsOneAdjustment() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 20))
        let moved = try #require(agenda.day(2026, 10, 1).occurrences.first)

        try agenda.store.edit(moved, startsAt: at(2026, 10, 2, 9), endsAt: at(2026, 10, 2, 15))

        #expect(agenda.day(2026, 10, 1).occurrences.isEmpty)
        #expect(agenda.day(2026, 10, 1).cancelled.isEmpty)
        #expect(agenda.day(2026, 10, 2).occurrences.map(\.scheduledStartsAt) == [shift.startsAt])
        #expect(category.overrides.count == 2)
    }

    @Test func restoringTheOriginalOfAMoveDeletesTheMove() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 20))

        try agenda.store.restore(shift)

        #expect(agenda.day(2026, 10, 1).occurrences == [shift])
        #expect(category.overrides.isEmpty)
    }

    @Test func deletingTheMovedExtraLeavesTheOriginalCancelled() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))
        let extra = try #require(category.overrides.first { $0.kindRaw == Override.Kind.extra.rawValue })

        try agenda.store.deleteExtra(extra)

        #expect(agenda.day(2026, 10, 1).cancelled == [shift])
        #expect(agenda.day(2026, 10, 2).occurrences.isEmpty)
    }

    @Test func aShiftCannotBeMarkedWhereTheMovedOneStarts() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 13))
        }
        let added = try agenda.store.addExtras(
            to: category, on: [CivilDate(year: 2026, month: 10, day: 2)], hour: 7, minute: 0,
            durationSeconds: 6 * hour)
        #expect(added.isEmpty)
    }

    /// Marking the original start again after a move adds a separate shift; the move stays an adjustment.
    @Test func markingTheOriginalStartAfterAMoveKeepsTheMove() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))

        let added = try agenda.store.addExtras(
            to: category, on: [CivilDate(year: 2026, month: 10, day: 1)], hour: 7, minute: 0,
            durationSeconds: 12 * hour)

        #expect(added.count == 1)
        #expect(agenda.day(2026, 10, 1).occurrences.map(\.origin) == [.extra(overrideID: added[0].id)])
        #expect(agenda.day(2026, 10, 2).occurrences.map(\.scheduledStartsAt) == [shift.startsAt])
    }
}

/// Pairs saved before moves were linked: a cancellation plus an extra at another start.
struct QALegacyAdjustmentTests {
    @Test func anOvernightShiftMovedPastMidnightIsOneAdjustedShift() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 19))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 2, 1), endsAt: at(2026, 10, 2, 13))

        #expect(agenda.day(2026, 10, 1).cancelled.isEmpty)
        let moved = try #require(agenda.day(2026, 10, 2).occurrences.first)
        #expect(moved.scheduledStartsAt == shift.startsAt)

        try agenda.store.undoAdjustment(moved)

        #expect(agenda.day(2026, 10, 1).occurrences == [shift])
        #expect(category.overrides.isEmpty)
    }

    /// Overtime marked by hand over a cancelled shift stays an extra; "Desfazer" never deletes it.
    @Test func overtimeOverACancelledShiftStaysAnExtra() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.cancel(shift)
        let overtime = try agenda.store.addExtra(
            to: category, startsAt: at(2026, 10, 1, 13), endsAt: at(2026, 10, 1, 19))

        #expect(agenda.day(2026, 10, 1).cancelled == [shift])
        #expect(agenda.day(2026, 10, 1).occurrences.map(\.origin) == [.extra(overrideID: overtime.id)])
    }

    @Test func aPairOnSeparateDaysStaysCancelledAndExtra() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.cancel(shift)
        let extra = try agenda.store.addExtra(
            to: category, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))

        #expect(agenda.day(2026, 10, 1).cancelled == [shift])
        #expect(agenda.day(2026, 10, 2).occurrences.map(\.origin) == [.extra(overrideID: extra.id)])
    }

    @Test func movingASameStartPairToAnotherDayKeepsItOneAdjustment() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.cancel(shift)
        _ = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))
        let adjusted = try #require(agenda.day(2026, 10, 1).occurrences.first)

        let revision = agenda.store.revision

        try agenda.store.edit(adjusted, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 13))

        #expect(agenda.store.revision == revision + 1)  // one save: the move and the link together
        #expect(agenda.day(2026, 10, 1).cancelled.isEmpty)
        let moved = try #require(agenda.day(2026, 10, 2).occurrences.first)
        #expect(moved.scheduledStartsAt == shift.startsAt)
        try agenda.store.undoAdjustment(moved)
        #expect(category.overrides.isEmpty)
    }
}

/// "Mudei de escala" and correcting a schedule discard what was changed by hand on future shifts.
struct QAScheduleChangeDiscardsAdjustmentsTests {
    @Test func changingTheScheduleDropsFutureCancellationsAndAdjustments() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 5).occurrences.first))
        let third = try #require(agenda.day(2026, 10, 3).occurrences.first)
        try agenda.store.edit(third, startsAt: at(2026, 10, 3, 8), endsAt: at(2026, 10, 3, 20))
        let marked = try agenda.store.addExtra(
            to: category, startsAt: at(2026, 10, 6, 7), endsAt: at(2026, 10, 6, 19))

        // Only what lies at or after the new anchor goes: 3/10 still belongs to the old rotation.
        let lost = agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 5, 7), isChange: true)
        #expect(lost == AdjustmentsLost(cancellations: 1, adjustedExtras: 0))
        #expect(lost.total == 1)

        let new = try agenda.store.changeSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 5, 7),
            period: .months(1))

        #expect(category.overrides.count == 3)  // the marked extra and the 3/10 adjustment (two rows)
        #expect(category.overrides.contains { $0.id == marked.id })
        #expect(agenda.day(2026, 10, 5).occurrences.map(\.origin) == [.scheduled(scheduleID: new.id)])
        #expect(agenda.day(2026, 10, 3).occurrences.map(\.startsAt) == [at(2026, 10, 3, 8).epochSeconds])
        #expect(agenda.day(2026, 10, 3).occurrences.first?.scheduledStartsAt == third.startsAt)
        #expect(schedule.endsAt == at(2026, 10, 5, 7))
        #expect(agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 5, 7), isChange: true).total == 0)
    }

    @Test func changingTheScheduleKeepsThePast() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let first = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.cancel(first)
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 3).occurrences.first))
        agenda.now = at(2026, 10, 2, 12)

        // 1/10 is past and 3/10 comes before the new anchor, in the old rotation: both stay.
        #expect(agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 7, 7), isChange: true).isEmpty)
        try agenda.store.changeSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 7, 7),
            period: .months(1))

        #expect(agenda.day(2026, 10, 1).cancelled == [first])
        #expect(agenda.day(2026, 10, 3).cancelled.count == 1)
        #expect(category.overrides.count == 2)
    }

    @Test func correctingTheAnchorDropsTheCancellationItWouldOrphan() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 1).occurrences.first))

        #expect(agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 1, 8), isChange: false).total == 1)
        try agenda.store.correctSchedule(
            schedule, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 1, 8),
            startsAt: at(2026, 10, 1, 8), period: .months(24))

        #expect(category.overrides.isEmpty)
        #expect(agenda.day(2026, 10, 1).occurrences.map(\.startsAt) == [at(2026, 10, 1, 8).epochSeconds])
        // Back to the first time: the shift is there, not cancelled again.
        try agenda.store.correctSchedule(
            schedule, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 1, 7),
            startsAt: at(2026, 10, 1, 7), period: .months(24))
        #expect(agenda.day(2026, 10, 1).occurrences.map(\.startsAt) == [at(2026, 10, 1, 7).epochSeconds])
    }

    /// A shift of the old rotation moved past the new anchor keeps both halves: the pair is decided by
    /// the shift it replaces.
    @Test func anOldShiftMovedPastTheNewAnchorStaysWhole() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let third = try #require(agenda.day(2026, 10, 3).occurrences.first)
        try agenda.store.edit(third, startsAt: at(2026, 10, 6, 8), endsAt: at(2026, 10, 6, 20))

        #expect(agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 5, 7), isChange: true).isEmpty)
        try agenda.store.changeSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 5, 7),
            period: .months(1))

        #expect(category.overrides.count == 2)
        #expect(agenda.day(2026, 10, 3).cancelled.isEmpty)
        #expect(agenda.day(2026, 10, 6).occurrences.map(\.scheduledStartsAt) == [third.startsAt])
    }

    /// A shift past the new anchor moved before it goes whole: no extra is left loose.
    @Test func aNewRotationShiftMovedBeforeTheAnchorGoesWhole() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let fifth = try #require(agenda.day(2026, 10, 5).occurrences.first)
        try agenda.store.edit(fifth, startsAt: at(2026, 10, 4, 8), endsAt: at(2026, 10, 4, 20))

        #expect(
            agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 5, 7), isChange: true)
                == AdjustmentsLost(cancellations: 0, adjustedExtras: 1))
        try agenda.store.changeSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 5, 7),
            period: .months(1))

        #expect(category.overrides.isEmpty)
        #expect(agenda.day(2026, 10, 4).occurrences.isEmpty)
    }

    @Test func correctingOnlyThePeriodKeepsEverything() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 3).occurrences.first))
        let fifth = try #require(agenda.day(2026, 10, 5).occurrences.first)
        try agenda.store.edit(fifth, startsAt: at(2026, 10, 5, 8), endsAt: at(2026, 10, 5, 20))

        // Same rotation two cycles later is the same phase: nothing to discard.
        let lost = agenda.store.adjustmentsLost(
            in: category, anchorAt: at(2026, 10, 5, 7), isChange: false, workSeconds: 43_200, restSeconds: 129_600)
        #expect(lost.isEmpty)
        try agenda.store.correctSchedule(
            schedule, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 5, 7),
            startsAt: at(2026, 10, 1, 7), period: .months(12))

        #expect(category.overrides.count == 3)
        #expect(agenda.day(2026, 10, 3).cancelled.count == 1)
    }

    @Test func correctingTheLengthDiscards() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 3).occurrences.first))

        let lost = agenda.store.adjustmentsLost(
            in: category, anchorAt: at(2026, 10, 1, 7), isChange: false, workSeconds: 86_400, restSeconds: 129_600)
        #expect(lost.cancellations == 1)
        try agenda.store.correctSchedule(
            schedule, workSeconds: 86_400, restSeconds: 129_600, anchorAt: at(2026, 10, 1, 7),
            startsAt: at(2026, 10, 1, 7), period: .months(24))

        #expect(category.overrides.isEmpty)
    }

    @Test func correctingKeepsOtherPlacesAndPlainExtras() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(name: "UTI", anchor: at(2026, 10, 1, 7))
        let other = try agenda.category12x36(name: "PS", anchor: at(2026, 10, 1, 7))
        let schedule = try #require(agenda.store.openSchedule(of: category))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 1).occurrences.first { $0.categoryID == other.id }))
        _ = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 19))

        #expect(agenda.store.adjustmentsLost(in: category, anchorAt: at(2026, 10, 1, 8), isChange: false).total == 0)
        try agenda.store.correctSchedule(
            schedule, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 1, 8),
            startsAt: at(2026, 10, 1, 8), period: .months(24))

        #expect(category.overrides.count == 1)
        #expect(other.overrides.count == 1)
    }
}

/// Deleting a version reopens the previous one; what was changed by hand on the deleted version's shifts
/// goes with it.
struct QADeleteScheduleTests {
    @Test func deletingTheNewVersionLeavesNoLooseExtra() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let new = try agenda.store.changeSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 6, 7),
            period: .months(1))
        let sixth = try #require(agenda.day(2026, 10, 6).occurrences.first)
        try agenda.store.edit(sixth, startsAt: at(2026, 10, 6, 8), endsAt: at(2026, 10, 6, 20))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 8).occurrences.first))
        let marked = try agenda.store.addExtra(
            to: category, startsAt: at(2026, 10, 9, 20), endsAt: at(2026, 10, 9, 23))

        try agenda.store.deleteSchedule(new)

        #expect(category.overrides.map(\.id) == [marked.id])
        #expect(agenda.day(2026, 10, 6).occurrences.isEmpty)
        #expect(agenda.day(2026, 10, 7).occurrences.count == 1)
    }

    /// A shift the reopened version generates at the same instant keeps its cancellation.
    @Test func aShiftTheReopenedVersionAlsoHasKeepsItsCancellation() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let new = try agenda.store.changeSchedule(
            for: category, workSeconds: 21_600, restSeconds: 151_200, anchorAt: at(2026, 10, 5, 7),
            period: .months(1))
        try agenda.store.cancel(try #require(agenda.day(2026, 10, 5).occurrences.first))

        try agenda.store.deleteSchedule(new)

        #expect(agenda.day(2026, 10, 5).cancelled.map(\.endsAt) == [at(2026, 10, 5, 19).epochSeconds])
        #expect(category.overrides.count == 1)
    }
}
