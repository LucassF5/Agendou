import AgendouCore
import Foundation
import Testing

@testable import AgendouStore

struct CategoryTests {
    @Test func createsCategoryWithTrimmedName() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "  UTI Hospital X \n", color: .indigo)
        #expect(category.name == "UTI Hospital X")
        #expect(category.colorKey == "indigo")
        #expect(category.createdAt == agenda.now)
        #expect(agenda.store.activeCategories().map(\.id) == [category.id])
    }

    @Test func rejectsBlankName() {
        let agenda = TestAgenda()
        #expect(throws: AgendaError.emptyName) { try agenda.store.createCategory(name: "   ", color: .teal) }
    }

    @Test func updatesNameAndColor() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "UTI", color: .teal)
        try agenda.store.updateCategory(category, name: " Pronto-socorro ", color: .red, defaultTime: nil)
        #expect(category.name == "Pronto-socorro")
        #expect(category.colorKey == "red")
        #expect(throws: AgendaError.emptyName) {
            try agenda.store.updateCategory(category, name: "", color: .red, defaultTime: nil)
        }
    }

    @Test func seedsExtraCategoryOnlyOnFirstLaunch() throws {
        let agenda = TestAgenda()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!

        agenda.store.seedIfFirstLaunch(defaults: defaults)
        #expect(agenda.store.activeCategories().map(\.name) == ["Extra"])

        try agenda.store.deletePermanently(agenda.store.activeCategories()[0])
        agenda.store.seedIfFirstLaunch(defaults: defaults)
        #expect(agenda.store.activeCategories().isEmpty)
    }

    @Test func doesNotSeedWhenCategoriesAlreadyExist() throws {
        let agenda = TestAgenda()
        _ = try agenda.store.createCategory(name: "UTI", color: .teal)
        agenda.store.seedIfFirstLaunch(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        #expect(agenda.store.activeCategories().map(\.name) == ["UTI"])
    }

    @Test func listsCategoriesInCreationOrder() throws {
        let agenda = TestAgenda()
        _ = try agenda.store.createCategory(name: "B", color: .teal)
        agenda.now += 1
        _ = try agenda.store.createCategory(name: "A", color: .teal)
        #expect(agenda.store.activeCategories().map(\.name) == ["B", "A"])
    }

    @Test func keepsAndClearsTheUsualTime() throws {
        let agenda = TestAgenda()
        let category = try agenda.store.createCategory(name: "PS", color: .red)
        #expect(category.defaultTime == nil)

        let night = DefaultShiftTime(startMinute: 19 * 60 + 30, durationMinutes: 12 * 60)
        try agenda.store.updateCategory(category, name: "PS", color: .red, defaultTime: night)
        #expect(category.defaultTime == night)

        try agenda.store.updateCategory(category, name: "PS", color: .red, defaultTime: nil)
        #expect(category.defaultTime == nil)
    }

    @Test(arguments: [(-1, 60), (24 * 60, 60), (0, 0), (0, 7 * 24 * 60 + 1)])
    func refusesAnImpossibleUsualTime(startMinute: Int, durationMinutes: Int) throws {
        let agenda = TestAgenda()
        let time = DefaultShiftTime(startMinute: startMinute, durationMinutes: durationMinutes)
        #expect(throws: AgendaError.invalidDuration) {
            try agenda.store.createCategory(name: "PS", color: .red, defaultTime: time)
        }
        #expect(agenda.store.activeCategories().isEmpty)
    }
}
