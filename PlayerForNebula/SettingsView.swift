import Sparkle
import SwiftUI

struct SettingsView: View {
    let updater: SPUUpdater

    var body: some View {
        TabView {
            GeneralSettingsView(updater: updater)
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 460, height: 560)
    }
}

private struct GeneralSettingsView: View {
    let updater: SPUUpdater
    @AppStorage("startupTab") private var startupTab = LibraryTab.latestVideos

    var body: some View {
        Form {
            Picker("Open at launch:", selection: $startupTab) {
                ForEach(LibraryTab.allCases.filter { $0.externalURL == nil }, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            UpdaterSettingsView(updater: updater)
        }
        .formStyle(.grouped)
    }
}
