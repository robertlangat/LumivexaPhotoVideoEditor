import SwiftUI
import SwiftData

@main struct LumivexaApp: App {
    @State private var settings: AppSettings
    @State private var projects: ProjectService
    @State private var router: AppRouter
    init() {
        if AppInfo.Launch.freshInstall, let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        let p = ProjectService(inMemory: false); if AppInfo.Launch.freshInstall { p.deleteAll() }
        let s = AppSettings.shared; if AppInfo.Launch.arguments.contains("-skipOnboarding") { s.hasOnboarded = true }
        _settings = State(initialValue: s); _projects = State(initialValue: p); _router = State(initialValue: AppRouter(projects: p))
    }
    var body: some Scene {
        WindowGroup { RootView().environment(settings).environment(projects).environment(router).tint(Theme.purple).preferredColorScheme(settings.appearance.scheme) }.modelContainer(projects.container)
    }
}
