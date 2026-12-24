import SwiftUI

struct DownloadLabel: View {
    @ObservedObject private var monitor = DownloadMonitor.shared
    var body: some View {
        Text(monitor.state?.label ?? "")
            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.72)
            .foregroundStyle(.white)
    }
}

struct DownloadIndicator: View {
    @ObservedObject private var monitor = DownloadMonitor.shared
    let radius: CGFloat
    let animated: Bool

    var body: some View {
        if let state = monitor.state {
            DownloadStroke(fraction: state.fraction, radius: radius, animated: animated)
                .clipShape(NotchShape(bottomRadius: radius))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Download")
                .accessibilityValue(state.label)
        }
    }
}

private struct DownloadStroke: NSViewRepresentable, Animatable {
    let fraction: Double?
    var radius: CGFloat
    let animated: Bool

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func makeNSView(context: Context) -> Stroke { Stroke(frame: .zero) }
    func updateNSView(_ view: Stroke, context: Context) { view.update(self) }

    final class Stroke: NSView {
        private let track = CAShapeLayer()
        private let bar = CAShapeLayer()
        private var radius: CGFloat = 0
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for stroke in [track, bar] {
                stroke.fillColor = nil
                stroke.lineCap = .round
                stroke.lineWidth = 2.5
                stroke.strokeColor = NSColor.white.cgColor
                layer?.addSublayer(stroke)
            }
            track.opacity = 0.22
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            track.frame = bounds
            bar.frame = bounds
            track.path = NotchPerimeterShape(bottomRadius: radius, lineWidth: 2.5).path(in: bounds).cgPath
            bar.path = track.path
            CATransaction.commit()
        }

        func update(_ value: DownloadStroke) {
            if radius != value.radius {
                radius = value.radius
                needsLayout = true
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let unknown = value.fraction == nil
            bar.lineDashPattern = unknown && !value.animated ? [4, 6] : nil
            bar.strokeEnd = value.fraction ?? 1
            guard unknown && value.animated else {
                bar.removeAnimation(forKey: "transfer")
                return
            }
            guard bar.animation(forKey: "transfer") == nil else { return }
            // Unknown length: a travelling segment never claims a percentage.
            let start = CAKeyframeAnimation(keyPath: "strokeStart")
            let end = CAKeyframeAnimation(keyPath: "strokeEnd")
            start.values = [0, 0, 0.78, 1]
            end.values = [0, 0.22, 1, 1]
            for part in [start, end] {
                part.keyTimes = [0, 0.18, 0.82, 1]
                part.duration = 1.8
            }
            let group = CAAnimationGroup()
            group.animations = [start, end]
            group.duration = 1.8
            group.repeatCount = .infinity
            bar.add(group, forKey: "transfer")
        }
    }
}
