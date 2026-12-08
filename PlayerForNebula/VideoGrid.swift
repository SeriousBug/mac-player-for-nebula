import SwiftUI

struct ChannelRoute: Hashable {
    let slug: String
}

struct VideoGrid<Header: View, Footer: View>: View {
    let episodes: [VideoEpisode]
    var showsChannel = true
    /// Called when the last video scrolls into view.
    var onReachEnd: (() -> Void)?
    @ViewBuilder var header: Header
    @ViewBuilder var footer: Footer

    @Environment(NebulaSession.self) private var session
    @Environment(WatchLaterStore.self) private var watchLaterStore
    @Environment(WatchedStore.self) private var watchedStore

    var body: some View {
        CardGrid(
            items: episodes,
            minCardWidth: 260,
            maxCardWidth: 480,
            maxColumns: 3,
            onReachEnd: onReachEnd,
            openValue: { $0 },
            onToggle: { episode in
                let inWatchLater = watchLaterStore.isInWatchLater(episode.id) ?? false
                Task { await watchLaterStore.setInWatchLater(!inWatchLater, episodeID: episode.id, session: session) }
            },
            scope: .videoGrid,
            card: { VideoCard(episode: $0, showsChannel: showsChannel) },
            header: { header },
            footer: { footer }
        )
        .task(id: episodes.map(\.id)) {
            await watchLaterStore.loadStates(for: episodes.map(\.id), session: session)
        }
        .task(id: episodes.map(\.id)) {
            await watchedStore.loadStates(for: episodes.map(\.id), session: session)
        }
    }
}

struct CardGrid<Item: Identifiable, Card: View, Header: View, Footer: View>: View {
    let items: [Item]
    let minCardWidth: CGFloat
    let maxCardWidth: CGFloat
    let maxColumns: Int
    /// Called when the last item scrolls into view.
    var onReachEnd: (() -> Void)?
    /// The navigation value of an item, so Return can open the selected one.
    let openValue: (Item) -> any Hashable
    /// Adds the selected item to watch later or to saved episodes, depending on `scope`.
    var onToggle: ((Item) -> Void)?
    let scope: ShortcutScope
    @ViewBuilder var card: (Item) -> Card
    @ViewBuilder var header: Header
    @ViewBuilder var footer: Footer

    private let spacing: CGFloat = 20

    @Environment(ShortcutStore.self) private var shortcuts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissesOnEscape) private var dismissesOnEscape
    @Environment(\.navigate) private var navigate

    @State private var columnCount = 1
    @State private var selectedID: Item.ID?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columnCount),
                        spacing: 28
                    ) {
                        ForEach(items) { item in
                            card(item)
                                .overlay(alignment: .top) {
                                    SelectionBorder(isSelected: item.id == selectedID)
                                }
                                .id(item.id)
                                .onAppear {
                                    if item.id == items.last?.id { onReachEnd?() }
                                }
                        }
                    }
                    footer
                }
                .frame(maxWidth: CGFloat(maxColumns) * maxCardWidth + CGFloat(maxColumns - 1) * spacing)
                .padding(spacing)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                let fitting = Int((width - spacing) / (minCardWidth + spacing))
                columnCount = min(maxColumns, max(1, fitting))
            }
            .handlesKeys { chord in
                handleKey(chord, proxy: proxy)
            }
            .onChange(of: items.map(\.id)) { _, ids in
                guard let selection = selectedID, !ids.contains(selection) else { return }
                selectedID = nil
            }
        }
    }

    private func handleKey(_ chord: KeyChord, proxy: ScrollViewProxy) -> Bool {
        if chord == KeyChord(key: .escape) {
            if dismissesOnEscape {
                dismiss()
                return true
            }
            guard selectedID != nil else { return false }
            selectedID = nil
            return true
        }

        guard let action = shortcuts.action(for: chord, on: scope) else { return false }
        switch action {
        case .moveLeft: moveSelection(by: -1, proxy: proxy)
        case .moveRight: moveSelection(by: 1, proxy: proxy)
        case .moveDown: moveSelection(by: columnCount, proxy: proxy)
        case .moveUp: moveSelection(by: -columnCount, proxy: proxy)
        case .openSelected:
            guard let selected = items.first(where: { $0.id == selectedID }) else { return false }
            navigate(openValue(selected))
        case .toggleWatchLater, .toggleSaved:
            guard let selected = items.first(where: { $0.id == selectedID }), let onToggle else { return false }
            onToggle(selected)
        default:
            return false
        }
        return true
    }

    private func moveSelection(by offset: Int, proxy: ScrollViewProxy) {
        guard !items.isEmpty else { return }
        guard let current = items.firstIndex(where: { $0.id == selectedID }) else {
            select(items[0].id, proxy: proxy)
            return
        }
        select(items[min(max(current + offset, 0), items.count - 1)].id, proxy: proxy)
    }

    private func select(_ id: Item.ID, proxy: ScrollViewProxy) {
        selectedID = id
        proxy.scrollTo(id)
    }
}

/// An accent outline around the card the grid keys act on. It sits outside the card so it doesn't
/// cover the thumbnail's badges.
private struct SelectionBorder: View {
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: 3)
            .padding(-4)
            .opacity(isSelected ? 1 : 0)
            .allowsHitTesting(false)
    }
}

extension VideoGrid where Header == EmptyView, Footer == EmptyView {
    init(episodes: [VideoEpisode]) {
        self.init(episodes: episodes, header: { EmptyView() }, footer: { EmptyView() })
    }
}

private struct VideoCard: View {
    let episode: VideoEpisode
    let showsChannel: Bool

    @Environment(WatchLaterStore.self) private var watchLaterStore
    @Environment(WatchedStore.self) private var watchedStore

    private var isWatched: Bool {
        watchedStore.isWatched(episodeID: episode.id, duration: episode.duration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: episode) {
                VStack(alignment: .leading, spacing: 8) {
                    thumbnail
                    Text(episode.title)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                if showsChannel {
                    NavigationLink(value: ChannelRoute(slug: episode.channelSlug)) {
                        HStack(spacing: 6) {
                            if let avatar = episode.images.channelAvatar {
                                AsyncImage(url: avatar.url(width: 64)) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Circle().fill(.quaternary)
                                }
                                .frame(width: 20, height: 20)
                                .clipShape(.circle)
                            }
                            Text(episode.channelTitle)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text(episode.publishedAt, format: .dateTime.day().month().year())
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .contextMenu {
            WatchLaterButton(episodeID: episode.id)
        }
    }

    private var thumbnail: some View {
        Rectangle()
            .fill(.quaternary)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: episode.images.thumbnail.url(width: 960)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    EmptyView()
                }
            }
            .overlay {
                if isWatched {
                    Color.black.opacity(0.4)
                }
            }
            .overlay(alignment: .topLeading) {
                if watchLaterStore.isInWatchLater(episode.id) == true {
                    ThumbnailBadge(systemImage: "bookmark.fill")
                }
            }
            .overlay(alignment: .topTrailing) {
                if isWatched {
                    ThumbnailBadge(systemImage: "checkmark")
                }
            }
            .overlay(alignment: .bottom) {
                if let fraction = watchedStore.progressFraction(episodeID: episode.id, duration: episode.duration) {
                    ProgressBar(fraction: fraction)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 3) {
                    if let exclusivity = episode.exclusivity {
                        ExclusivityIcon(exclusivity: exclusivity, size: 13)
                    }
                    Text(Duration.seconds(episode.duration), format: .time(pattern: episode.duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
                .padding(6)
            }
            .clipShape(.rect(cornerRadius: 8))
    }
}

private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * fraction)
                Rectangle()
                    .fill(.black.opacity(0.5))
            }
        }
        .frame(height: 3)
    }
}

/// A small dark circle for the state icons on a thumbnail or a podcast artwork.
struct ThumbnailBadge: View {
    let systemImage: String

    var body: some View {
        SwiftUI.Image(systemName: systemImage)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(.black.opacity(0.7), in: .circle)
            .padding(6)
    }
}