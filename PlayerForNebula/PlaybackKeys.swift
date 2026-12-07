import AVKit
import OSLog
import SwiftUI

private let logger = Logger(subsystem: "dev.bgenc.player-for-nebula", category: "PlaybackKeys")

extension View {
    /// Playback shortcuts while the player is on screen, including Escape leaving the video.
    func playbackKeys(player: AVPlayer, supportsVideoControls: Bool = true) -> some View {
        modifier(PlaybackKeys(player: player, supportsVideoControls: supportsVideoControls))
    }
}

private struct PlaybackKeys: ViewModifier {
    let player: AVPlayer
    let supportsVideoControls: Bool

    @Environment(ShortcutStore.self) private var shortcuts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dismissesOnEscape) private var dismissesOnEscape
    @Environment(KeyRouter.self) private var router
    @State private var keys = PlaybackKeyState()
    @State private var registration: UUID?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard registration == nil else { return }
                registration = router.register { chord in
                    keys.handle(chord, player: player, shortcuts: shortcuts, video: supportsVideoControls) {
                        if let window = MainWindow.current, window.styleMask.contains(.fullScreen) {
                            window.toggleFullScreen(nil)
                        } else if dismissesOnEscape {
                            dismiss()
                        }
                    }
                }
            }
            .onDisappear {
                if let registration { router.unregister(registration) }
                registration = nil
            }
    }
}

/// Holds what repeated presses add up to: seeking by ten presses of a key lands 100 seconds away,
/// even though the player hasn't finished the first seek yet.
@MainActor
private final class PlaybackKeyState {
    private var pendingSeekTarget: Double?
    private var clearSeekTarget: Task<Void, Never>?
    private var lastSubtitle: Subtitle?

    func handle(
        _ chord: KeyChord,
        player: AVPlayer,
        shortcuts: ShortcutStore,
        video: Bool,
        onEscape: () -> Void
    ) -> Bool {
        if chord == KeyChord(key: .escape) {
            onEscape()
            return true
        }
        // Up and down also change the volume, like most video players do.
        if let action = shortcuts.action(for: chord) ?? Self.volumeAlias(for: chord) {
            return perform(action, player: player, video: video)
        }
        return false
    }

    private static func volumeAlias(for chord: KeyChord) -> ShortcutAction? {
        switch chord {
        case KeyChord(key: .arrowUp): .volumeUp
        case KeyChord(key: .arrowDown): .volumeDown
        default: nil
        }
    }

    private func perform(_ action: ShortcutAction, player: AVPlayer, video: Bool) -> Bool {
        switch action {
        case .playPause:
            if player.timeControlStatus == .paused { player.play() } else { player.pause() }
        case .seekForward5: seek(player, by: 5)
        case .seekBack5: seek(player, by: -5)
        case .seekForward10: seek(player, by: 10)
        case .seekBack10: seek(player, by: -10)
        case .volumeUp: changeVolume(of: player, by: 0.05)
        case .volumeDown: changeVolume(of: player, by: -0.05)
        case .mute: player.isMuted.toggle()
        case .frameForward:
            guard video else { return false }
            Task { await stepFrame(player, by: 1) }
        case .frameBack:
            guard video else { return false }
            Task { await stepFrame(player, by: -1) }
        case .toggleSubtitles:
            guard video, let item = player.currentItem else { return false }
            Task { await toggleSubtitles(of: item) }
        case .toggleFullScreen:
            guard video, let window = MainWindow.current else { return false }
            window.toggleFullScreen(nil)
        default:
            return false
        }
        return true
    }

    private func seek(_ player: AVPlayer, by seconds: Double) {
        guard let item = player.currentItem else { return }
        let current = pendingSeekTarget ?? player.currentTime().seconds
        guard current.isFinite else { return }
        var target = max(0, current + seconds)
        let duration = item.duration.seconds
        if duration.isFinite { target = min(target, duration) }
        pendingSeekTarget = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        // After a pause between presses the next one starts from where the player actually is.
        clearSeekTarget?.cancel()
        clearSeekTarget = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.pendingSeekTarget = nil
        }
    }

    private func changeVolume(of player: AVPlayer, by delta: Float) {
        player.isMuted = false
        player.volume = min(1, max(0, player.volume + delta))
    }

    private func stepFrame(_ player: AVPlayer, by frames: Double) async {
        guard let item = player.currentItem else { return }
        player.pause()
        pendingSeekTarget = nil
        var frameRate = 30.0
        if let track = try? await item.asset.loadTracks(withMediaType: .video).first,
           let rate = try? await track.load(.nominalFrameRate), rate > 0 {
            frameRate = Double(rate)
        }
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        let target = max(0, current + frames / frameRate)
        await player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func toggleSubtitles(of item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
        guard let selected = item.currentMediaSelection.selectedMediaOption(in: group) else {
            let subtitle = lastSubtitle.flatMap { remembered in group.options.first { remembered.matches($0) } }
            guard let option = subtitle ?? group.defaultOption ?? group.options.first else { return }
            item.select(option, in: group)
            return
        }
        lastSubtitle = Subtitle(selected)
        guard group.allowsEmptySelection else { return }
        item.select(nil, in: group)
    }

    /// Options can't be reused between assets, so a remembered one is matched back by language and name.
    private struct Subtitle {
        let languageTag: String?
        let name: String

        init(_ option: AVMediaSelectionOption) {
            languageTag = option.extendedLanguageTag
            name = option.displayName
        }

        func matches(_ option: AVMediaSelectionOption) -> Bool {
            option.extendedLanguageTag == languageTag && option.displayName == name
        }
    }
}
