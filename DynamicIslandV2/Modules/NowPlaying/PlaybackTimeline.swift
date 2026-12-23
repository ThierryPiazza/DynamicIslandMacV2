import Combine
import Foundation

/// A media heartbeat often contains the same clock at a later sample time.
/// Only the progress views need to observe corrections to this clock.
@MainActor
final class PlaybackTimeline: ObservableObject {
    @Published private(set) var info = NowPlayingInfo()

    func sync(_ next: NowPlayingInfo, at now: Date = Date()) {
        guard next.contentIdentity != info.contentIdentity ||
                next.duration != info.duration || next.hasPlaybackPosition != info.hasPlaybackPosition ||
                next.isPlaying != info.isPlaying || next.playbackRate != info.playbackRate ||
                abs(next.liveElapsed(at: now) - info.liveElapsed(at: now)) > 0.15 else { return }
        info = next
    }
}
