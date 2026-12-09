import AgendouCore
import AgendouStore
import SwiftUI

/// Sets the first schedule, changes it ("Mudei de escala") or corrects the open one.
struct ScheduleForm: View {
    enum Mode {
        case first(ShiftCategory)
        case change(ShiftCategory)
        case correct(CategorySchedule)
    }

    let mode: Mode
    @Environment(AgendaStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ScheduleDraft
    @State private var anchor: Date
    @State private var startsAt: Date
    @State private var repeatDraft: RepeatDraft
    @State private var errorMessage: String?
    /// Set when saving would discard cancellations or adjustments of future shifts: asks before saving.
    @State private var pendingDiscard: AdjustmentsLost?

    init(mode: Mode, store: AgendaStore) {
        self.mode = mode
        let now = Date.now
        switch mode {
        case .first:
            let anchor = DefaultTimes.nextShiftStart(after: now)
            _draft = State(initialValue: ScheduleDraft())
            _anchor = State(initialValue: anchor)
            _startsAt = State(initialValue: anchor)
            _repeatDraft = State(initialValue: RepeatDraft())
        case .change(let category):
            let defaults = Self.changeDefaults(for: category, store: store)
            _draft = State(initialValue: defaults.draft)
            _anchor = State(initialValue: defaults.anchor)
            _startsAt = State(initialValue: defaults.anchor)
            _repeatDraft = State(initialValue: RepeatDraft())
        case .correct(let schedule):
            _draft = State(
                initialValue: ScheduleDraft(workSeconds: schedule.workSeconds, restSeconds: schedule.restSeconds))
            _anchor = State(initialValue: schedule.anchorAt)
            _startsAt = State(initialValue: schedule.startsAt)
            _repeatDraft = State(initialValue: RepeatDraft(repeatsUntil: schedule.repeatsUntil))
        }
    }

    /// "Mudei de escala" starts from the current pattern, on the next shift of the current rotation that is
    /// still ahead, so the change lands on a real shift.
    static func changeDefaults(for category: ShiftCategory, store: AgendaStore) -> (draft: ScheduleDraft, anchor: Date)
    {
        // The rotation is followed past its period: a one-month schedule changed right away would otherwise
        // have no shift left and fall back to its own anchor.
        let now = Date.now
        let open = store.openSchedule(of: category)
        var rotation = open.flatMap(store.version(of:))
        rotation?.endsAt = nil
        let after = max(now.epochSeconds, rotation?.startsAt ?? 0) + 1
        let next = rotation?.firstOccurrenceStart(atOrAfter: after).map(Date.init(epochSeconds:))
        return (
            open.map { ScheduleDraft(workSeconds: $0.workSeconds, restSeconds: $0.restSeconds) } ?? ScheduleDraft(),
            next ?? DefaultTimes.nextShiftStart(after: now)
        )
    }

    private var title: LocalizedStringKey {
        switch mode {
        case .first: "Definir escala"
        case .change: "Mudei de escala"
        case .correct: "Corrigir escala"
        }
    }

    /// "Desde quando" exists for a first version only; after a change the version starts at its anchor.
    private var asksStartDate: Bool {
        switch mode {
        case .first: true
        case .change: false
        case .correct(let schedule): store.previousSchedule(of: schedule) == nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                ScheduleFields(draft: $draft)
                if asksStartDate {
                    FirstScheduleDates(anchor: $anchor, startsAt: $startsAt)
                } else {
                    NewScheduleStart(anchor: $anchor)
                }
                RepeatFields(draft: $repeatDraft, startDay: anchorDay)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar", action: save)
                        .accessibilityIdentifier("schedule.save")
                }
            }
            .errorAlert($errorMessage)
            .confirmationDialog(
                "Descartar ajustes de plantões futuros?",
                isPresented: Binding(get: { pendingDiscard != nil }, set: { if !$0 { pendingDiscard = nil } }),
                titleVisibility: .visible, presenting: pendingDiscard
            ) { _ in
                Button("Salvar e descartar", role: .destructive, action: persist)
                    .accessibilityIdentifier("schedule.confirmDiscard")
            } message: { lost in
                Text(discardMessage(lost))
            }
        }
    }

    /// The months of the period count from the anchor's day.
    private var anchorDay: CivilDate {
        CivilCalendar.date(containing: anchor.epochSeconds)
    }

    private var period: RepeatPeriod {
        repeatDraft.period(startingOn: anchorDay)
    }

    private func save() {
        if let lost = discardedOnSave, !lost.isEmpty {
            pendingDiscard = lost
        } else {
            persist()
        }
    }

    /// What saving discards: only a change or a correction does, and only the future shifts' adjustments.
    private var discardedOnSave: AdjustmentsLost? {
        switch mode {
        case .first:
            return nil
        case .change(let category):
            return store.adjustmentsLost(in: category, anchorAt: anchor, isChange: true)
        case .correct(let schedule):
            guard let category = schedule.category else { return nil }
            return store.adjustmentsLost(
                in: category, anchorAt: anchor, isChange: false, workSeconds: draft.workSeconds,
                restSeconds: draft.restSeconds)
        }
    }

    private func discardMessage(_ lost: AdjustmentsLost) -> String {
        let counts: String
        if lost.adjustedExtras == 0 {
            counts = cancellationCount(lost.cancellations)
        } else if lost.cancellations == 0 {
            counts = adjustmentCount(lost.adjustedExtras)
        } else {
            let cancellations = cancellationCount(lost.cancellations)
            let adjustments = adjustmentCount(lost.adjustedExtras)
            counts = String(localized: "\(cancellations) e \(adjustments)")
        }
        if lost.total == 1 {
            return String(
                localized:
                    "Ao salvar, \(counts) de plantão futuro será descartado, porque a escala nova gera outros plantões. Os extras que você marcou continuam."
            )
        }
        return String(
            localized:
                "Ao salvar, \(counts) de plantões futuros serão descartados, porque a escala nova gera outros plantões. Os extras que você marcou continuam."
        )
    }

    private func cancellationCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 cancelamento") : String(localized: "\(count) cancelamentos")
    }

    private func adjustmentCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 ajuste") : String(localized: "\(count) ajustes")
    }

    private func persist() {
        do {
            switch mode {
            case .first(let category):
                try store.startFirstSchedule(
                    for: category, workSeconds: draft.workSeconds, restSeconds: draft.restSeconds, anchorAt: anchor,
                    startsAt: startsAt, period: period)
            case .change(let category):
                try store.changeSchedule(
                    for: category, workSeconds: draft.workSeconds, restSeconds: draft.restSeconds, anchorAt: anchor,
                    period: period)
            case .correct(let schedule):
                try store.correctSchedule(
                    schedule, workSeconds: draft.workSeconds, restSeconds: draft.restSeconds, anchorAt: anchor,
                    startsAt: asksStartDate ? startsAt : nil, period: period)
            }
            dismiss()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

/// "Primeiro plantão na escala nova", when the schedule changes.
struct NewScheduleStart: View {
    @Binding var anchor: Date
    /// The earlier of now and the value the form opened with. Kept for the view's life, so the range does not
    /// move with the picker, and a past first shift (when correcting) stays in range.
    @State private var earliest: Date

    init(anchor: Binding<Date>) {
        _anchor = anchor
        _earliest = State(initialValue: min(Date.now, anchor.wrappedValue))
    }

    var body: some View {
        Section {
            DatePicker("Primeiro plantão na escala nova", selection: $anchor, in: earliest...)
                .accessibilityIdentifier("schedule.anchor")
        } footer: {
            Text("A escala nova começa nesse plantão. O que já passou não muda.")
        }
    }
}

/// "Quando começa seu próximo plantão?" and "Desde quando?", the second prefilled with the first and never
/// after it.
struct FirstScheduleDates: View {
    @Binding var anchor: Date
    @Binding var startsAt: Date

    var body: some View {
        Section {
            DatePicker("Quando começa seu próximo plantão?", selection: $anchor)
                .accessibilityIdentifier("schedule.anchor")
        }
        Section {
            DatePicker("Desde quando você trabalha nessa escala?", selection: $startsAt, in: ...anchor)
                .accessibilityIdentifier("schedule.startsAt")
        } footer: {
            Text("Recuar a data preenche o passado no calendário com essa escala.")
        }
        .onChange(of: anchor) { oldAnchor, newAnchor in
            // Follows the anchor only while it was on it; a past start the user filled in is kept. The range
            // above reads the new anchor, so a start moved past it is shown clamped until this sets it.
            if startsAt == oldAnchor || startsAt > newAnchor { startsAt = newAnchor }
        }
    }
}
