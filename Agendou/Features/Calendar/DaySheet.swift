import AgendouCore
import AgendouStore
import SwiftUI

/// Shifts that start on a day, the cancelled ones, and the day's note.
struct DaySheet: View {
    let day: CivilDate
    @Environment(AgendaStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var form: ExtraForm.Mode?
    @State private var note = ""
    @State private var savedNote = ""
    @State private var errorMessage: String?
    /// Destructive actions wait for confirmation: the extra to delete, the adjusted shift to undo.
    @State private var pendingDelete: Occurrence?
    @State private var pendingUndo: Occurrence?

    var body: some View {
        let expansion = store.expand(in: CivilCalendar.interval(of: day))
        NavigationStack {
            List {
                Section("Plantões") {
                    if expansion.occurrences.isEmpty {
                        Text("Nenhum plantão")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(expansion.occurrences, id: \.self) { occurrence in
                        shiftRow(occurrence, isFirst: occurrence == expansion.occurrences.first)
                    }
                    Button("Adicionar extra", systemImage: "plus") { form = .add(day) }
                        .accessibilityIdentifier("day.addExtra")
                        .tourAnchor(.addExtra)
                }
                if !expansion.cancelled.isEmpty {
                    Section {
                        ForEach(expansion.cancelled, id: \.self) { occurrence in
                            cancelledRow(occurrence)
                        }
                    } header: {
                        Text("Cancelados")
                    } footer: {
                        Text("Plantões da escala que foram desmarcados.")
                    }
                }
                Section("Anotação") {
                    TextEditor(text: $note)
                        .frame(minHeight: 88)
                        .overlay(alignment: .topLeading) {
                            if note.isEmpty {
                                Text("O que aconteceu nesse dia?")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                        .accessibilityIdentifier("day.note")
                }
            }
            .navigationTitle(Formatting.dayTitle(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        if saveNote() { dismiss() }
                    }
                    .accessibilityIdentifier("day.done")
                }
            }
            .sheet(item: $form) { ExtraForm(mode: $0, store: store) }
            .errorAlert($errorMessage)
            .confirmationDialog(
                "Excluir o plantão extra?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible, presenting: pendingDelete
            ) { occurrence in
                Button("Excluir plantão", role: .destructive) { deleteExtra(occurrence) }
                    .accessibilityIdentifier("daysheet.confirmDelete")
            } message: { _ in
                Text("O plantão extra some deste dia. Não dá para desfazer.")
            }
            .confirmationDialog(
                "Desfazer o ajuste?",
                isPresented: Binding(get: { pendingUndo != nil }, set: { if !$0 { pendingUndo = nil } }),
                titleVisibility: .visible, presenting: pendingUndo
            ) { occurrence in
                Button("Desfazer ajuste", role: .destructive) { perform { try store.undoAdjustment(occurrence) } }
                    .accessibilityIdentifier("daysheet.confirmUndo")
            } message: { _ in
                Text("O horário digitado será descartado e o plantão volta ao horário da escala.")
            }
            .onAppear {
                savedNote = store.note(for: day)?.body ?? ""
                note = savedNote
            }
            .onDisappear { saveNote() }
            // The app can be killed in the background: keep the note whenever the app leaves the foreground.
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveNote() }
            }
        }
    }

    @ViewBuilder
    private func shiftRow(_ occurrence: Occurrence, isFirst: Bool) -> some View {
        let category = store.category(id: occurrence.categoryID)
        HStack {
            ShiftRow(occurrence: occurrence, category: category)
                .accessibilityIdentifier("shift.\(category?.name ?? "")")
            if category?.archivedAt == nil {
                Menu {
                    actions(occurrence)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .padding(8)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Ações do plantão")
                .accessibilityIdentifier("shift.menu.\(category?.name ?? "")")
                .tourAnchor(.shiftMenu, when: isFirst)
            }
        }
    }

    private func cancelledRow(_ occurrence: Occurrence) -> some View {
        let category = store.category(id: occurrence.categoryID)
        return HStack {
            ShiftRow(occurrence: occurrence, category: category)
                .strikethrough()
                .foregroundStyle(.secondary)
            Spacer()
            if category?.archivedAt == nil {
                Button("Restaurar") { perform { try store.restore(occurrence) } }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("restore.\(category?.name ?? "")")
            }
        }
    }

    @ViewBuilder
    private func actions(_ occurrence: Occurrence) -> some View {
        Button("Editar horário") { form = .edit(occurrence) }
        switch occurrence.origin {
        case .scheduled:
            Button("Cancelar plantão", role: .destructive) { perform { try store.cancel(occurrence) } }
        case .extra:
            Button("Excluir plantão", role: .destructive) { pendingDelete = occurrence }
        case .adjusted:
            Button("Desfazer ajuste", role: .destructive) { pendingUndo = occurrence }
        }
    }

    private func deleteExtra(_ occurrence: Occurrence) {
        perform {
            guard case .extra(let overrideID) = occurrence.origin,
                let extra = store.override(id: overrideID)
            else { throw AgendaError.notFound }
            try store.deleteExtra(extra)
        }
    }

    /// Saves the note when it changed. On failure the alert shows and the note stays unsaved; returns whether it is saved.
    @discardableResult
    private func saveNote() -> Bool {
        guard note != savedNote else { return true }
        do {
            try store.setNote(note, for: day)
            savedNote = note
            return true
        } catch {
            errorMessage = userMessage(for: error)
            return false
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

/// Color bar, category and time range of a shift.
struct ShiftRow: View {
    let occurrence: Occurrence
    let category: ShiftCategory?

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(category?.color ?? .gray)
                .frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(category?.name ?? String(localized: "Local excluído"))
                Text(Formatting.timeRange(occurrence))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    DaySheet(day: CivilCalendar.date(containing: DefaultTimes.nextShiftStart(after: .now).epochSeconds))
        .environment(AgendaStore.preview)
        .agendouEnvironment()
}
