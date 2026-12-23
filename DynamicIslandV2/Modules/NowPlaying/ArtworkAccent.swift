import SwiftUI

struct ArtworkAccent {
    let primary: Color
    let secondary: Color

    /// Quantize a small sRGB thumbnail. Ignore transparent pixels and prefer
    /// saturated colors over the black borders common on video thumbnails.
    static func palette(in image: CGImage) -> ArtworkAccent? {
        let side = 24
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var bins = [Int: (count: Int, red: Int, green: Int, blue: Int)]()
        for i in stride(from: 0, to: side * side * 4, by: 4) where data[i + 3] > 200 {
            let r = Int(data[i]), g = Int(data[i + 1]), b = Int(data[i + 2])
            guard max(r, g, b) - min(r, g, b) > 22 else { continue }
            let key = (r >> 5) * 64 + (g >> 5) * 8 + (b >> 5)
            let bin = bins[key] ?? (0, 0, 0, 0)
            bins[key] = (bin.count + 1, bin.red + r, bin.green + g, bin.blue + b)
        }
        // Pick a visibly different second hue, favoring frequent colors.
        let swatches = bins.keys.sorted().compactMap { key -> (count: Int, rgb: SIMD3<Double>)? in
            guard let bin = bins[key] else { return nil }
            let rgb = SIMD3(Double(bin.red), Double(bin.green), Double(bin.blue)) / Double(bin.count)
            let scale = max(0.9 / rgb.max(), 1.0 / 255)
            return (bin.count, rgb * scale)
        }
        guard let best = swatches.max(by: { $0.count < $1.count }) else { return nil }
        func score(_ swatch: (count: Int, rgb: SIMD3<Double>)) -> Double {
            let delta = swatch.rgb - best.rgb
            return (delta * delta).sum() * sqrt(Double(swatch.count))
        }
        let second = swatches.max { score($0) < score($1) }
        let other = second.flatMap { score($0) > 0.12 ? $0.rgb : nil }
            ?? (best.rgb * 0.45 + SIMD3<Double>(repeating: 0.55))
        return ArtworkAccent(primary: Color(red: best.rgb.x, green: best.rgb.y, blue: best.rgb.z),
                             secondary: Color(red: other.x, green: other.y, blue: other.z))
    }
}
