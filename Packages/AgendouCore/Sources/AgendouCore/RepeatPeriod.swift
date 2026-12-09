/// How long a schedule version repeats: a number of months counted from the day it starts, or through a
/// chosen last day.
public enum RepeatPeriod: Hashable, Sendable {
    /// Starting on day D of a month, N months run through the day before day D of the month N months later:
    /// Jan 15 + 3 months is through Apr 14. When that month has no day D (31 in a 30-day month, 29 to 31 in
    /// February), they run through its last day: Oct 31 + 1 month is through Nov 30, Jan 30 + 1 month through
    /// Feb 28 (29 in leap years). Starting on the 1st this is whole calendar months.
    case months(Int)
    /// Inclusive last day.
    case through(CivilDate)

    /// Exclusive end instant: midnight of the day after the last day.
    public func end(startingOn day: CivilDate) -> Int64 {
        switch self {
        case .months(let count):
            let month = CivilMonth(day).adding(months: count)
            let endDay =
                day.day <= month.numberOfDays
                ? CivilDate(year: month.year, month: month.month, day: day.day) : month.next.firstDay
            return CivilCalendar.interval(of: endDay).lowerBound
        case .through(let lastDay):
            return CivilCalendar.interval(of: lastDay).upperBound
        }
    }

    public func lastDay(startingOn day: CivilDate) -> CivilDate {
        CivilCalendar.date(containing: end(startingOn: day) - 1)
    }
}
