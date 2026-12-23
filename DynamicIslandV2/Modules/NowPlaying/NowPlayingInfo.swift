import AppKit

struct NowPlayingInfo {
    var title = ""
    var artist = ""
    var album = ""
    var artwork: NSImage?
    var artworkIsAuthoritative = false
    var duration: Double = 0
    var elapsed: Double = 0
    var hasPlaybackPosition = false
    var playbackRate: Double = 1
    var isPlaying = false
    var source = ""
    var sourceBundleID = ""
    var sourceIdentity = ""
    var pageURL = ""
    var artworkURL = ""
    private var zenArtworkData: String?
    var canToggle = false
    var canSkip = false
    var lastFetchDate = Date.distantPast

    var hasContent: Bool { !title.isEmpty }
    var isActivelyPlaying: Bool { isPlaying && hasContent }
    var hasPlaybackTimeline: Bool { duration > 0 && hasPlaybackPosition }
    var contentIdentity: String { "\(sourceIdentity)|\(title)|\(artist)|\(album)" }

    func hasSamePresentation(as other: Self) -> Bool {
        contentIdentity == other.contentIdentity && sourceBundleID == other.sourceBundleID &&
        source == other.source && isPlaying == other.isPlaying &&
        artwork === other.artwork && artworkURL == other.artworkURL &&
        canToggle == other.canToggle && canSkip == other.canSkip
    }

    func liveElapsed(at now: Date = Date()) -> Double {
        let delta = isPlaying ? max(0, now.timeIntervalSince(lastFetchDate)) * playbackRate : 0
        let value = max(0, elapsed + delta)
        return duration > 0 ? min(value, duration) : value
    }
}


extension NowPlayingInfo {
    init(zen track: ZenMediaSnapshot.Track, previous: NowPlayingInfo? = nil) {
        self.init()
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.source = "Zen"
        self.sourceBundleID = "app.zen-browser.zen"
        self.sourceIdentity = "zen|\(track.identity)"
        self.pageURL = track.pageURL
        self.artworkURL = track.artworkURL
        self.duration = track.duration ?? 0
        self.elapsed = track.elapsed ?? 0
        self.hasPlaybackPosition = track.elapsed != nil
        self.playbackRate = track.playbackRate
        self.isPlaying = track.isPlaying
        self.lastFetchDate = Date(timeIntervalSince1970: track.sampledAt)
        // Most updates change only the clock. Reuse the already decoded JPEG.
        if let previous, let encoded = previous.zenArtworkData,
           previous.pageURL == pageURL, previous.artworkURL == artworkURL,
           encoded == track.artworkDataBase64 {
            artwork = previous.artwork
            zenArtworkData = encoded
            artworkIsAuthoritative = true
            return
        }
        let thumbnail = ArtworkFetcher.youtubeThumbnail(for: pageURL)
        // An older extension can still send the previous video's bytes.
        let coverID = ArtworkFetcher.youtubeThumbnailID(artworkURL)
        let mismatched = thumbnail != nil && coverID != nil && coverID != ArtworkFetcher.youtubeVideoID(from: pageURL)
        if !mismatched, let encoded = track.artworkDataBase64, !encoded.isEmpty,
           let data = Data(base64Encoded: encoded), let image = NSImage(data: data) {
            artwork = image.resizedBitmap(maxSide: 320)
            zenArtworkData = encoded
        }
        if artwork == nil, let thumbnail {
            artworkURL = thumbnail.absoluteString
            if let previous, let image = previous.artwork,
               ArtworkFetcher.youtubeThumbnail(for: previous.pageURL) == thumbnail {
                artwork = image
                artworkURL = previous.artworkURL
                zenArtworkData = previous.zenArtworkData
            }
        }
        artworkIsAuthoritative = artwork != nil || thumbnail == nil
    }
}
