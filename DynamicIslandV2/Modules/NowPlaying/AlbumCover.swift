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
                if showsRecord {
                    VinylImage(image: artwork, active: rotates && !reduceMotion)
                        .frame(width: size, height: size)
                        .allowsHitTesting(false)
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6)
                    Circle().strokeBorder(.black.opacity(0.28), lineWidth: size * 0.06).padding(1)
                    Circle().fill(.black)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 0.65))
                        .frame(width: size * 0.16)
                } else {
                    coverImage(artwork)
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

/// Core Animation owns the rotation. Updating metadata must not restart a turn.
struct VinylImage: NSViewRepresentable {
    let image: NSImage
    let active: Bool

    func makeNSView(context: Context) -> RecordView { RecordView(frame: .zero) }
    func updateNSView(_ view: RecordView, context: Context) {
        view.configure(image: image, active: active)
    }

    final class RecordView: NSView {
        let disc = CALayer()
        private var artwork: NSImage?
        private var spinning = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            disc.contentsGravity = .resizeAspectFill
            disc.masksToBounds = true
            layer?.addSublayer(disc)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            disc.bounds = CGRect(origin: .zero, size: bounds.size)
            disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            disc.cornerRadius = min(bounds.width, bounds.height) / 2
            CATransaction.commit()
        }

        func configure(image: NSImage, active: Bool) {
            if artwork !== image {
                artwork = image
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                disc.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                CATransaction.commit()
            }
            spinning = active
            updateRotation()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateRotation()
        }

        private func updateRotation() {
            guard spinning, window != nil else {
                disc.removeAnimation(forKey: "spin")
                return
            }
            guard disc.animation(forKey: "spin") == nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 12
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name: .linear)
            disc.add(spin, forKey: "spin")
        }
    }
}
