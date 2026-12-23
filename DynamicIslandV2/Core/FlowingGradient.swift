import SwiftUI

struct FlowingGradient: View {
    let palette: ArtworkAccent
    let animated: Bool
    @State private var moving = false

    var body: some View {
        GeometryReader { geometry in
            let a = palette.primary, b = palette.secondary
            LinearGradient(colors: [a, b, a, b, a], startPoint: .leading, endPoint: .trailing)
                .frame(width: geometry.size.width * 2)
                .offset(x: moving ? -geometry.size.width : 0)
        }
        .clipped()
        .onChange(of: animated, initial: true) { _, enabled in
            withAnimation(enabled ? .linear(duration: 7).repeatForever(autoreverses: false) : nil) {
                moving = enabled
            }
        }
    }
}
