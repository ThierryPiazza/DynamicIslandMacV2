import SwiftUI

struct AwakeView: View {
    @ObservedObject private var controller = AwakeController.shared
    @AppStorage("awake.timed") private var timed = true
    @AppStorage("awake.minutes") private var minutes = 60
    @AppStorage("awake.displayOn") private var displayOn = true
    let accent: Color

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("Mac sveglio", systemImage: "cup.and.saucer.fill")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(controller.session == nil ? "Inattivo" : "Attivo")
                    .foregroundStyle(controller.session == nil ? Color.secondary : .green)
            }
            if let session = controller.session {
                VStack(spacing: 7) {
                    if let deadline = session.deadline {
                        Text(timerInterval: session.started...deadline, countsDown: true, showsHours: true)
                            .monospacedDigit().font(.system(size: 28, weight: .medium, design: .rounded))
                            .multilineTextAlignment(.center)
                    } else {
                        Label("Fino allo stop", systemImage: "infinity")
                            .font(.system(size: 19, weight: .medium))
                    }
                    Text(session.displayOn ? "Lo schermo resta acceso" : "Lo schermo può spegnersi")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 85)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 8) {
                    if !session.displayOn {
                        Button("Spegni schermo ora") { controller.sleepDisplay() }
                            .buttonStyle(.bordered)
                    }
                    Button("Stop") { controller.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            } else {
                Picker("Durata", selection: $timed) {
                    Text("Timer").tag(true)
                    Text("Fino allo stop").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
                if timed {
                    HStack(spacing: 6) {
                        ForEach([15, 30, 60, 120], id: \.self) { value in
                            Button(value < 60 ? "\(value)m" : "\(value / 60)h") { minutes = value }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(minutes == value ? accent.opacity(0.35) : .white.opacity(0.09), in: Capsule())
                        }
                        Spacer(minLength: 2)
                        Stepper("\(minutes) min", value: $minutes, in: 1...1440)
                            .fixedSize().monospacedDigit()
                    }
                }
                Toggle("Mantieni lo schermo acceso", isOn: $displayOn)
                    .toggleStyle(.switch).frame(maxWidth: .infinity, alignment: .leading)
                Text(displayOn ? "Il Mac e lo schermo rimangono attivi." : "Il Mac resta attivo. Puoi spegnere lo schermo dopo l’avvio.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button {
                    controller.start(seconds: timed ? Double(minutes) * 60 : nil, displayOn: displayOn)
                } label: {
                    Text("Avvia").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(accent)
            }
            if let error = controller.error { Text(error).foregroundStyle(.orange).font(.caption) }
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(.horizontal, 16)
        .foregroundStyle(.white)
    }
}
