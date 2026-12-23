import SwiftUI

/// App icons and the placeholder always stay upright.
struct AlbumCover: View {
    let artwork: NSImage?
    let fallbackIcon: NSImage?
    let size: CGFloat
    let vinyl: Bool
    let spinning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var showsRecord: Bool { vinyl && artwork != nil }
    var rotates: Bool { showsRecord && spinning }
    var hasImage: Bool { artwork != nil || fallbackIcon != nil }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: showsRecord ? size / 2 : min(12, size * 0.31), style: showsRecord ? .circular : .continuous)
        ZStack {
            if let artwork {
                coverImage(artwork)
                    .clipShape(shape)
                    .modifier(RecordRotation(active: rotates && !reduceMotion))
                if showsRecord {
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6)
                    Circle().strokeBorder(.black.opacity(0.28), lineWidth: size * 0.06).padding(1)
                    Circle().fill(.black)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 0.65))
                        .frame(width: size * 0.16)
                }
            } else if let fallbackIcon {
                // Keep the icon outside the view subtree that owns the looping animation.
                coverImage(fallbackIcon)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.43, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(width: size, height: size)
        .background(.white.opacity(0.08), in: shape)
        .clipShape(shape)
    }

    private func coverImage(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().scaledToFill().frame(width: size, height: size)
    }
}

struct RecordRotation: ViewModifier {
    let active: Bool
    @State private var rotating = false

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(rotating ? 360 : 0))
            .onChange(of: active, initial: true) { _, play in
                withAnimation(play ? .linear(duration: 12).repeatForever(autoreverses: false) : nil) {
                    rotating = play
                }
            }
    }
}
