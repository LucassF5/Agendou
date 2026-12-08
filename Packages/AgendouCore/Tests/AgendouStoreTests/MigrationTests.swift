import Foundation
import SwiftData
import Testing

@testable import AgendouStore

struct MigrationTests {
    @Test func opensAVersionOneStoreAndKeepsItsSchedulesWithoutPeriod() throws {
        let url = URL.temporaryDirectory.appending(path: "agendou-v1-\(UUID()).store")
        do {
            let schema = Schema(versionedSchema: AgendouSchemaV1.self)
            let v1 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let category = AgendouSchemaV1.ShiftCategory(name: "UTI", colorKey: "teal", createdAt: .now)
            v1.mainContext.insert(category)
            v1.mainContext.insert(
                AgendouSchemaV1.CategorySchedule(
                    category: category, workSeconds: 43_200, restSeconds: 129_600, anchorAt: .now, startsAt: .now,
                    createdAt: .now))
            try v1.mainContext.save()
        }

        let v2 = try AgendouContainer.make(at: url)
        let schedules = try v2.mainContext.fetch(FetchDescriptor<CategorySchedule>())
        #expect(schedules.count == 1)
        #expect(schedules.first?.repeatsUntil == nil)
        #expect(schedules.first?.category?.name == "UTI")
    }

    @Test func opensAVersionTwoStoreAndKeepsItsPlacesWithoutUsualTime() throws {
        let url = URL.temporaryDirectory.appending(path: "agendou-v2-\(UUID()).store")
        do {
            let schema = Schema(versionedSchema: AgendouSchemaV2.self)
            let v2 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let category = AgendouSchemaV2.ShiftCategory(name: "PS", colorKey: "red", createdAt: .now)
            v2.mainContext.insert(category)
            v2.mainContext.insert(
                AgendouSchemaV2.ShiftOverride(
                    category: category, kindRaw: 0, startsAt: at(2026, 9, 30, 19), endsAt: at(2026, 10, 1, 7),
                    createdAt: .now))
            try v2.mainContext.save()
        }

        let v3 = try AgendouContainer.make(at: url)
        let categories = try v3.mainContext.fetch(FetchDescriptor<ShiftCategory>())
        #expect(categories.map(\.name) == ["PS"])
        #expect(categories.first?.defaultTime == nil)
        #expect(categories.first?.overrides.map(\.startsAt) == [at(2026, 9, 30, 19)])
    }
}
