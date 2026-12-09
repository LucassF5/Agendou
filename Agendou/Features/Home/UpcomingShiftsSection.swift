import AgendouCore
import AgendouStore
import SwiftUI

/// The shifts after the one on the card, to plan the next days without opening the calendar.
struct UpcomingShiftsSection: View {
    let shifts: [Occurrence]
    let onSelect: (CivilDate) -> Void
    @Environment(AgendaStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !shifts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Próximos plantões")
                    .font(.headline)
                VStack(spacing: 0) {
                    ForEach(Array(shifts.enumerated()), id: \.offset) { index, shift in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 16)
                        }
                        row(shift)
                    }
                }
                .padding(.horizontal)
                .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private func row(_ shift: Occurrence) -> some View {
        let category = store.category(id: shift.categoryID)
        let day = CivilCalendar.date(containing: shift.startsAt)
        // Side by side, or the time under the day and the local at accessibility sizes.
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            onSelect(day)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(category?.color ?? .gray)
                    .frame(width: 4, height: 36)
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(Formatting.shortWeekday(day)), \(Formatting.shortDay(day))")
                            .font(.subheadline.weight(.semibold))
                        Text(category?.name ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Formatting.timeRange(shift))
                        .font(.subheadline)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("upcoming.row")
    }
}
