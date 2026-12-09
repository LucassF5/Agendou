import XCTest

final class PeriodTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testOneMonthStopsBeforeTheSameDayNextMonthAndRenewingContinues() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI", repeat: "1")

        // One month from the first shift's day ends the day before that day of the next month. The month after
        // the one it ends in is empty until the schedule is renewed.
        let start = RepeatRule.firstShift
        let end = RepeatRule.end(from: start, months: 1)
        let emptyMonth = RepeatRule.monthAfter(RepeatRule.lastDay(before: end))
        app.tabBars.buttons["Calendário"].tap()
        showMonth(emptyMonth, in: app)
        XCTAssertTrue(app.staticTexts["summary.count"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["summary.count"].label, "0 plantões")

        app.tabBars.buttons["Escalas"].tap()
        app.buttons["category.row.UTI"].tap()
        XCTAssertTrue(app.staticTexts["schedule.until"].waitForExistence(timeout: 5))
        app.buttons["schedule.renew"].tap()
        app.buttons["repeat.1"].revealed(in: app).tap()
        snapshot(app, "renew-form")
        app.buttons["renew.save"].tap()

        // The renewal counts from the day after the old end and keeps the rotation (a shift every other day from
        // the first shift on), so the empty month gets shifts wherever that rotation falls in the new period.
        let renewedEnd = RepeatRule.end(from: end, months: 1)
        let expectsShifts = RepeatRule.hasShift(in: emptyMonth, rotatingFrom: start, from: end, until: renewedEnd)
        app.tabBars.buttons["Calendário"].tap()
        let count = app.staticTexts["summary.count"].label
        XCTAssertEqual(count != "0 plantões", expectsShifts, count)
    }

    @MainActor
    func testFormShowsTheEndDate() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.tabBars.buttons["Escalas"].tap()
        app.buttons["category.row.Extra"].tap()
        app.buttons["schedule.first"].tap()
        let three = app.buttons["repeat.3"].revealed(in: app)
        XCTAssertTrue(three.exists)
        three.tap()
        let until = app.staticTexts["repeat.until"].revealed(in: app)
        XCTAssertTrue(until.exists)
        XCTAssertTrue(until.label.hasPrefix("Vale até"), until.label)
        snapshot(app, "period-form")
    }

    @MainActor
    func testHomeWarnsWhenTheScheduleEndsWithinAWeek() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI", repeat: "1")
        app.tabBars.buttons["Início"].tap()

        // "1 mês" ends the day before the first shift's day a month later; the warning shows in its last 7 days.
        let end = RepeatRule.end(from: RepeatRule.firstShift, months: 1)
        let warns = end.timeIntervalSinceNow <= 7 * 86_400
        let banner = app.buttons["renewal.UTI"]
        if warns {
            XCTAssertTrue(banner.waitForExistence(timeout: 5))
            snapshot(app, "home-renewal")
            banner.tap()
            XCTAssertTrue(app.buttons["renew.save"].waitForExistence(timeout: 5))
            app.buttons["repeat.3"].revealed(in: app).tap()
            app.buttons["renew.save"].tap()
            XCTAssertTrue(banner.waitForNonExistence(timeout: 5))
        } else {
            XCTAssertFalse(banner.waitForExistence(timeout: 2))
        }
    }

    @MainActor
    func testSchedulesTabListsTheOnesEndingSoon() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI", repeat: "1")

        let end = RepeatRule.end(from: RepeatRule.firstShift, months: 1)
        let warns = end.timeIntervalSinceNow <= 7 * 86_400
        XCTAssertEqual(app.buttons["renewal.UTI"].waitForExistence(timeout: warns ? 5 : 2), warns)
    }
}

/// The "N months" rule of `RepeatPeriod` on the app's calendar: a period starting on day D runs through the day
/// before day D of the month N months later, or through that month's last day when it has no day D.
private enum RepeatRule {
    static let calendar = WorkplaceCalendar.calendar

    /// Midnight of the day of the first shift (`WorkplaceCalendar.nextShiftDay`), where a new category starts.
    static var firstShift: Date {
        calendar.date(from: WorkplaceCalendar.nextShiftDay())!
    }

    /// Midnight of the first day after a period that starts on `start` and lasts `months`.
    static func end(from start: Date, months: Int) -> Date {
        let target = calendar.date(byAdding: .month, value: months, to: monthStart(start))!
        let day = calendar.component(.day, from: start)
        if day <= calendar.range(of: .day, in: .month, for: target)!.count {
            return calendar.date(byAdding: .day, value: day - 1, to: target)!
        }
        return calendar.date(byAdding: .month, value: 1, to: target)!
    }

    /// The day before `end`, the last day of a period.
    static func lastDay(before end: Date) -> Date {
        calendar.date(byAdding: .day, value: -1, to: end)!
    }

    /// The first day of the month after the one `date` falls in.
    static func monthAfter(_ date: Date) -> Date {
        calendar.date(byAdding: .month, value: 1, to: monthStart(date))!
    }

    /// Whether a rotation with a shift on `start` and then every other day has a shift on a day of `month` that
    /// lies in `from..<until`.
    static func hasShift(in month: Date, rotatingFrom start: Date, from: Date, until: Date) -> Bool {
        let first = monthStart(month)
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        for offset in 0..<count {
            let day = calendar.date(byAdding: .day, value: offset, to: first)!
            let since = calendar.dateComponents([.day], from: start, to: day).day!
            if day >= from, day < until, since >= 0, since % 2 == 0 {
                return true
            }
        }
        return false
    }

    private static func monthStart(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date))!
    }
}

/// Taps the Calendar tab's next-month button until it shows `month`, counted from the current month.
@MainActor
private func showMonth(_ month: Date, in app: XCUIApplication) {
    let calendar = WorkplaceCalendar.calendar
    let today = calendar.dateComponents([.year, .month], from: .now)
    let shown = calendar.dateComponents([.year, .month], from: month)
    let ahead = (shown.year! - today.year!) * 12 + shown.month! - today.month!
    XCTAssertGreaterThanOrEqual(ahead, 0, "month \(shown)")
    for _ in 0..<max(ahead, 0) {
        app.buttons["DatePicker.NextMonth"].tap()
    }
}
