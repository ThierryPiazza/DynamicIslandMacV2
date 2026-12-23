import SwiftUI

enum DiskStyle {
    static let colors: [Color] = [
        Color(red: 0.28, green: 0.51, blue: 0.97), .teal, .orange, .purple,
        .pink, .green, .indigo, .cyan, .yellow, .mint, .red, .brown
    ]

    static func color(_ index: Int) -> Color {
        colors.indices.contains(index) ? colors[index] : .secondary
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func percentage(_ bytes: Int64, of total: Int64) -> String {
        let fraction = total > 0 ? Double(bytes) / Double(total) : 0
        if fraction > 0 && fraction < 0.001 { return "<0,1%" }
        return fraction.formatted(.percent.precision(.fractionLength(0...1)))
    }
}

struct DiskUsageChart: View {
    let location: DiskLocation
    @Binding var focused: DiskSelection?
    let open: (DiskSelection) -> Void
    let back: (() -> Void)?

    private var rings: Int { (location.sectors.map(\.depth).max() ?? 0) + 1 }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: size / 2, y: size / 2)
            let hole = size * 0.204
            let step = (size * 0.49 - hole) / CGFloat(rings)
            let slices = location.sectors
            ZStack {
                Canvas { context, _ in
                    for sector in slices {
                        let inner = hole + step * CGFloat(sector.depth)
                        let active = focused?.path.first == sector.id.first
                        let selected = focused?.path == sector.id
                        let dim = focused != nil && !active
                        let tint: Color = sector.selection.grouped ? .secondary : DiskStyle.color(sector.id[0])
                        let shade = 1 - 0.16 * Double(sector.depth)
                        let arc = ringPath(sector, center: center, inner: inner,
                                           outer: inner + step - (selected ? 1 : 3))
                        context.fill(arc, with: .color(tint.opacity(dim ? 0.32 : shade)))
                        if selected {
                            context.stroke(arc, with: .color(.primary.opacity(0.65)), lineWidth: 1.5)
                        }
                    }
                }
                .contentShape(Circle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let next = hit(point, center: center, hole: hole, step: step)
                        if focused != next { focused = next }
                    case .ended: focused = nil
                    }
                }
                .onTapGesture { point in
                    if let selection = hit(point, center: center, hole: hole, step: step) {
                        focused = nil
                        open(selection)
                    }
                }
                .accessibilityHidden(true)
                Button { back?() } label: {
                    VStack(spacing: 5) {
                        if focused == nil, back != nil {
                            Image(systemName: "arrow.up").foregroundStyle(.secondary)
                        }
                        Text(focused?.name ?? location.item.name)
                            .lineLimit(1).truncationMode(.middle).font(.callout)
                        Text(DiskStyle.size(focused?.bytes ?? location.item.bytes))
                            .font(.system(size: size * 0.053, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Text(focused.map { DiskStyle.percentage($0.bytes, of: location.item.bytes) }
                             ?? (back == nil ? "Analizzati" : "Risali"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: hole * 1.66, height: hole * 1.66)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(back != nil)
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private func hit(_ point: CGPoint, center: CGPoint, hole: CGFloat, step: CGFloat) -> DiskSelection? {
        let x = point.x - center.x, y = point.y - center.y
        let radius = hypot(x, y)
        guard radius >= hole, step > 0 else { return nil }
        let depth = Int((radius - hole) / step)
        let turn = (atan2(y, x) / (2 * .pi) + 1.25).truncatingRemainder(dividingBy: 1)
        return location.sectors.first { $0.depth == depth && $0.start <= turn && turn < $0.end }?.selection
    }

    private func ringPath(_ sector: DiskSector, center: CGPoint, inner: CGFloat, outer: CGFloat) -> Path {
        let span = sector.end - sector.start
        let gap = span >= 1 ? 0.000001 : min(0.0014, span * 0.10)
        let start = Angle.degrees((sector.start + gap) * 360 - 90)
        let end = Angle.degrees((sector.end - gap) * 360 - 90)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}
