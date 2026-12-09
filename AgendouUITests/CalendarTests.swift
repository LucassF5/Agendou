import XCTest

final class CalendarTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCancelsAndRestoresAScheduledShift() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI")
        app.tabBars.buttons["Calendário"].tap()
        snapshot(app, "calendar-grid")
        app.openDay(WorkplaceCalendar.nextShiftDay())

        let menu = app.buttons["shift.menu.UTI"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        snapshot(app, "day-sheet")
        menu.tap()
        app.buttons["Cancelar plantão"].tap()

        let restore = app.buttons["restore.UTI"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shift.menu.UTI"].exists)
        restore.tap()
        XCTAssertTrue(app.buttons["shift.menu.UTI"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["restore.UTI"].exists)
    }

    @MainActor
    func testAddsAndDeletesAnExtraOnARestDay() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI")
        app.openDay(WorkplaceCalendar.nextShiftDay(plusDays: 1))

        XCTAssertTrue(app.buttons["day.addExtra"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shift.menu.UTI"].exists)
        app.buttons["day.addExtra"].tap()
        XCTAssertTrue(app.buttons["extra.save"].waitForExistence(timeout: 5))
        snapshot(app, "extra-form")
        app.buttons["extra.save"].tap()

        let menu = app.buttons["shift.menu.UTI"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Excluir plantão"].tap()
        XCTAssertTrue(app.buttons["daysheet.confirmDelete"].waitForExistence(timeout: 5))
        pause()
        dismissPopover(app)
        XCTAssertTrue(app.buttons["daysheet.confirmDelete"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(menu.exists, "cancelling keeps the extra")

        menu.tap()
        app.buttons["Excluir plantão"].tap()
        app.buttons["daysheet.confirmDelete"].firstMatch.tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testMarksSeveralDaysAtOnce() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.tabBars.buttons["Calendário"].tap()
        app.buttons["calendar.addShifts"].tap()

        let save = app.buttons["addShifts.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled, "no day picked yet")
        app.pickDaysOfNextMonth([10, 20, 25])
        XCTAssertEqual(save.label, "Adicionar 3 plantões")
        snapshot(app, "pick-days")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        // `calendarCell` moves the grid to next month; the other days are looked up there.
        XCTAssertTrue(app.cellShowsDots(app.calendarCell(WorkplaceCalendar.nextMonth(day: 20))))
        let month = WorkplaceCalendar.monthNames[WorkplaceCalendar.nextMonth(day: 1).month! - 1]
        func cell(_ day: Int) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", \(day) de \(month)")).firstMatch
        }
        XCTAssertFalse(app.cellShowsDots(cell(21)))
        cell(10).tap()
        XCTAssertTrue(app.buttons["shift.menu.Extra"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testChangesTheScheduleOfACategoryWithOneFromTheAddButton() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI")
        app.tabBars.buttons["Calendário"].tap()
        app.buttons["calendar.addShifts"].tap()

        let category = app.buttons["addShifts.category"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["addShifts.calendar"].exists, "Extra, without a schedule, picks days")
        category.tap()
        app.buttons["UTI"].tap()

        let preset = app.buttons["preset.24x48"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["addShifts.calendar"].exists, "the schedule makes the shifts")
        preset.tap()
        let save = app.buttons["addShifts.save"]
        XCTAssertEqual(save.label, "Salvar escala")
        snapshot(app, "add-shifts-schedule")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Escalas"].tap()
        app.buttons["category.row.UTI"].tap()
        XCTAssertTrue(app.staticTexts["schedule.current"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["schedule.current"].label, "24x48")
    }

    @MainActor
    func testAdjustsAScheduledShiftAndUndoesIt() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI")
        app.openDay(WorkplaceCalendar.nextShiftDay())

        let row = app.descendants(matching: .any)["shift.UTI"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let before = row.label
        app.buttons["shift.menu.UTI"].tap()
        app.buttons["Editar horário"].tap()
        let duration = app.steppers["extra.duration"]
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        duration.buttons.element(boundBy: 0).tap()
        app.buttons["extra.save"].tap()

        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertNotEqual(row.label, before, "the shift now has another length")
        let adjusted = row.label
        app.buttons["shift.menu.UTI"].tap()
        app.buttons["Desfazer ajuste"].tap()
        XCTAssertTrue(app.buttons["daysheet.confirmUndo"].waitForExistence(timeout: 5))
        pause()
        dismissPopover(app)
        XCTAssertTrue(app.buttons["daysheet.confirmUndo"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, adjusted, "cancelling keeps the adjusted length")

        app.buttons["shift.menu.UTI"].tap()
        app.buttons["Desfazer ajuste"].tap()
        app.buttons["daysheet.confirmUndo"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, before)
    }

    @MainActor
    func testKeepsTheDayNote() {
        let app = XCUIApplication.agendou()
        app.launch()
        let today = WorkplaceCalendar.calendar.dateComponents([.year, .month, .day], from: .now)
        app.openDay(today)

        let note = app.textViews["day.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Troquei com a Ana")
        app.buttons["day.done"].tap()

        app.openDay(today)
        XCTAssertTrue(app.textViews["day.note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["day.note"].value as? String, "Troquei com a Ana")
    }

    /// Regression: a day with shifts of two categories lost its dots.
    @MainActor
    func testShowsDotsOnDaysWithTwoCategories() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.createCategory("UTI")
        app.addCategory("PS", preset: "24x72")

        // 12x36 and 24x72 from the same 07:00: both on the first day, only UTI two days later.
        let both = app.calendarCell(WorkplaceCalendar.nextShiftDay())
        snapshot(app, "two-categories")
        XCTAssertTrue(app.cellShowsDots(both), "day with UTI and PS")

        app.terminate()
        app.launch()
        app.createCategory("UTI")
        let one = app.calendarCell(WorkplaceCalendar.nextShiftDay(plusDays: 2))
        XCTAssertTrue(app.cellShowsDots(one), "day with UTI only")
    }

    /// Regression: night shifts marked by hand came out as 07:00 – 19:00 when the next month was marked.
    @MainActor
    func testMarksEveryMonthAtThePlacesUsualTime() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.tabBars.buttons["Escalas"].tap()
        app.buttons["category.row.Extra"].tap()
        app.buttons["Editar"].tap()
        app.setStartHour("19", from: "07:00")
        snapshot(app, "usual-time-edit")
        app.buttons["category.save"].tap()
        XCTAssertTrue(app.buttons["category.save"].waitForNonExistence(timeout: 5))

        let night = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS '19:00 – 07:00 (+1)'")
        ).firstMatch
        app.tabBars.buttons["Calendário"].tap()
        app.buttons["calendar.addShifts"].tap()
        XCTAssertTrue(night.waitForExistence(timeout: 5), "usual time offered")
        app.pickDaysOfNextMonth([10])
        app.buttons["addShifts.save"].tap()
        XCTAssertTrue(app.buttons["addShifts.save"].waitForNonExistence(timeout: 5))

        // Next month: the "+" still offers the night shift, and what is saved is a night shift.
        app.buttons["DatePicker.NextMonth"].tap()
        app.buttons["calendar.addShifts"].tap()
        XCTAssertTrue(night.waitForExistence(timeout: 5), "usual time offered next month")
        snapshot(app, "usual-time-next-month")
        app.buttons["Cancelar"].tap()
        app.openMarkedDay(10)
        let row = app.descendants(matching: .any)["shift.Extra"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("19:00 – 07:00 (+1)"), row.label)
        snapshot(app, "usual-time-day")
    }

    @MainActor
    func testANewPlaceWithoutScheduleKeepsItsUsualTime() {
        let app = XCUIApplication.agendou()
        app.launch()
        app.tabBars.buttons["Escalas"].tap()
        app.buttons["Novo local"].tap()
        let field = app.textFields["category.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("PS")
        app.switches["category.hasSchedule"].revealed(in: app).switches.firstMatch.tap()
        app.swipeUp()
        app.setStartHour("19", from: "07:00")
        snapshot(app, "usual-time-new-place")
        app.buttons["category.save"].tap()
        XCTAssertTrue(app.buttons["category.row.PS"].waitForExistence(timeout: 5))

        // The "+" opens on "Extra" (07:00); switching the place brings its usual time.
        app.tabBars.buttons["Calendário"].tap()
        app.buttons["calendar.addShifts"].tap()
        let place = app.buttons["addShifts.category"]
        XCTAssertTrue(place.waitForExistence(timeout: 5))
        place.tap()
        app.buttons["PS"].tap()
        let night = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS '19:00 – 07:00 (+1)'")
        ).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: 5))
    }

    /// The confirmation is a popover on iOS 26: it has no Cancel button, a tap outside cancels.
    @MainActor
    private func dismissPopover(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.45)).tap()
    }
}
