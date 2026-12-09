import AgendouCore
import SwiftUI

/// Start time and length of a shift, with the resulting "19:00 – 07:00 (+1)". Rows for a `Form` section.
struct ShiftTimeFields: View {
    @Binding var startsAt: Date
    @Binding var durationMinutes: Int

    var body: some View {
        DatePicker("Início", selection: $startsAt, displayedComponents: .hourAndMinute)
        Stepper(value: $durationMinutes, in: 30...(7 * 24 * 60), step: 30) {
            LabeledContent("Duração", value: Formatting.duration(durationMinutes * 60))
        }
        LabeledContent(
            "Plantão",
            value: Formatting.clockRange(
                startOfDay: Int64(startsAt.minuteOfDay * 60), duration: Int64(durationMinutes * 60)))
    }
}

extension Date {
    /// Minutes after midnight, workplace time.
    var minuteOfDay: Int {
        let time = CivilCalendar.calendar.dateComponents([.hour, .minute], from: self)
        return time.hour! * 60 + time.minute!
    }
}
