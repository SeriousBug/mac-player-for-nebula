import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ShortcutSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 460, height: 560)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage("startupTab") private var startupTab = LibraryTab.latestVideos
    @AppStorage(UpdateChecker.automaticChecksKey) private var checkForUpdates = true

    var body: some View {
        Form {
            Picker("Open at launch:", selection: $startupTab) {
                ForEach(LibraryTab.allCases.filter { $0.externalURL == nil }, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            Toggle("Check for updates automatically", isOn: $checkForUpdates)
        }
        .formStyle(.grouped)
    }
}
