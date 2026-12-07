import OSLog
import SwiftUI

private let logger = Logger(subsystem: "dev.bgenc.player-for-nebula", category: "Watched")

extension Progress {
    /// Nebula marks long videos completed once they are nearly over, and the position covers the rest.
    func isWatched(duration: Int) -> Bool {
        if completed { return true }
        guard duration > 0 else { return false }
        return Double(value) >= 0.9 * Double(duration)
    }
}

/// How far the user got in each video, shared so every view showing a video agrees on whether it is watched.
@MainActor
@Observable
final class WatchedStore {
    private(set) var progress: [String: Progress] = [:]

    private var requestedIDs: Set<String> = []

    func progress(for episodeID: String) -> Progress? {
        progress[episodeID]
    }

    func isWatched(episodeID: String, duration: Int) -> Bool {
        progress[episodeID]?.isWatched(duration: duration) ?? false
    }

    /// The watched share of a video that was started but not finished, or nil for unwatched and watched ones.
    func progressFraction(episodeID: String, duration: Int) -> Double? {
        guard duration > 0, let progress = progress[episodeID], progress.value > 0,
              !progress.isWatched(duration: duration)
        else { return nil }
        return min(1, Double(progress.value) / Double(duration))
    }

    /// Fetches the position of videos that haven't been fetched yet.
    func loadStates(for episodeIDs: [String], session: NebulaSession) async {
        let missing = episodeIDs.filter { !requestedIDs.contains($0) }
        guard !missing.isEmpty else { return }
        requestedIDs.formUnion(missing)
        // The engagement endpoint paginates its results, so keep each request within one page.
        for start in stride(from: 0, to: missing.count, by: 20) {
            let chunk = Array(missing[start..<min(start + 20, missing.count)])
            do {
                let fetched = try await session.withToken { try await NebulaAPI.playbackStates(episodeIDs: chunk, token: $0) }
                progress.merge(fetched) { current, _ in current }
            } catch {
                requestedIDs.subtract(chunk)
                logger.error("Loading playback progress failed: \(error, privacy: .public)")
            }
        }
    }

    /// Records a position the player knows about already, so a badge shows without fetching the video again.
    func record(seconds: Int, episodeID: String, duration: Int) {
        let seconds = duration > 0 ? min(seconds, duration) : seconds
        let completed = duration > 0 && Double(seconds) >= 0.9 * Double(duration)
        progress[episodeID] = Progress(value: seconds, completed: completed)
        requestedIDs.insert(episodeID)
    }
}
