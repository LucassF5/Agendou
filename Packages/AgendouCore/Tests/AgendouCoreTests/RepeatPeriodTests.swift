import Testing

@testable import AgendouCore

struct RepeatPeriodTests {
    private func day(_ string: String) -> CivilDate { CivilDate(string: string)! }
    private func midnight(_ string: String) -> Int64 { CivilCalendar.interval(of: day(string)).lowerBound }

    @Test func addsMonthsAcrossYears() {
        #expect(CivilMonth(year: 2026, month: 10).adding(months: 3) == CivilMonth(year: 2027, month: 1))
        #expect(CivilMonth(year: 2026, month: 1).adding(months: -1) == CivilMonth(year: 2025, month: 12))
        #expect(CivilMonth(year: 2026, month: 5).adding(months: 0) == CivilMonth(year: 2026, month: 5))
    }

    /// (start, months, last day inclusive)
    @Test(arguments: [
        ("2026-10-05", 1, "2026-11-04"),
        ("2026-10-05", 3, "2027-01-04"),
        ("2026-10-05", 6, "2027-04-04"),
        ("2026-01-15", 3, "2026-04-14"),
        ("2026-10-01", 1, "2026-10-31"),
        ("2026-09-30", 1, "2026-10-29"),
        // The same day does not exist in the target month: the period runs through that month's last day.
        ("2026-10-31", 1, "2026-11-30"),
        ("2026-05-31", 1, "2026-06-30"),
        ("2026-03-31", 3, "2026-06-30"),
        ("2026-01-30", 1, "2026-02-28"),
        ("2026-01-29", 1, "2026-02-28"),
        ("2026-01-28", 1, "2026-02-27"),
        ("2028-01-30", 1, "2028-02-29"),
        ("2028-01-29", 1, "2028-02-28"),
        ("2028-02-29", 1, "2028-03-28"),
        ("2026-08-31", 6, "2027-02-28"),
        ("2027-08-31", 6, "2028-02-29"),
        // December into January.
        ("2026-12-15", 1, "2027-01-14"),
        ("2026-12-31", 1, "2027-01-30"),
        ("2026-12-01", 1, "2026-12-31"),
        ("2026-11-30", 3, "2027-02-28"),
    ])
    func monthsCountFromTheStartDay(start: String, months: Int, last: String) {
        let period = RepeatPeriod.months(months)
        #expect(period.lastDay(startingOn: day(start)) == day(last))
        #expect(period.end(startingOn: day(start)) == midnight(last) + 86_400)
    }

    @Test func monthsEndIsMidnightOfTheSameDayLaterWhenItExists() {
        #expect(RepeatPeriod.months(1).end(startingOn: day("2026-10-05")) == midnight("2026-11-05"))
        #expect(RepeatPeriod.months(1).end(startingOn: day("2026-10-31")) == midnight("2026-12-01"))
    }

    /// Every start day of three years, for each option: the period covers the start day, a later start
    /// never ends earlier, and it never runs past the same day-of-month N months later.
    @Test(arguments: [1, 3, 6])
    func monthsAreMonotonicAndNeverShort(months: Int) {
        var previousEnd: Int64?
        var start = day("2026-01-01")
        while start < day("2029-01-01") {
            let period = RepeatPeriod.months(months)
            let end = period.end(startingOn: start)
            #expect(period.lastDay(startingOn: start) >= start)
            if let previousEnd { #expect(end >= previousEnd) }
            let target = CivilMonth(start).adding(months: months)
            let dayAfter = period.lastDay(startingOn: start).adding(days: 1)
            if start.day <= target.numberOfDays {
                #expect(dayAfter == CivilDate(year: target.year, month: target.month, day: start.day))
            } else {
                #expect(dayAfter == target.next.firstDay)
            }
            previousEnd = end
            start = start.adding(days: 1)
        }
    }

    @Test func throughEndsAtTheStartOfTheNextDay() {
        #expect(RepeatPeriod.through(day("2026-10-15")).end(startingOn: day("2026-10-05")) == midnight("2026-10-16"))
    }

    @Test func lastDayIsTheDayBeforeTheEnd() {
        #expect(RepeatPeriod.months(1).lastDay(startingOn: day("2026-10-05")) == day("2026-11-04"))
        #expect(RepeatPeriod.through(day("2026-10-15")).lastDay(startingOn: day("2026-10-05")) == day("2026-10-15"))
    }
}
