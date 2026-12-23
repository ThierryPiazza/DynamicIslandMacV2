import SwiftUI

@main
struct PlaybackChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let now = Date()
        var info = NowPlayingInfo()
        info.title = "Test"
        info.duration = 120
        info.elapsed = 30
        info.isPlaying = true
        info.hasPlaybackPosition = true
        info.lastFetchDate = now
        let timeline = PlaybackTimeline()
        var updates = 0
        let observation = timeline.objectWillChange.sink { updates += 1 }
        defer { observation.cancel() }
        timeline.sync(info, at: now)
        let first = info
        info.elapsed += 2
        info.lastFetchDate = now.addingTimeInterval(2)
        timeline.sync(info, at: info.lastFetchDate)
        precondition(updates == 1 && info.hasSamePresentation(as: first))
        info.elapsed = 60
        timeline.sync(info, at: info.lastFetchDate)
        precondition(updates == 2 && info.hasSamePresentation(as: first))
        info.isPlaying = false
        timeline.sync(info)
        precondition(updates == 3 && !info.hasSamePresentation(as: first))
        info.title = "New track"
        timeline.sync(info)
        precondition(updates == 4)

        // Attach the native layers to a window without ordering it on screen.
        let rect = NSRect(x: 0, y: 0, width: 260, height: 36)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        let view = PlaybackStroke.StrokeView(frame: rect)
        panel.contentView = view
        view.configure(PlaybackStroke(info: info, color: .blue, radius: 11))
        precondition(view.progress.animation(forKey: "playback") == nil && view.progress.strokeEnd == 0.5)
        info.isPlaying = true
        info.playbackRate = 2
        info.lastFetchDate = Date()
        view.configure(PlaybackStroke(info: info, color: .blue, radius: 11))
        let animation = view.progress.animation(forKey: "playback") as! CABasicAnimation
        precondition(abs(animation.duration - 30) < 1 && view.progress.path != nil)
        info.elapsed = 90
        info.lastFetchDate = Date()
        let palette = ArtworkAccent(primary: .pink, secondary: .purple)
        view.configure(PlaybackStroke(info: info, color: .blue, radius: 11, border: palette, animated: true))
        let seek = view.progress.animation(forKey: "playback") as! CABasicAnimation
        precondition(abs(seek.duration - 15) < 1 && view.progress.superlayer !== view.layer)
        info.duration = 0
        view.configure(PlaybackStroke(info: info, color: .blue, radius: 11, border: palette))
        precondition(view.progress.isHidden && view.progress.animation(forKey: "playback") == nil)
        info.duration = 120
        info.elapsed = 120
        view.configure(PlaybackStroke(info: info, color: .blue))
        precondition(!view.progress.isHidden && view.progress.superlayer === view.layer)
        precondition(view.progress.animation(forKey: "playback") == nil && view.progress.strokeEnd == 1)

        let disc = VinylImage.RecordView(frame: rect)
        panel.contentView = disc
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        disc.configure(image: image, active: true)
        precondition(disc.disc.contents != nil && disc.disc.animation(forKey: "spin")?.duration == 12)
        disc.configure(image: image, active: false)
        precondition(disc.disc.animation(forKey: "spin") == nil)
        disc.configure(image: image, active: true)
        panel.contentView = nil
        precondition(disc.disc.animation(forKey: "spin") == nil)
        print("PASS: heartbeat filtering, pause, seek, 2× speed, live, gradient, end and vinyl lifecycle")
    }
}
