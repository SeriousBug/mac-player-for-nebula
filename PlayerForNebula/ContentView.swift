import OSLog
import SwiftUI
import WebKit

private let logger = Logger(subsystem: "dev.bgenc.player-for-nebula", category: "Auth")

struct ContentView: View {
    @Environment(NebulaSession.self) private var session

    var body: some View {
        Group {
            if session.isSignedIn {
                LibraryView()
            } else {
                SignInView { apiKey in
                    session.signIn(apiKey: apiKey)
                }
            }
        }
        .frame(minWidth: 800, minHeight: 500)
        .background(MainWindowReader())
    }
}

/// Keeps track of the window the library lives in, so key handling ignores other windows like Settings.
private struct MainWindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowTracking() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowTracking: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            MainWindow.current = window
        }
    }
}

enum LibraryTab: String, CaseIterable {
    case explore
    case latestVideos
    case followedChannels
    case watchLater
    case watchHistory
    case latestEpisodes
    case followedPodcasts
    case savedEpisodes
    case listenHistory
    case classes
    case store

    var title: LocalizedStringKey {
        switch self {
        case .explore: "Explore"
        case .latestVideos: "Latest Videos"
        case .followedChannels: "Followed Channels"
        case .watchLater: "Watch Later"
        case .watchHistory: "Watch History"
        case .latestEpisodes: "Latest Episodes"
        case .followedPodcasts: "Followed Podcasts"
        case .savedEpisodes: "Saved Episodes"
        case .listenHistory: "Listen History"
        case .classes: "Classes"
        case .store: "Store"
        }
    }

    var systemImage: String {
        switch self {
        case .explore: "safari"
        case .latestVideos: "play.rectangle"
        case .followedChannels: "person.2"
        case .watchLater: "clock"
        case .watchHistory: "clock.arrow.circlepath"
        case .latestEpisodes: "dot.radiowaves.left.and.right"
        case .followedPodcasts: "mic"
        case .savedEpisodes: "bookmark"
        case .listenHistory: "clock.arrow.circlepath"
        case .classes: "graduationcap"
        case .store: "bag"
        }
    }

    var externalURL: URL? {
        switch self {
        case .classes: URL(string: "https://nebula.tv/classes?utm_source=player-for-nebula")
        case .store: URL(string: "https://store.nebula.tv/?utm_source=player-for-nebula")
        default: nil
        }
    }
}

private struct LibraryView: View {
    @Environment(WatchLaterStore.self) private var watchLaterStore
    @Environment(SavedEpisodesStore.self) private var savedEpisodesStore
    @Environment(\.openURL) private var openURL
    @AppStorage("startupTab") private var startupTab = LibraryTab.latestVideos
    @State private var selectedTab: LibraryTab?

    var body: some View {
        TabView(selection: Binding { selectedTab ?? startupTab } set: { tab in
            if let url = tab.externalURL {
                openURL(url)
            } else {
                selectedTab = tab
            }
        }) {
            tab(.explore) {
                LibraryStack {
                    ExploreView()
                }
            }
            TabSection("Videos") {
                tab(.latestVideos) {
                    LibraryStack {
                        LatestVideosView()
                    }
                }
                tab(.followedChannels) {
                    LibraryStack {
                        FollowedChannelsView()
                    }
                }
                tab(.watchLater) {
                    LibraryStack {
                        EpisodeListView(
                            emptyMessage: "No videos saved to watch later",
                            version: watchLaterStore.version,
                            isRemoved: { watchLaterStore.isInWatchLater($0.id) == false },
                            loadPage: NebulaAPI.watchLater
                        )
                    }
                }
                tab(.watchHistory) {
                    LibraryStack {
                        EpisodeListView(emptyMessage: "No watched videos yet", loadPage: NebulaAPI.watchHistory)
                    }
                }
            }
            TabSection("Podcasts") {
                tab(.latestEpisodes) {
                    LibraryStack {
                        PodcastEpisodeListView(
                            emptyMessage: "No episodes from podcasts you follow",
                            loadPage: NebulaAPI.latestFollowedPodcastEpisodes
                        )
                    }
                }
                tab(.followedPodcasts) {
                    LibraryStack {
                        FollowedPodcastsView()
                    }
                }
                tab(.savedEpisodes) {
                    LibraryStack {
                        PodcastEpisodeListView(
                            emptyMessage: "No saved episodes",
                            version: savedEpisodesStore.version,
                            isRemoved: { savedEpisodesStore.isSaved($0.id) == false },
                            loadPage: NebulaAPI.savedEpisodes
                        )
                    }
                }
                tab(.listenHistory) {
                    LibraryStack {
                        PodcastEpisodeListView(emptyMessage: "No episodes listened to yet", loadPage: NebulaAPI.listenHistory)
                    }
                }
            }
            tab(.classes) {}
            tab(.store) {}
        }
        .tabViewStyle(.sidebarAdaptable)
        .background(SidebarStaysOpenOnResize())
        .handlesKeys(scope: .global) { chord in
            guard chord.control, chord.key == KeyChord.Key.named("tab") else { return false }
            step(by: chord.shift ? -1 : 1)
            return true
        }
    }

    /// Steps through the tabs that stay in the app, wrapping at both ends.
    private func step(by offset: Int) {
        let tabs = LibraryTab.allCases.filter { $0.externalURL == nil }
        guard let index = tabs.firstIndex(of: selectedTab ?? startupTab) else { return }
        selectedTab = tabs[(index + offset + tabs.count) % tabs.count]
    }

    private func tab(_ tab: LibraryTab, @ViewBuilder content: () -> some View) -> some TabContent<LibraryTab> {
        Tab(tab.title, systemImage: tab.systemImage, value: tab, content: content)
    }
}

/// A tab's navigation stack, with the destinations every library screen shares. The path is kept here
/// so the keyboard can open the selected card the same way a click does.
private struct LibraryStack<Content: View>: View {
    @ViewBuilder var content: Content

    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            content
                .environment(\.navigate, NavigateAction { path.append($0) })
                .libraryDestinations()
        }
    }
}

/// Leaving full screen briefly shrinks the window, which makes AppKit auto-collapse the sidebar.
/// The split view autosaves that, so the sidebar would stay hidden on every later launch.
private struct SidebarStaysOpenOnResize: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowObserver() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowObserver: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // The split view is added to the window after this view.
            DispatchQueue.main.async { [weak self] in
                guard let splitView = self?.window?.contentView.flatMap(Self.splitView(in:)),
                      let controller = splitView.delegate as? NSSplitViewController else { return }
                for item in controller.splitViewItems where item.behavior == .sidebar {
                    item.canCollapseFromWindowResize = false
                }
            }
        }

        private static func splitView(in view: NSView) -> NSSplitView? {
            if let splitView = view as? NSSplitView { return splitView }
            return view.subviews.lazy.compactMap(splitView(in:)).first
        }
    }
}

private extension View {
    func libraryDestinations() -> some View {
        navigationDestination(for: VideoEpisode.self) { episode in
            PlayerView(episode: episode)
                .navigationTitle(episode.title)
                .environment(\.dismissesOnEscape, true)
        }
        .navigationDestination(for: ChannelRoute.self) { route in
            ChannelView(slug: route.slug)
                .environment(\.dismissesOnEscape, true)
        }
        .navigationDestination(for: PodcastRoute.self) { route in
            PodcastView(slug: route.slug)
                .environment(\.dismissesOnEscape, true)
        }
        .navigationDestination(for: PodcastEpisode.self) { episode in
            PodcastPlayerView(episode: episode)
                .navigationTitle(episode.title)
                .environment(\.dismissesOnEscape, true)
        }
    }
}

private struct LatestVideosView: View {
    @Environment(NebulaSession.self) private var session
    @State private var list = PagedList<VideoEpisode>()

    var body: some View {
        VideoGrid(
            episodes: list.items,
            onReachEnd: { Task { await list.loadMore(session: session) } },
            header: { EmptyView() },
            footer: {
                PagedListFooter(
                    list: list,
                    errorTitle: "Couldn't load videos",
                    emptyMessage: "No videos from channels you follow"
                )
            }
        )
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await list.reload(session: session) }
            }
            .keyboardShortcut("r")
        }
        .task {
            await list.load("followed", session: session) { pageURL, token in
                try await NebulaAPI.latestFollowedEpisodes(pageURL: pageURL, token: token)
            }
        }
    }
}

/// Signs in with the saved Nebula cookie when there is one. Otherwise loads the login page out of sight
/// and only reveals it if Nebula doesn't redirect away from it, which means the user has to log in.
private struct SignInView: View {
    let onSignedIn: (String) -> Void

    @State private var dataStore: WKWebsiteDataStore
    @State private var page: WebPage
    @State private var isLoginPageVisible = false
    @State private var didSignIn = false

    init(onSignedIn: @escaping (String) -> Void) {
        self.onSignedIn = onSignedIn
        let dataStore = WKWebsiteDataStore.default()
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = dataStore
        _dataStore = State(initialValue: dataStore)
        _page = State(initialValue: WebPage(configuration: configuration))
    }

    var body: some View {
        ZStack {
            WebView(page)
                .opacity(isLoginPageVisible ? 1 : 0)
            if !isLoginPageVisible {
                ProgressView()
            }
        }
        .task {
            if let apiKey = await savedAPIKey() {
                logger.info("Signing in with saved cookie")
                didSignIn = true
                onSignedIn(apiKey)
                return
            }
            page.load(URL(string: "https://nebula.tv/login"))
        }
        // Nebula's web app navigates client-side after login, so this relies on
        // WebPage.url following history.pushState rather than on a page load.
        .onChange(of: page.url) { _, url in
            guard !didSignIn, url?.host() == "nebula.tv", url?.path() == "/featured" else { return }
            didSignIn = true
            Task { await finishSignIn() }
        }
        .onChange(of: page.isLoading) { _, isLoading in
            guard !isLoading, !isLoginPageVisible else { return }
            Task {
                // A signed-in session redirects from /login client-side shortly after the page loads.
                try? await Task.sleep(for: .seconds(1.5))
                if !didSignIn, page.url?.path().hasPrefix("/login") == true {
                    isLoginPageVisible = true
                }
            }
        }
    }

    private func savedAPIKey() async -> String? {
        let cookies = await dataStore.httpCookieStore.allCookies()
        return cookies.first { $0.name == NebulaAPI.apiKeyCookieName && $0.domain.hasSuffix("nebula.tv") }?.value
    }

    private func finishSignIn() async {
        guard let apiKey = await savedAPIKey() else {
            logger.error("No \(NebulaAPI.apiKeyCookieName, privacy: .public) cookie after reaching /featured")
            didSignIn = false
            isLoginPageVisible = true
            return
        }
        logger.info("Signed in, closing web view")
        onSignedIn(apiKey)
    }
}

#Preview {
    ContentView()
        .environment(NebulaSession())
}
