import AgendouCore
import AgendouStore
import SwiftUI

/// New category, or name, color and usual time of an existing one. The schedule comes after: a new category
/// with a fixed schedule is handed to `onCreatedWithSchedule`, and "Definir escala" follows once this form is
/// gone. The usual time is asked only of categories without a schedule, whose days are marked by hand.
struct CategoryForm: View {
    enum Mode {
        case create
        case edit(ShiftCategory)
    }

    let mode: Mode
    let onCreatedWithSchedule: (ShiftCategory) -> Void
    @Environment(AgendaStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var color = CategoryColor.teal
    @State private var hasSchedule = true
    @State private var usualStartsAt: Date
    @State private var usualDurationMinutes: Int
    @State private var errorMessage: String?

    init(mode: Mode, onCreatedWithSchedule: @escaping (ShiftCategory) -> Void = { _ in }) {
        self.mode = mode
        self.onCreatedWithSchedule = onCreatedWithSchedule
        var usual: DefaultShiftTime?
        if case .edit(let category) = mode {
            _name = State(initialValue: category.name)
            _color = State(initialValue: CategoryColor(key: category.colorKey))
            usual = category.defaultTime
        }
        // 07:00 for 12 hours is what marking days offers without a usual time.
        let startMinute = usual?.startMinute ?? 7 * 60
        let today = CivilCalendar.date(containing: Date.now.epochSeconds)
        let start = CivilCalendar.instant(of: today, hour: startMinute / 60, minute: startMinute % 60)
        _usualStartsAt = State(initialValue: Date(epochSeconds: start))
        _usualDurationMinutes = State(initialValue: usual?.durationMinutes ?? 12 * 60)
    }

    private var isCreating: Bool {
        if case .create = mode { true } else { false }
    }

    private var asksUsualTime: Bool {
        switch mode {
        case .create: !hasSchedule
        case .edit(let category): store.openSchedule(of: category) == nil
        }
    }

    private var usualTime: DefaultShiftTime {
        DefaultShiftTime(startMinute: usualStartsAt.minuteOfDay, durationMinutes: usualDurationMinutes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome", text: $name, prompt: Text("Ex.: UTI Hospital X"))
                        .accessibilityIdentifier("category.name")
                } footer: {
                    Text("O lugar e o tipo de plantão.")
                }
                Section("Cor") {
                    ColorPalettePicker(selection: $color)
                }
                if isCreating {
                    Section {
                        Toggle("Tem escala fixa", isOn: $hasSchedule)
                            .accessibilityIdentifier("category.hasSchedule")
                    } footer: {
                        Text(
                            hasSchedule
                                ? "Depois de salvar, você define a escala."
                                : "Sem escala, o local serve para plantões avulsos.")
                    }
                }
                if asksUsualTime {
                    Section {
                        ShiftTimeFields(startsAt: $usualStartsAt, durationMinutes: $usualDurationMinutes)
                    } header: {
                        Text("Horário padrão")
                    } footer: {
                        Text("Aparece ao marcar dias ou adicionar um plantão extra neste local.")
                    }
                }
            }
            .navigationTitle(isCreating ? "Novo local" : "Editar local")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("category.save")
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func save() {
        do {
            switch mode {
            case .create:
                let category = try store.createCategory(
                    name: name, color: color, defaultTime: asksUsualTime ? usualTime : nil)
                if hasSchedule { onCreatedWithSchedule(category) }
            case .edit(let category):
                try store.updateCategory(
                    category, name: name, color: color,
                    defaultTime: asksUsualTime ? usualTime : category.defaultTime)
            }
            dismiss()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

#Preview {
    CategoryForm(mode: .create)
        .environment(AgendaStore.preview)
        .agendouEnvironment()
}
