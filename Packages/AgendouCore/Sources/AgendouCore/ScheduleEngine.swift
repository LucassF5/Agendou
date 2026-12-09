import Foundation

/// Occurrences in a window, and the generated ones that were cancelled.
public struct Expansion: Equatable, Sendable {
    public var occurrences: [Occurrence]
    /// Generated occurrences suppressed by a cancellation that no extra replaces (see
    /// `ScheduleEngine.adjustments`).
    public var cancelled: [Occurrence]
}

/// A generated shift replaced by an extra: one adjusted shift, undone as one.
public struct Adjustment: Hashable, Sendable {
    public var cancellationID: UUID
    public var extraID: UUID
    /// The version that generates the replaced shift.
    public var scheduleID: UUID
    /// Start of the replaced generated shift; the extra may start elsewhere.
    public var scheduledStartsAt: Int64

    public init(cancellationID: UUID, extraID: UUID, scheduleID: UUID, scheduledStartsAt: Int64) {
        self.cancellationID = cancellationID
        self.extraID = extraID
        self.scheduleID = scheduleID
        self.scheduledStartsAt = scheduledStartsAt
    }
}

public enum ScheduleEngine {
    /// Everything that starts in `range`: generated occurrences, minus cancelled ones, plus extras.
    ///
    /// An occurrence belongs to the window, day and month in which it **starts**, and to the schedule
    /// version in which it starts. Nothing is counted twice at a border. An adjusted shift starts where its
    /// extra starts, so a moved shift belongs to the day it was moved to, and the generated shift it
    /// replaces is neither listed nor cancelled.
    public static func expand(schedules: [ScheduleVersion], overrides: [Override], in range: Range<Int64>)
        -> Expansion
    {
        var cancellations: Set<Key> = []
        for override in overrides where override.kind == .cancellation {
            cancellations.insert(Key(categoryID: override.categoryID, startsAt: override.startsAt))
        }
        let adjustments = pairs(schedules: schedules, overrides: overrides)
        let replaced = Set(
            adjustments.map { Key(categoryID: $0.categoryID, startsAt: $0.adjustment.scheduledStartsAt) })
        let adjustmentByExtra = Dictionary(adjustments.map { ($0.adjustment.extraID, $0.adjustment) }) { first, _ in
            first
        }

        var occurrences: [Occurrence] = []
        var cancelled: [Occurrence] = []
        for schedule in schedules {
            for start in schedule.occurrenceStarts(in: range) {
                let key = Key(categoryID: schedule.categoryID, startsAt: start)
                let generated = Occurrence(
                    categoryID: schedule.categoryID, startsAt: start, endsAt: start + schedule.workSeconds,
                    origin: .scheduled(scheduleID: schedule.id))
                if !cancellations.contains(key) {
                    occurrences.append(generated)
                } else if !replaced.contains(key) {
                    cancelled.append(generated)
                }
            }
        }

        for extra in uniqueExtras(overrides) where range.contains(extra.startsAt) {
            if let adjustment = adjustmentByExtra[extra.id] {
                occurrences.append(
                    Occurrence(
                        categoryID: extra.categoryID, startsAt: extra.startsAt, endsAt: extra.endsAt,
                        origin: .adjusted(overrideID: extra.id, scheduleID: adjustment.scheduleID),
                        movedFrom: adjustment.scheduledStartsAt == extra.startsAt ? nil : adjustment.scheduledStartsAt))
            } else {
                occurrences.append(
                    Occurrence(
                        categoryID: extra.categoryID, startsAt: extra.startsAt, endsAt: extra.endsAt,
                        origin: .extra(overrideID: extra.id)))
            }
        }

        return Expansion(
            occurrences: occurrences.sorted(by: chronological), cancelled: cancelled.sorted(by: chronological))
    }

    /// Which extra replaces which cancelled generated shift, whatever the window: an adjustment is one shift
    /// even when the extra was moved to another day. Only a cancellation that a version generates a shift
    /// for counts (one left behind by a changed rotation replaces nothing). Each cancellation and each extra
    /// is in at most one pair, of the same category, chosen in this order:
    ///
    /// 1. the extra whose id is `Override.adjustmentExtraID(for:)` of the cancellation ("Editar horário");
    /// 2. the extra at the same start (adjustments saved before the link, and "cancel then mark").
    ///
    /// An extra that only overlaps a cancelled shift is not paired: it may be overtime marked by hand.
    /// Unlinked pairs saved before the link with a moved start stay a cancelled shift plus an extra.
    ///
    /// Sorted by the replaced shift's start.
    public static func adjustments(schedules: [ScheduleVersion], overrides: [Override]) -> [Adjustment] {
        pairs(schedules: schedules, overrides: overrides).map(\.adjustment)
    }

    private static func pairs(schedules: [ScheduleVersion], overrides: [Override])
        -> [(categoryID: UUID, adjustment: Adjustment)]
    {
        let schedulesByCategory = Dictionary(grouping: schedules, by: \.categoryID)
        let cuts: [Cut] =
            overrides
            .filter { $0.kind == .cancellation }
            .sorted(by: byStart)
            .compactMap { cancellation in
                let start = cancellation.startsAt
                guard
                    let schedule = schedulesByCategory[cancellation.categoryID]?.first(where: {
                        !$0.occurrenceStarts(in: start..<(start + 1)).isEmpty
                    })
                else { return nil }
                return Cut(cancellation: cancellation, schedule: schedule)
            }
        let extras = uniqueExtras(overrides).sorted(by: byStart)
        let extrasByID = Dictionary(extras.map { ($0.id, $0) }) { first, _ in first }
        let extrasByKey = Dictionary(extras.map { (Key(categoryID: $0.categoryID, startsAt: $0.startsAt), $0) }) {
            first, _ in first
        }

        var pairs: [UUID: (Cut, Override)] = [:]
        var usedExtras: Set<UUID> = []
        func pair(_ cut: Cut, _ extra: Override?) {
            guard let extra, extra.categoryID == cut.cancellation.categoryID, pairs[cut.cancellation.id] == nil,
                !usedExtras.contains(extra.id)
            else { return }
            pairs[cut.cancellation.id] = (cut, extra)
            usedExtras.insert(extra.id)
        }
        for cut in cuts { pair(cut, extrasByID[Override.adjustmentExtraID(for: cut.cancellation.id)]) }
        for cut in cuts {
            pair(cut, extrasByKey[Key(categoryID: cut.cancellation.categoryID, startsAt: cut.cancellation.startsAt)])
        }

        return cuts.compactMap { cut in
            guard let (cut, extra) = pairs[cut.cancellation.id] else { return nil }
            return (
                cut.cancellation.categoryID,
                Adjustment(
                    cancellationID: cut.cancellation.id, extraID: extra.id, scheduleID: cut.schedule.id,
                    scheduledStartsAt: cut.cancellation.startsAt)
            )
        }
    }

    /// A cancellation and the version that generates the shift it cancels.
    private struct Cut {
        let cancellation: Override
        let schedule: ScheduleVersion
    }

    /// One extra per category and start. The store never saves two; if data ever has them, the last wins.
    private static func uniqueExtras(_ overrides: [Override]) -> [Override] {
        var byKey: [Key: Override] = [:]
        for override in overrides where override.kind == .extra {
            byKey[Key(categoryID: override.categoryID, startsAt: override.startsAt)] = override
        }
        return Array(byKey.values)
    }

    private static func byStart(_ lhs: Override, _ rhs: Override) -> Bool {
        if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private struct Key: Hashable {
        let categoryID: UUID
        let startsAt: Int64
    }

    private static func chronological(_ lhs: Occurrence, _ rhs: Occurrence) -> Bool {
        if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
        if lhs.categoryID != rhs.categoryID { return lhs.categoryID.uuidString < rhs.categoryID.uuidString }
        return rank(lhs.origin) < rank(rhs.origin)
    }

    private static func rank(_ origin: Occurrence.Origin) -> Int {
        switch origin {
        case .scheduled: 0
        case .adjusted: 1
        case .extra: 2
        }
    }
}

extension ScheduleEngine {
    /// The default horizon of `occurrencesNotOver`, `currentOrNext` and `AgendaStore.shiftsFromNow`: how far
    /// ahead they look for shifts.
    public static let nextShiftHorizon: Int64 = 400 * 86_400

    /// The shifts not yet over at `now`, soonest first: the one in progress, if any, and every one that
    /// starts before `now + horizon`.
    public static func occurrencesNotOver(
        schedules: [ScheduleVersion], overrides: [Override], now: Int64, horizon: Int64 = nextShiftHorizon
    ) -> [Occurrence] {
        // Look back by the longest shift so one that started long ago but is still running is found.
        let longestWork = schedules.map(\.workSeconds).max() ?? 0
        let longestExtra = overrides.filter { $0.kind == .extra }.map { $0.endsAt - $0.startsAt }.max() ?? 0
        let lookback = max(longestWork, longestExtra, 0)
        return expand(schedules: schedules, overrides: overrides, in: (now - lookback)..<(now + horizon))
            .occurrences
            .filter { now < $0.endsAt }
    }

    /// The shift in progress at `now` (`start <= now < end`), or else the next one to start. A shift counts
    /// here by its whole length, as in `occurrencesNotOver`, not by its start as in `expand`.
    public static func currentOrNext(
        schedules: [ScheduleVersion], overrides: [Override], now: Int64, horizon: Int64 = nextShiftHorizon
    ) -> Occurrence? {
        // Sorted by start and none over yet: the first one is in progress if it has started, else the next.
        occurrencesNotOver(schedules: schedules, overrides: overrides, now: now, horizon: horizon).first
    }
}
