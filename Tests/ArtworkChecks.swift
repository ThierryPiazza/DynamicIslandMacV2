import AppKit

private final class ThumbnailFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        precondition(["https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg",
                      "https://i.ytimg.com/vi/zzzzzzzzzzz/hqdefault.jpg"].contains(url.absoluteString),
                     "Zen issued an unrelated request")
        let status = url.path.contains("abcdefghijk") ? 200 : 404
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        // Use pixels, not display-dependent AppKit points, including on Retina.
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 8,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .calibratedRGB,
                                     bytesPerRow: 0, bitsPerPixel: 32)!
        image.bitmapData?.initialize(repeating: 255, count: image.bytesPerRow * image.pixelsHigh)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: image.representation(using: .png, properties: [:])!)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct ArtworkChecks {
    @MainActor static func main() async {
        precondition(ArtworkFetcher.youtubeVideoID(from: "https://www.youtube.com/watch?v=abcdefghijk") == "abcdefghijk")
        precondition(ArtworkFetcher.youtubeVideoID(from: "https://youtu.be/abcdefghijk") == "abcdefghijk")
        precondition(ArtworkFetcher.youtubeVideoID(from: "https://notyoutube.com/watch?v=abcdefghijk") == nil)
        precondition(ArtworkFetcher.youtubeVideoID(from: "https://youtu.be.evil.test/abcdefghijk") == nil)
        precondition(ArtworkFetcher.oEmbedEndpoint(for: "https://open.spotify.com/track/123?si=test")?.host == "open.spotify.com")
        precondition(ArtworkFetcher.oEmbedEndpoint(for: "https://example.test/open.spotify.com/track/123") == nil)
        precondition(ArtworkFetcher.oEmbedEndpoint(for: "https://soundcloud.com/artist/track")?.host == "soundcloud.com")
        precondition(ArtworkFetcher.oEmbedEndpoint(for: "file://soundcloud.com/artist/track") == nil)
        precondition(ArtworkFetcher.youtubeThumbnail(for: "https://www.youtube-nocookie.com/embed/abcdefghijk") != nil)
        precondition(ArtworkFetcher.youtubeThumbnail(for: "https://youtube.com/live/abcdefghijk") != nil)
        precondition(ArtworkFetcher.youtubeThumbnail(for: "file://youtube.com/watch?v=abcdefghijk") == nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ThumbnailFixture.self]
        let fetcher = ArtworkFetcher(configuration: configuration)
        func fetch(_ page: String) async -> NSImage? {
            await withCheckedContinuation { continuation in
                fetcher.fetch(title: "Test", artist: "", bundleID: "app.zen-browser.zen",
                              pageURL: page, artworkURL: "https://fixture.invalid/wrong.jpg") {
                    continuation.resume(returning: $0)
                }
            }
        }
        let image = await fetch("https://www.youtube.com/watch?v=abcdefghijk&list=test")
        let cached = await fetch("https://youtu.be/abcdefghijk")
        let missing = await fetch("https://youtube.com/shorts/zzzzzzzzzzz")
        let unrelated = await fetch("https://fixture.invalid/video")
        precondition(image?.size == NSSize(width: 8, height: 8) && image === cached)
        precondition(missing == nil && unrelated == nil)
        print("PASS: identità dei servizi artwork e rifiuto di host simili.")
    }
}
