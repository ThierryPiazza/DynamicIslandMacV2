import SwiftUI
import Charts

struct SystemStatsView: View {
    @ObservedObject private var monitor = SystemStatsMonitor.shared

    var body: some View {
        let stats = monitor.snapshot
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                trend("CPU", value: stats.cpu, history: stats.history, color: .cyan,
                      caption: "Fino a 2 min · ogni 2 s")
                trend("RAM", value: stats.memory, history: stats.memoryHistory, color: .mint,
                      caption: String(format: "%.1f / %.1f GiB", stats.memoryUsed / 1073741824,
                                      stats.memoryTotal / 1073741824))
            }
            VStack(spacing: 6) {
                HStack {
                    Text("App più attive")
                    Spacer()
                    Text("RAM").frame(width: 64, alignment: .trailing)
                    Text("CPU").frame(width: 50, alignment: .trailing)
                }
                .foregroundStyle(.secondary)
                if stats.topApps.isEmpty {
                    Text("In attesa dei dati delle app…").foregroundStyle(.secondary)
                        .frame(height: 57)
                } else {
                    ForEach(stats.topApps) { app in
                        HStack {
                            Text(app.name).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 2)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(clamping: app.residentBytes), countStyle: .memory))
                                .frame(width: 64, alignment: .trailing)
                            Text(String(format: "%.1f%%", app.cpu * 100))
                                .foregroundStyle(.cyan).frame(width: 50, alignment: .trailing)
                        }
                        .frame(height: 15)
                    }
                }
            }
            .frame(height: 78, alignment: .top)
            .help("Processi principali delle app con interfaccia, ordinati per CPU. 100% equivale a un core. La RAM indica la memoria residente.")
            Divider()
            HStack {
                Label(SystemStatsSnapshot.rate(stats.download), systemImage: "arrow.down")
                Spacer()
                Label(SystemStatsSnapshot.rate(stats.upload), systemImage: "arrow.up")
            }
            HStack {
                Button {
                    NotificationCenter.default.post(name: .openDiskUsage, object: nil)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "internaldrive")
                        Text(stats.diskFree.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) + " liberi" } ?? "Disco")
                        Text("Analizza").foregroundStyle(.cyan)
                        Image(systemName: "arrow.up.forward").font(.caption2).foregroundStyle(.cyan)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Analizza lo spazio su disco")
                Spacer()
                Label(stats.battery == nil ? "Rete elettrica" : SystemStatsSnapshot.percent(stats.battery),
                      systemImage: stats.charging ? "battery.100.bolt" : stats.battery == nil ? "powerplug" : "battery.100")
            }
            Text("Attivo da \(stats.uptimeMinutes / 60) h \(stats.uptimeMinutes % 60) min")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .onAppear { monitor.setDetailsVisible(true) }
        .onDisappear { monitor.setDetailsVisible(false) }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    private func trend(_ title: String, value: Double?, history: [Double], color: Color, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(color)
                Spacer()
                Text(SystemStatsSnapshot.percent(value)).bold()
            }
            Chart(Array(history.enumerated()), id: \.offset) { point in
                AreaMark(x: .value("Campione", point.offset), y: .value(title, point.element * 100))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.32), .clear],
                                                     startPoint: .top, endPoint: .bottom))
                if history.count == 1 {
                    PointMark(x: .value("Campione", point.offset), y: .value(title, point.element * 100))
                        .foregroundStyle(color)
                }
                LineMark(x: .value("Campione", point.offset), y: .value(title, point.element * 100))
                    .foregroundStyle(color)
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: 0...max(1, history.count - 1))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 36)
            Text(caption).font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .padding(8)
        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }
}
