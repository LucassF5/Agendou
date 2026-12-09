import AgendouCore
import Foundation

/// Limits a backup must keep. A file outside them is not one the app wrote and is refused before anything is replaced. Without them a work of `Int.max` seconds crashes the
/// app and the widget on every launch, and a work and a rest of one second make millions of shifts.
extension AgendaExport {
    /// What the schedule steppers allow: 1 to 168 hours of work and 1 to 336 hours of rest.
    static let workSecondsRange: ClosedRange<Int> = 3_600...(168 * 3_600)
    static let restSecondsRange: ClosedRange<Int> = 3_600...(336 * 3_600)

    /// Instants, in years of the app's calendar. Much wider than anyone's agenda: the date pickers have no
    /// bounds, so a tighter range would refuse a backup the app itself wrote.
    private static let plausibleYears =
        CivilCalendar.interval(ofYear: 1900).lowerBound..<CivilCalendar.interval(ofYear: 2200).upperBound

    func validateLimits() throws {
        for category in categories {
            guard !category.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AgendaImportError.unreadable
            }
            try requireIn(Self.plausibleYears, category.createdAt, category.archivedAt)
        }

        // Archiving closes every version of a category, so an archived one has no open version.
        let archived = Set(categories.filter { $0.archivedAt != nil }.map(\.id))
        for schedule in schedules {
            guard Self.workSecondsRange.contains(schedule.workSeconds),
                Self.restSecondsRange.contains(schedule.restSeconds),
                !archived.contains(schedule.categoryId) || schedule.endsAt != nil
            else { throw AgendaImportError.invalidSchedule }
            try requireIn(Self.plausibleYears, schedule.createdAt, schedule.anchorAt, schedule.startsAt)
            try requireIn(Self.plausibleYears, schedule.endsAt, schedule.repeatsUntil)
        }

        for override in overrides {
            try requireIn(Self.plausibleYears, override.createdAt, override.startsAt)
            try requireIn(Self.plausibleYears, override.endsAt)
        }

        for note in dayNotes {
            guard CivilDate(string: note.day)?.string == note.day else { throw AgendaImportError.invalidDayNote }
            try requireIn(Self.plausibleYears, note.updatedAt)
        }
    }

    private func requireIn(_ years: Range<Int64>, _ dates: Date?...) throws {
        for date in dates.compactMap({ $0 }) where !years.contains(date.epochSeconds) {
            throw AgendaImportError.unreadable
        }
    }
}
