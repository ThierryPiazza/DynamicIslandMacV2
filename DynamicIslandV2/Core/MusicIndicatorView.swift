import SwiftUI

struct CompactSystemIndicator: View {
    let indicator: CompactIndicator
    let mini: Bool
    @State private var id = UUID()
    @ObservedObject private var monitor = SystemStatsMonitor.shared

    var body: some View {
        SystemIndicatorLabel(indicator: indicator, mini: mini, stats: monitor.snapshot)
            .onAppear { monitor.setIndicator(id, visible: true) }
            .onDisappear { monitor.setIndicator(id, visible: false) }
    }
}

struct SystemIndicatorLabel: View {
    let indicator: CompactIndicator
    let mini: Bool
    let stats: SystemStatsSnapshot

    var body: some View {
        let value = indicator == .battery ? stats.battery : indicator == .memory ? stats.memory : stats.cpu
        let symbol = indicator == .battery ? (stats.charging ? "bolt.fill" : "battery.75")
            : indicator == .memory ? "memorychip" : "cpu"
        let layout = mini ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 3))
        layout {
            Image(systemName: symbol).font(.system(size: mini ? 8 : 9))
            Text(SystemStatsSnapshot.percent(value))
        }
        .font(.system(size: mini ? 9 : 10, weight: .semibold).monospacedDigit())
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(indicator.title)
        .accessibilityValue(SystemStatsSnapshot.percent(value))
    }
}

struct RemainingTimeIndicator: View {
    @ObservedObject var timeline: PlaybackTimeline

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let info = timeline.info
            if info.hasPlaybackTimeline {
                let remaining = max(0, info.duration - info.liveElapsed(at: context.date))
                let seconds = Int(min(remaining.rounded(.up), 359999))
                Text(seconds >= 3600
                     ? String(format: "−%dh%02d", seconds / 3600, seconds / 60 % 60)
                     : String(format: "−%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .fixedSize()
            } else {
                Image(systemName: "waveform").help("Tempo rimanente non disponibile")
            }
        }
    }
}
