import AgendouCore
import Foundation
import SwiftData

extension AgendaStore {
    public func override(id: UUID) -> ShiftOverride? {
        _ = revision
        return try? context.fetch(FetchDescriptor<ShiftOverride>(predicate: #Predicate { $0.id == id })).first
    }

    /// A shift outside the rotation. Past extras are allowed: marking what happened is not a schedule
    /// change.
    @discardableResult
    public func addExtra(to category: ShiftCategory, startsAt: Date, endsAt: Date) throws -> ShiftOverride {
        try requireActive(category)
        let interval = try validInterval(startsAt, endsAt)
        try requireUnique(in: category, startsAt: interval.lowerBound, kind: .extra)
        try requireFree(in: category, startsAt: interval.lowerBound)
        let extra = insertOverride(.extra, in: category, interval)
        try save()
        return extra
    }

    /// "Marcar dias": one extra per day, all at the same time, saved together. A day where the category
    /// already has a shift starting at that time is skipped.
    @discardableResult
    public func addExtras(
        to category: ShiftCategory, on days: some Sequence<CivilDate>, hour: Int, minute: Int, durationSeconds: Int
    ) throws -> [ShiftOverride] {
        try requireActive(category)
        guard durationSeconds > 0 else { throw AgendaError.invalidDuration }
        var added: [ShiftOverride] = []
        for day in Set(days).sorted() {
            let start = CivilCalendar.instant(of: day, hour: hour, minute: minute)
            let taken = expand(in: CivilCalendar.interval(of: day)).occurrences.contains {
                $0.categoryID == category.id && $0.startsAt == start
            }
            if taken { continue }
            added.append(insertOverride(.extra, in: category, start..<(start + Int64(durationSeconds))))
        }
        try save()
        return added
    }

    public func updateExtra(_ extra: ShiftOverride, startsAt: Date, endsAt: Date) throws {
        try moveExtra(extra, startsAt: startsAt, endsAt: endsAt)
        try save()
    }

    /// `updateExtra` without saving: checks, then changes the extra in the context.
    private func moveExtra(_ extra: ShiftOverride, startsAt: Date, endsAt: Date) throws {
        guard extra.kindRaw == Override.Kind.extra.rawValue, let category = extra.category else {
            throw AgendaError.notFound
        }
        try requireActive(category)
        let interval = try validInterval(startsAt, endsAt)
        try requireUnique(in: category, startsAt: interval.lowerBound, kind: .extra, excluding: extra.id)
        // Keeping the start never makes a new duplicate, and one made by a later schedule must stay editable.
        if interval.lowerBound != extra.startsAt.epochSeconds {
            try requireFree(in: category, startsAt: interval.lowerBound) { shift in
                switch shift.origin {
                case .extra(let overrideID), .adjusted(let overrideID, _): overrideID == extra.id
                case .scheduled: false
                }
            }
        }
        extra.startsAt = Date(epochSeconds: interval.lowerBound)
        extra.endsAt = Date(epochSeconds: interval.upperBound)
    }

    public func deleteExtra(_ extra: ShiftOverride) throws {
        if let category = extra.category { try requireActive(category) }
        context.delete(extra)
        try save()
    }

    /// Unmarks a generated shift. It moves to `Expansion.cancelled`, from where `restore` brings it back.
    public func cancel(_ occurrence: Occurrence) throws {
        guard case .scheduled = occurrence.origin else { throw AgendaError.notScheduled }
        let category = try activeCategory(occurrence.categoryID)
        try requireUnique(in: category, startsAt: occurrence.startsAt, kind: .cancellation)
        insertOverride(.cancellation, in: category, occurrence.startsAt..<occurrence.endsAt)
        try save()
    }

    /// Brings a cancelled generated shift back. If an extra replaces it (an adjustment), that goes too, as
    /// in `undoAdjustment`: the shift comes back as it was, not next to its replacement.
    public func restore(_ occurrence: Occurrence) throws {
        let category = try activeCategory(occurrence.categoryID)
        guard let cancellation = existingOverride(in: category, startsAt: occurrence.startsAt, kind: .cancellation)
        else { throw AgendaError.notFound }
        if let adjustment = adjustments().first(where: { $0.cancellationID == cancellation.id }),
            let extra = override(id: adjustment.extraID)
        {
            context.delete(extra)
        }
        context.delete(cancellation)
        try save()
    }

    /// "Editar plantão". A generated shift becomes cancellation + extra, which the calendar shows as one
    /// adjusted shift wherever the extra starts: the extra's id is linked to the cancellation's
    /// (`Override.adjustmentExtraID`). Extras and adjustments just move their extra.
    public func edit(_ occurrence: Occurrence, startsAt: Date, endsAt: Date) throws {
        // Saving the shift as it is must not turn a scheduled one into an adjustment.
        if startsAt.epochSeconds == occurrence.startsAt, endsAt.epochSeconds == occurrence.endsAt { return }
        switch occurrence.origin {
        case .scheduled:
            let category = try activeCategory(occurrence.categoryID)
            let interval = try validInterval(startsAt, endsAt)
            try requireUnique(in: category, startsAt: occurrence.startsAt, kind: .cancellation)
            try requireUnique(in: category, startsAt: interval.lowerBound, kind: .extra)
            try requireFree(in: category, startsAt: interval.lowerBound) { $0 == occurrence }
            let cancellation = insertOverride(.cancellation, in: category, occurrence.startsAt..<occurrence.endsAt)
            insertOverride(.extra, in: category, interval, id: Override.adjustmentExtraID(for: cancellation.id))
            try save()
        case .extra(let overrideID):
            guard let extra = override(id: overrideID) else { throw AgendaError.notFound }
            try updateExtra(extra, startsAt: startsAt, endsAt: endsAt)
        case .adjusted(let overrideID, _):
            guard let extra = override(id: overrideID) else { throw AgendaError.notFound }
            // A pair saved before the link (same start) would come apart once the extra moves away: link it
            // in the same save as the move.
            let linkedID = adjustments().first { $0.extraID == overrideID }
                .map { Override.adjustmentExtraID(for: $0.cancellationID) }
            try moveExtra(extra, startsAt: startsAt, endsAt: endsAt)
            if let linkedID, extra.id != linkedID { extra.id = linkedID }
            try save()
        }
    }

    /// Deletes both halves of an adjustment, bringing the generated shift back, also when it was moved.
    public func undoAdjustment(_ occurrence: Occurrence) throws {
        guard case .adjusted(let overrideID, _) = occurrence.origin else { throw AgendaError.notAdjusted }
        let category = try activeCategory(occurrence.categoryID)
        guard let extra = override(id: overrideID) else { throw AgendaError.notFound }
        let paired = adjustments().first { $0.extraID == overrideID }.flatMap { override(id: $0.cancellationID) }
        let scheduledStart = occurrence.scheduledStartsAt ?? occurrence.startsAt
        context.delete(extra)
        if let cancellation = paired ?? existingOverride(in: category, startsAt: scheduledStart, kind: .cancellation) {
            context.delete(cancellation)
        }
        try save()
    }

    /// Prefill for marking a shift on `day`: the open version's shift time, lasting one `work`; without a
    /// schedule, the category's usual time; `nil` when it has neither.
    public func extraDefaults(for category: ShiftCategory, on day: CivilDate) -> DateInterval? {
        if let open = openSchedule(of: category) {
            let time = CivilCalendar.calendar.dateComponents([.hour, .minute, .second], from: open.anchorAt)
            let start = CivilCalendar.instant(of: day, hour: time.hour!, minute: time.minute!, second: time.second!)
            return DateInterval(
                start: Date(epochSeconds: start), duration: TimeInterval(open.workSeconds))
        }
        guard let usual = category.defaultTime else { return nil }
        let start = CivilCalendar.instant(of: day, hour: usual.startMinute / 60, minute: usual.startMinute % 60)
        return DateInterval(start: Date(epochSeconds: start), duration: TimeInterval(usual.durationMinutes * 60))
    }

    // MARK: - Helpers

    /// Every cancellation paired with the extra that replaces its shift, as the calendar shows them.
    private func adjustments() -> [Adjustment] {
        let (schedules, overrides) = engineInput()
        return ScheduleEngine.adjustments(schedules: schedules, overrides: overrides)
    }

    private func activeCategory(_ id: UUID) throws -> ShiftCategory {
        guard let category = category(id: id) else { throw AgendaError.notFound }
        try requireActive(category)
        return category
    }

    private func validInterval(_ startsAt: Date, _ endsAt: Date) throws -> Range<Int64> {
        let start = startsAt.epochSeconds
        let end = endsAt.epochSeconds
        guard end > start else { throw AgendaError.invalidDuration }
        return start..<end
    }

    private func existingOverride(in category: ShiftCategory, startsAt: Int64, kind: Override.Kind) -> ShiftOverride? {
        category.overrides.first { $0.kindRaw == kind.rawValue && $0.startsAt.epochSeconds == startsAt }
    }

    private func requireUnique(
        in category: ShiftCategory, startsAt: Int64, kind: Override.Kind, excluding id: UUID? = nil
    ) throws {
        if let existing = existingOverride(in: category, startsAt: startsAt, kind: kind), existing.id != id {
            throw AgendaError.duplicateOverride
        }
    }

    /// Another shift of the category already starts at `startsAt` (generated, adjusted or extra), as
    /// `addExtras` checks it. Two of them would double the hours. `ignoring` skips the shift being edited.
    private func requireFree(
        in category: ShiftCategory, startsAt: Int64, ignoring: (Occurrence) -> Bool = { _ in false }
    ) throws {
        let taken = expand(in: startsAt..<(startsAt + 1)).occurrences.contains {
            $0.categoryID == category.id && $0.startsAt == startsAt && !ignoring($0)
        }
        if taken { throw AgendaError.duplicateOverride }
    }

    @discardableResult
    private func insertOverride(
        _ kind: Override.Kind, in category: ShiftCategory, _ interval: Range<Int64>, id: UUID = UUID()
    ) -> ShiftOverride {
        let override = ShiftOverride(
            id: id, category: category, kindRaw: kind.rawValue, startsAt: Date(epochSeconds: interval.lowerBound),
            endsAt: Date(epochSeconds: interval.upperBound), createdAt: Date(epochSeconds: now))
        context.insert(override)
        return override
    }
}
