import SwiftUI

/// Traccia i tre lati del notch (sinistra → basso → destra), riempita in base al progresso.
struct NotchPerimeterShape: Shape {
    var bottomRadius: CGFloat
    var lineWidth: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Lo stroke è centrato sul tracciato: rientra di metà spessore
        // perché il suo bordo esterno coincida con la sagoma dell'island.
        let inset = lineWidth / 2
        let minX = rect.minX + inset
        let maxX = rect.maxX - inset

        let topY = rect.minY + inset
        let bottomY = rect.maxY - inset

        let outerRadius = max(0, min(bottomRadius, rect.height / 2, rect.width / 2))
        let r = max(0, outerRadius - inset)

        var p = Path()

        p.move(to: CGPoint(x: minX, y: topY))

        p.addLine(to: CGPoint(x: minX, y: bottomY - r))

        p.addArc(
            tangent1End: CGPoint(x: minX, y: bottomY),
            tangent2End: CGPoint(x: minX + r, y: bottomY),
            radius: r
        )

        p.addLine(to: CGPoint(x: maxX - r, y: bottomY))

        p.addArc(
            tangent1End: CGPoint(x: maxX, y: bottomY),
            tangent2End: CGPoint(x: maxX, y: bottomY - r),
            radius: r
        )

        p.addLine(to: CGPoint(x: maxX, y: topY))

        return p
    }
}

/// A nil radius selects the straight bar in the expanded player.
struct PlaybackStroke: NSViewRepresentable, Animatable {
    let info: NowPlayingInfo
    let color: Color
    var radius: CGFloat?
    var border: ArtworkAccent?
    var animated = false

    var animatableData: CGFloat {
        get { radius ?? 0 }
        set { if radius != nil { radius = newValue } }
    }

    func makeNSView(context: Context) -> StrokeView { StrokeView(frame: .zero) }
    func updateNSView(_ view: StrokeView, context: Context) { view.configure(self) }

    final class StrokeView: NSView {
        let progress = CAShapeLayer()
        private let track = CAShapeLayer()
        private let gradient = CAGradientLayer()
        private let gradientContainer = CALayer()
        private let maskLayers = CALayer()
        private var config: PlaybackStroke?
        private var previousSize = CGSize.zero

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for stroke in [track, progress] {
                stroke.fillColor = nil
                stroke.lineCap = .round
                stroke.lineJoin = .round
            }
            gradientContainer.addSublayer(gradient)
            gradientContainer.mask = maskLayers
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(realign),
                name: NSWorkspace.didWakeNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }
        deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            realign()
        }

        @objc private func realign() {
            guard let config else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncClock(config.info)
            updateGradient()
            CATransaction.commit()
        }

        func configure(_ value: PlaybackStroke) {
            let old = config
            config = value
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }

            let perimeter = value.radius != nil
            let white = NSColor.white
            let tint = value.border == nil ? NSColor(value.color) : white
            let parent = value.border == nil ? layer : maskLayers
            if progress.superlayer !== parent {
                gradientContainer.removeFromSuperlayer()
                if value.border != nil { layer?.addSublayer(gradientContainer) }
                parent?.addSublayer(track)
                parent?.addSublayer(progress)
            }
            if let palette = value.border {
                let a = NSColor(palette.primary).cgColor, b = NSColor(palette.secondary).cgColor
                gradient.colors = [a, b, a, b, a]
            }
            track.isHidden = perimeter && value.border == nil
            track.lineWidth = perimeter ? 1.4 : 4
            track.strokeColor = white.withAlphaComponent(perimeter ? (value.info.duration > 0 ? 0.45 : 1) : 0.14).cgColor
            progress.lineWidth = perimeter ? 2.5 : 4
            progress.strokeColor = tint.cgColor
            progress.shadowColor = tint.cgColor
            progress.shadowOffset = .zero
            progress.shadowRadius = 3
            progress.shadowOpacity = perimeter ? 0.65 : 0
            if old == nil || old?.radius != value.radius || previousSize != bounds.size {
                updatePath()
            }
            if old?.animated != value.animated || (old?.border == nil) != (value.border == nil) {
                updateGradient()
            }
            let info = value.info
            if old?.info.lastFetchDate != info.lastFetchDate || old?.info.elapsed != info.elapsed ||
                old?.info.duration != info.duration || old?.info.playbackRate != info.playbackRate ||
                old?.info.isPlaying != info.isPlaying || old?.info.contentIdentity != info.contentIdentity {
                syncClock(info)
            }
        }

        override func layout() {
            super.layout()
            guard bounds.size != previousSize else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            updatePath()
            CATransaction.commit()
        }

        private func updatePath() {
            guard let config else { return }
            previousSize = bounds.size
            gradientContainer.frame = bounds
            maskLayers.frame = bounds
            progress.frame = bounds
            track.frame = bounds
            gradient.bounds = CGRect(x: 0, y: 0, width: bounds.width * 2, height: bounds.height)
            gradient.position = CGPoint(x: bounds.width, y: bounds.midY)
            let path: CGPath
            if let radius = config.radius {
                path = NotchPerimeterShape(bottomRadius: radius, lineWidth: 2.5).path(in: bounds).cgPath
            } else {
                let line = CGMutablePath()
                line.move(to: CGPoint(x: 2, y: bounds.midY))
                line.addLine(to: CGPoint(x: max(2, bounds.width - 2), y: bounds.midY))
                path = line
            }
            progress.path = path
            track.path = path
            updateGradient()
        }

        private func updateGradient() {
            gradient.removeAnimation(forKey: "flow")
            guard config?.border != nil, config?.animated == true, window != nil, bounds.width > 0 else { return }
            let flow = CABasicAnimation(keyPath: "transform.translation.x")
            flow.fromValue = 0
            flow.toValue = -bounds.width
            flow.duration = 7
            flow.repeatCount = .infinity
            flow.timingFunction = CAMediaTimingFunction(name: .linear)
            gradient.add(flow, forKey: "flow")
        }

        private func syncClock(_ info: NowPlayingInfo) {
            progress.removeAnimation(forKey: "playback")
            progress.isHidden = info.duration <= 0
            guard info.duration > 0 else { return }
            let elapsed = info.liveElapsed()
            let fraction = elapsed / info.duration
            progress.strokeEnd = fraction
            guard window != nil, info.isPlaying, info.playbackRate > 0 else { return }
            let remaining = (info.duration - elapsed) / info.playbackRate
            guard remaining.isFinite, remaining > 0 else { return }
            // Persist the final state when Core Animation removes the animation.
            progress.strokeEnd = 1
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = fraction
            animation.toValue = 1
            animation.duration = remaining
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            progress.add(animation, forKey: "playback")
        }
    }
}
