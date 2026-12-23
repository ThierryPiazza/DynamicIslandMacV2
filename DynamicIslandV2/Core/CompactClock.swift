import SwiftUI

struct CompactClock: View {
    let accent: Color
    let horizontal: Bool
    let mini: Bool
    let animated: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            ClockFace(date: context.date, accent: accent, horizontal: horizontal, mini: mini, animated: animated)
        }
    }
}

struct ClockFace: View {
    let date: Date
    let accent: Color
    let horizontal: Bool
    let mini: Bool
    let animated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 2)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            tile(time.hour ?? 0, color: .white)
            tile(time.minute ?? 0, color: accent)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, style: .time))
    }

    private var flipTransition: AnyTransition {
        guard animated && !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .modifier(active: Flip(angle: 90), identity: Flip(angle: 0))
                .animation(.easeOut(duration: 0.18).delay(0.14)),
            removal: .modifier(active: Flip(angle: -90), identity: Flip(angle: 0))
                .animation(.easeIn(duration: 0.14)))
    }

    private func tile(_ value: Int, color: Color) -> some View {
        ZStack {
            Group {
                if horizontal {
                    Text(verbatim: String(format: "%02d", value))
                        .foregroundStyle(color)
                        .font(.system(size: mini ? 10 : 13, weight: .bold, design: .rounded).monospacedDigit())
                        .frame(width: mini ? 19 : 22, height: mini ? 18 : 22)
                } else {
                    CompactClockDigits(value: value)
                        .fill(color, style: FillStyle(eoFill: true))
                        .frame(width: mini ? 20 : 23, height: mini ? 9 : 10)
                        .padding(.vertical, 0.5)
                }
            }
            .id(value)
            .transition(flipTransition)
        }
        .animation(animated && !reduceMotion ? .linear(duration: 0.32) : nil, value: value)
    }

    private struct Flip: ViewModifier {
        let angle: Double
        func body(content: Content) -> some View {
            content.rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
        }
    }
}

/// Fixed-width numerals for the vertical clock. Each glyph uses a 100 × 90
/// grid, with eight units between digits. Even-odd fill cuts out the counters.
private struct CompactClockDigits: Shape {
    let value: Int

    func path(in rect: CGRect) -> Path {
        var pair = Self.glyphs[value / 10]
        pair.addPath(Self.glyphs[value % 10], transform: .init(translationX: 108, y: 0))
        return pair.applying(.init(scaleX: rect.width / 208, y: rect.height / 90))
    }

    private static let glyphs = (0...9).map(glyph)

    private static func glyph(_ digit: Int) -> Path {
        var p = Path()
        func start(_ x: CGFloat, _ y: CGFloat) { p.move(to: CGPoint(x: x, y: y)) }
        func line(_ x: CGFloat, _ y: CGFloat) { p.addLine(to: CGPoint(x: x, y: y)) }
        func curve(_ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h),
                             cornerSize: CGSize(width: r, height: r), style: .continuous)
        }
        switch digit {
        case 0:
            box(0, 0, 100, 90, 34)
            box(35, 26, 30, 38, 10)
        case 1:
            start(8, 68); line(34, 68); line(34, 27); line(10, 27)
            line(10, 10); curve(32, 10, 38, 0); line(70, 0); line(70, 68)
            line(94, 68); line(94, 90); line(8, 90)
        case 2:
            start(1, 32); curve(1, 0, 50, 0); curve(99, 0, 99, 28)
            curve(99, 49, 65, 56); line(42, 62); curve(37, 63, 36, 67)
            line(99, 67); line(99, 90); line(1, 90); line(1, 78)
            curve(1, 50, 35, 43); line(57, 37); curve(65, 35, 65, 29)
            curve(65, 22, 51, 22); curve(36, 22, 36, 32)
        case 3:
            start(1, 29); curve(1, 0, 49, 0); curve(98, 0, 98, 24)
            curve(98, 39, 81, 43); curve(100, 47, 100, 63)
            curve(100, 90, 49, 90); curve(0, 90, 0, 59); line(35, 59)
            curve(35, 68, 50, 68); curve(65, 68, 65, 60)
            curve(65, 54, 54, 54); line(39, 54); line(39, 35)
            line(53, 35); curve(63, 35, 63, 28); curve(63, 22, 50, 22)
            curve(36, 22, 36, 29)
        case 4:
            start(0, 47); line(42, 0); line(85, 0); line(85, 48)
            line(100, 48); line(100, 70); line(85, 70); line(85, 90)
            line(52, 90); line(52, 70); line(0, 70); p.closeSubpath()
            start(26, 48); line(53, 18); line(53, 48)
        case 5:
            start(6, 0); line(95, 0); line(95, 22); line(35, 22); line(34, 35)
            curve(43, 29, 62, 29); curve(100, 29, 100, 58)
            curve(100, 90, 49, 90); curve(1, 90, 1, 61); line(36, 61)
            curve(36, 69, 50, 69); curve(65, 69, 65, 59)
            curve(65, 49, 50, 49); curve(39, 49, 35, 54); line(2, 54)
        case 6, 9:
            start(98, 27); line(64, 27); curve(62, 20, 51, 20)
            curve(34, 20, 34, 39); curve(43, 32, 63, 32)
            curve(100, 32, 100, 59); curve(100, 90, 51, 90)
            curve(0, 90, 0, 46); curve(0, 0, 51, 0); curve(96, 0, 98, 27)
            p.closeSubpath()
            box(35, 51, 30, 19, 9)
            if digit == 9 { return p.applying(.init(a: -1, b: 0, c: 0, d: -1, tx: 100, ty: 90)) }
        case 7:
            start(2, 0); line(98, 0); line(98, 22); curve(65, 54, 61, 90)
            line(21, 90); curve(26, 55, 59, 25); line(2, 25)
        default: // 8
            start(50, 0); curve(98, 0, 98, 24); curve(98, 38, 81, 43)
            curve(100, 47, 100, 63); curve(100, 90, 50, 90)
            curve(0, 90, 0, 63); curve(0, 47, 19, 43)
            curve(2, 38, 2, 24); curve(2, 0, 50, 0); p.closeSubpath()
            box(36, 18, 28, 16, 8)
            box(34, 54, 32, 17, 8)
        }
        p.closeSubpath()
        return p
    }
}
