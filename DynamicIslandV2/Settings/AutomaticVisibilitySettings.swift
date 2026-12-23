import SwiftUI
import UniformTypeIdentifiers

struct AutomaticVisibilitySettings: View {
    @Binding var rules: AutoHideRules

    var body: some View {
        Section("Modalità automatica") {
            Toggle("Nascondi a schermo intero", isOn: $rules.enabled)
            if rules.enabled {
                Toggle("Giochi", isOn: $rules.games)
                Toggle("Keynote e PowerPoint", isOn: $rules.presentations)
                Text("L’Island resta visibile nei browser e nei lettori video. Le regole per app hanno la precedenza e valgono per tutte le finestre a schermo intero di quell’app.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(rules.overrides.keys.sorted(), id: \.self) { id in
                    HStack {
                        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                        Text(url?.deletingPathExtension().lastPathComponent ?? id).lineLimit(1)
                        Spacer()
                        Picker("Visibilità", selection: Binding(
                            get: { rules.overrides[id] ?? false },
                            set: { rules.overrides[id] = $0 }
                        )) {
                            Text("Mostra").tag(false)
                            Text("Nascondi").tag(true)
                        }
                        .labelsHidden().frame(width: 124)
                        Button { rules.overrides.removeValue(forKey: id) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless).help("Rimuovi regola")
                    }
                }
                Button("Aggiungi app…", action: chooseApp)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.prompt = "Aggiungi"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, rules.overrides[id] == nil else { continue }
            rules.overrides[id] = true
        }
    }
}
