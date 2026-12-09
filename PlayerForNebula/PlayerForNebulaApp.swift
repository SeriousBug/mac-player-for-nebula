import SwiftUI

@main
struct PlayerForNebulaApp: App {
    @State private var session = NebulaSession()
    @State private var exclusivityIcons = ExclusivityIcons()
    @State private var followStore = FollowStore()
    @State private var watchLaterStore = WatchLaterStore()
    @State private var watchedStore = WatchedStore()
    @State private var savedEpisodesStore = SavedEpisodesStore()
    @State private var shortcutStore = ShortcutStore()
    @State private var keyRouter = KeyRouter()
    private let updateController = UpdateController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(session)
                .environment(followStore)
                .environment(watchLaterStore)
                .environment(watchedStore)
                .environment(savedEpisodesStore)
                .environment(shortcutStore)
                .environment(keyRouter)
                .environment(exclusivityIcons)
                .task { await exclusivityIcons.load() }
        }
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesView(updater: updateController.updater)
            }
            CommandGroup(after: .appSettings) {
                Button("Sign Out") {
                    Task { await session.signOut() }
                }
                .disabled(!session.isSignedIn)
            }
        }
        Settings {
            SettingsView(updater: updateController.updater)
                .environment(shortcutStore)
        }
    }
}
