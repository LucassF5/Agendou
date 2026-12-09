import AgendouCore
import Foundation
import Testing

@testable import AgendouStore

/// Regressions from the QA pass: shifts that duplicate each other, saves that change nothing, the upcoming
/// list, and backups the app itself could not have produced.
struct QAOverlapTests {
    @Test func addingAnExtraRejectsTheStartOfAScheduledShift() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))
        }
        #expect(category.overrides.isEmpty)
    }

    @Test func addingAnExtraRejectsTheStartOfAnAdjustedShift() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 9))
        }
        #expect(category.overrides.count == 2)
    }

    @Test func addingAnExtraAtTheStartOfACancelledShiftStillWorks() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.cancel(shift)

        _ = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))

        #expect(agenda.day(2026, 10, 1).occurrences.map(\.endsAt) == [at(2026, 10, 1, 13).epochSeconds])
    }

    @Test func anotherCategoryMayStartAtTheSameInstant() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(name: "UTI", anchor: at(2026, 10, 1, 7))
        let ps = try agenda.store.createCategory(name: "PS", color: .red)

        _ = try agenda.store.addExtra(to: ps, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))

        #expect(agenda.day(2026, 10, 1).occurrences.count == 2)
    }

    @Test func movingAnExtraOntoAScheduledStartIsRejected() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let extra = try agenda.store.addExtra(
            to: category, startsAt: at(2026, 10, 2, 7), endsAt: at(2026, 10, 2, 13))

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.updateExtra(extra, startsAt: at(2026, 10, 3, 7), endsAt: at(2026, 10, 3, 13))
        }
        #expect(agenda.day(2026, 10, 2).occurrences.map(\.startsAt) == [at(2026, 10, 2, 7).epochSeconds])
    }

    @Test func updatingAnExtraKeepingItsStartIsAllowed() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "Extra", color: .orange)
        let extra = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))

        try agenda.store.updateExtra(extra, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 19))

        #expect(agenda.day(2026, 10, 1).occurrences.map(\.endsAt) == [at(2026, 10, 1, 19).epochSeconds])
    }

    /// Days marked first and a schedule defined over them afterwards leave two shifts on one start.
    @Test func anExtraThatALaterScheduleDuplicatedCanStillChangeItsEnd() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "UTI", color: .teal)
        let extra = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))
        try agenda.store.startFirstSchedule(
            for: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: at(2026, 10, 1, 7),
            startsAt: at(2026, 10, 1, 7), period: .months(1))

        try agenda.store.updateExtra(extra, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 15))

        #expect(extra.endsAt == at(2026, 10, 1, 15))
    }

    @Test func editingAScheduledShiftOntoAnotherShiftIsRejected() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.edit(shift, startsAt: at(2026, 10, 3, 7), endsAt: at(2026, 10, 3, 19))
        }
        #expect(agenda.day(2026, 10, 1).occurrences == [shift])
        #expect(agenda.day(2026, 10, 3).occurrences.count == 1)
    }

    @Test func editingAnAdjustmentOntoAnotherShiftIsRejected() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))
        let adjusted = try #require(agenda.day(2026, 10, 1).occurrences.first)

        #expect(throws: AgendaError.duplicateOverride) {
            try agenda.store.edit(adjusted, startsAt: at(2026, 10, 3, 7), endsAt: at(2026, 10, 3, 13))
        }
        #expect(agenda.day(2026, 10, 1).occurrences == [adjusted])
    }

    @Test func anExtraMovedOffAShiftCanGoBackToItsStart() throws {
        let agenda = TestAgenda()
        let category = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 20))
        let moved = try #require(agenda.day(2026, 10, 1).occurrences.first)

        try agenda.store.edit(moved, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 19))

        let day = agenda.day(2026, 10, 1)
        let extra = try #require(category.overrides.first { $0.kindRaw == Override.Kind.extra.rawValue })
        let scheduleID = try #require(agenda.store.openSchedule(of: category)).id
        #expect(
            day.occurrences == [
                Occurrence(
                    categoryID: category.id, startsAt: at(2026, 10, 1, 7).epochSeconds,
                    endsAt: at(2026, 10, 1, 19).epochSeconds,
                    origin: .adjusted(overrideID: extra.id, scheduleID: scheduleID))
            ])
        #expect(day.cancelled.isEmpty)
    }
}

struct QANoChangeSaveTests {
    @Test func savingAScheduledShiftWithoutChangesChangesNothing() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        let revision = agenda.store.revision

        try agenda.store.edit(
            shift, startsAt: Date(epochSeconds: shift.startsAt), endsAt: Date(epochSeconds: shift.endsAt))

        #expect(agenda.store.revision == revision)
        #expect(agenda.day(2026, 10, 1).occurrences == [shift])
    }

    @Test func savingAnAdjustmentWithoutChangesChangesNothing() throws {
        let agenda = TestAgenda()
        _ = try agenda.category12x36(anchor: at(2026, 10, 1, 7))
        let shift = try #require(agenda.day(2026, 10, 1).occurrences.first)
        try agenda.store.edit(shift, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))
        let adjusted = try #require(agenda.day(2026, 10, 1).occurrences.first)
        let revision = agenda.store.revision

        try agenda.store.edit(adjusted, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 13))

        #expect(agenda.store.revision == revision)
        #expect(agenda.day(2026, 10, 1).occurrences == [adjusted])
    }

    @Test func savingAnExtraWithoutChangesChangesNothing() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "Extra", color: .orange)
        let extra = try agenda.store.addExtra(to: category, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 19))
        let occurrence = try #require(agenda.day(2026, 10, 1).occurrences.first)
        let revision = agenda.store.revision

        try agenda.store.edit(occurrence, startsAt: at(2026, 10, 1, 7), endsAt: at(2026, 10, 1, 19))

        #expect(agenda.store.revision == revision)
        #expect(extra.endsAt == at(2026, 10, 1, 19))
    }
}

struct QAUpcomingTests {
    @Test func anotherLocalsShortExtraThatAlreadyEndedIsNotUpcoming() throws {
        let agenda = TestAgenda(now: at(2026, 10, 1, 10))
        _ = try agenda.category12x36(name: "UTI", anchor: at(2026, 10, 1, 7))
        let ps = try agenda.store.createCategory(name: "PS", color: .red)
        _ = try agenda.store.addExtra(to: ps, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 9))
        let card = try #require(agenda.store.currentOrNextShift())

        let upcoming = agenda.store.upcomingShifts(after: card, limit: 4)

        #expect(card.startsAt == at(2026, 10, 1, 7).epochSeconds)
        #expect(upcoming.map(\.startsAt) == [3, 5, 7, 9].map { at(2026, 10, $0, 7).epochSeconds })
    }

    @Test func anExtraStillRunningIsUpcoming() throws {
        let agenda = TestAgenda(now: at(2026, 10, 1, 10))
        _ = try agenda.category12x36(name: "UTI", anchor: at(2026, 10, 1, 7))
        let ps = try agenda.store.createCategory(name: "PS", color: .red)
        _ = try agenda.store.addExtra(to: ps, startsAt: at(2026, 10, 1, 8), endsAt: at(2026, 10, 1, 11))
        let card = try #require(agenda.store.currentOrNextShift())

        let first = try #require(agenda.store.upcomingShifts(after: card, limit: 1).first)

        #expect(first.startsAt == at(2026, 10, 1, 8).epochSeconds)
    }
}

struct QAImportLimitTests {
    private let category = UUID()

    private func document(categories: String? = nil, schedules: String = "[]", dayNotes: String = "[]") -> Data {
        let categories =
            categories
                ?? """
                [{"id": "\(category)", "name": "UTI", "colorKey": "teal", "createdAt": "2026-09-01T10:00:00Z"}]
                """
        return Data(
            """
            {"schemaVersion": 2, "exportedAt": "2026-09-29T15:00:00Z", "categories": \(categories),
             "schedules": \(schedules), "overrides": [], "dayNotes": \(dayNotes)}
            """.utf8)
    }

    private func schedule(
        work: Int = 43_200, rest: Int = 129_600, anchor: String = "2026-09-01T10:00:00Z", ends: String? = nil
    ) -> String {
        let ends = ends.map { #", "endsAt": "\#($0)""# } ?? ""
        return """
            {"id": "\(UUID())", "categoryId": "\(category)", "workSeconds": \(work), "restSeconds": \(rest),
             "anchorAt": "\(anchor)", "startsAt": "\(anchor)"\(ends), "createdAt": "2026-09-01T10:00:00Z"}
            """
    }

    private func note(day: String) -> String {
        #"[{"id": "\#(UUID())", "day": "\#(day)", "body": "x", "updatedAt": "2026-09-05T10:00:00Z"}]"#
    }

    @Test(arguments: [(12, 36), (24, 48), (24, 72), (1, 1), (168, 336)])
    func acceptsWhatThePresetsAndSteppersAllow(workHours: Int, restHours: Int) throws {
        let export = try AgendaExport.decode(
            document(schedules: "[\(schedule(work: workHours * 3_600, rest: restHours * 3_600))]"))
        #expect(export.schedules.count == 1)
    }

    @Test(arguments: [
        (3_599, 129_600), (0, 129_600), (43_200, 3_599), (169 * 3_600, 129_600), (43_200, 337 * 3_600),
        (1, 1), (Int.max, 129_600), (43_200, Int.max),
    ])
    func rejectsWorkOrRestOutsideTheSteppers(work: Int, rest: Int) {
        #expect(throws: AgendaImportError.invalidSchedule) {
            try AgendaExport.decode(document(schedules: "[\(schedule(work: work, rest: rest))]"))
        }
    }

    @Test(arguments: ["1899-06-01T12:00:00Z", "2201-06-01T12:00:00Z"])
    func rejectsImplausibleStarts(anchor: String) {
        #expect(throws: AgendaImportError.unreadable) {
            try AgendaExport.decode(document(schedules: "[\(schedule(anchor: anchor))]"))
        }
    }

    /// "Desde quando" has no lower bound in the form, so an old date must survive a round trip.
    @Test(arguments: ["1998-06-01T12:00:00Z", "1999-12-31T12:00:00Z"])
    func acceptsAScheduleStartingBeforeTheYear2000(anchor: String) throws {
        _ = try AgendaExport.decode(document(schedules: "[\(schedule(anchor: anchor))]"))
    }

    @Test func acceptsAVersionEndingInTheYear2102() throws {
        let export = try AgendaExport.decode(
            document(schedules: "[\(schedule(anchor: "2100-06-01T12:00:00Z", ends: "2102-06-01T12:00:00Z"))]"))
        #expect(export.schedules.count == 1)
    }

    @Test(arguments: ["", "   "])
    func rejectsACategoryWithoutAName(name: String) {
        let categories =
            #"[{"id": "\#(category)", "name": "\#(name)", "colorKey": "teal", "createdAt": "2026-09-01T10:00:00Z"}]"#
        #expect(throws: AgendaImportError.unreadable) { try AgendaExport.decode(document(categories: categories)) }
    }

    @Test func rejectsAnArchivedCategoryWithAnOpenVersion() {
        let categories =
            #"[{"id": "\#(category)", "name": "UTI", "colorKey": "teal", "archivedAt": "2026-09-20T10:00:00Z", "createdAt": "2026-09-01T10:00:00Z"}]"#
        #expect(throws: AgendaImportError.invalidSchedule) {
            try AgendaExport.decode(document(categories: categories, schedules: "[\(schedule())]"))
        }
    }

    @Test func acceptsAnArchivedCategoryWhoseVersionIsClosed() throws {
        let categories =
            #"[{"id": "\#(category)", "name": "UTI", "colorKey": "teal", "archivedAt": "2026-09-20T10:00:00Z", "createdAt": "2026-09-01T10:00:00Z"}]"#
        let export = try AgendaExport.decode(
            document(categories: categories, schedules: "[\(schedule(ends: "2026-09-20T10:00:00Z"))]"))
        #expect(export.categories.first?.archivedAt != nil)
    }

    @Test(arguments: ["2026-+9-05", "+026-09-05"])
    func rejectsDaysNotWrittenInTheCanonicalForm(day: String) {
        #expect(throws: AgendaImportError.invalidDayNote) {
            try AgendaExport.decode(document(dayNotes: note(day: day)))
        }
    }

    @Test func acceptsACanonicalDay() throws {
        let export = try AgendaExport.decode(document(dayNotes: note(day: "2026-09-05")))
        #expect(export.dayNotes.count == 1)
    }
}
