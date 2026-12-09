import AgendouCore
import AgendouStore
import SwiftData
import SwiftUI

@main
struct AgendouApp: App {
    private let container: ModelContainer
    @State private var store: AgendaStore
    @State private var notifier: ShiftNotifier
    private let tutorialGate: TutorialGate?

    init() {
        // UI tests start from an empty in-memory store and a fresh first launch.
        let isUITesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
        let defaults: UserDefaults
        do {
            container = try AgendouContainer.make(inMemory: isUITesting)
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
        if isUITesting {
            defaults = UserDefaults(suiteName: "ui-testing")!
            defaults.removePersistentDomain(forName: "ui-testing")
        } else {
            defaults = .standard
        }
        let store = AgendaStore(context: container.mainContext)
        store.seedIfFirstLaunch(defaults: defaults)
        _store = State(initialValue: store)
        let skipTutorial = isUITesting && ProcessInfo.processInfo.arguments.contains("-skip-tutorial")
        tutorialGate = skipTutorial ? nil : TutorialGate(store: store, defaults: defaults)
        if !isUITesting {
            ForegroundReminderPresenter.install()
        }
        _notifier = State(
            initialValue: ShiftNotifier(
                store: store, scheduler: isUITesting ? UITestReminderScheduler() : SystemReminderScheduler(),
                defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(tutorialGate: tutorialGate)
                .agendouEnvironment()
        }
        .modelContainer(container)
        .environment(store)
        .environment(notifier)
    }
}

extension View {
    /// Dates are shown and picked in the workplace time zone and in pt-BR, whatever the device says.
    func agendouEnvironment() -> some View {
        environment(\.timeZone, CivilCalendar.timeZone)
            .environment(\.calendar, CivilCalendar.calendar)
            .environment(\.locale, Locale(identifier: "pt_BR"))
    }
}
