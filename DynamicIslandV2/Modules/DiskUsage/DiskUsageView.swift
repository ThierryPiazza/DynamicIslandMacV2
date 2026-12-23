import SwiftUI

struct DiskUsageView: View {
    @StateObject private var model = DiskUsageModel()
    @State private var volumes: [DiskVolume] = []
    @State private var focused: DiskSelection?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "chart.pie.fill")
                    .font(.title2).foregroundStyle(.blue)
                Text("Spazio su disco").font(.title2.weight(.semibold))
                Spacer()
                if model.progress == nil {
                    if let root = model.rootURL {
                        Button { model.scan(root) } label: {
                            Label("Aggiorna", systemImage: "arrow.clockwise")
                        }
                        .help("Ripeti l’analisi dalla cartella iniziale")
                        Button("Dischi") { model.reset() }
                    }
                    Button(action: chooseFolder) {
                        Label("Scegli cartella…", systemImage: "folder")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            Divider()
            Group {
                if let progress = model.progress {
                    scanning(progress)
                } else if let error = model.error {
                    ContentUnavailableView("Analisi non riuscita", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                } else if let location = model.stack.last {
                    results(location)
                } else {
                    start
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: model.stack.count)
            Divider()
            footer
        }
        .frame(minWidth: 760, idealWidth: 920, minHeight: 500, idealHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: model.stack.count) { _, _ in focused = nil }
        .disabled(model.busy != nil)
        .overlay {
            if let busy = model.busy {
                ProgressView(busy)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(item: $model.review) { review in
            DiskTrashReview(review: review) { model.confirmTrash(review.id, including: $0) }
        }
        .alert("Verifica gli elementi", isPresented: Binding(
            get: { model.warning != nil }, set: { if !$0 { model.warning = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.warning ?? "")
        }
        .onDisappear { model.reset() }
    }

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Dischi locali").font(.headline)
                    Spacer()
                    Button { volumes = DiskVolume.localVolumes() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain).help("Aggiorna elenco dei dischi")
                }
                ForEach(volumes) { volume in
                    volumeRow(volume)
                }
                Text("Cartelle rapide").font(.headline).padding(.top, 10)
                HStack(spacing: 12) {
                    let home = FileManager.default.homeDirectoryForCurrentUser
                    quickFolder("Inizio", icon: "house", url: home)
                    quickFolder("Download", icon: "arrow.down.circle", url: home.appendingPathComponent("Downloads"))
                    quickFolder("Documenti", icon: "doc", url: home.appendingPathComponent("Documents"))
                    quickFolder("Applicazioni", icon: "square.grid.2x2", url: model.cleanup.applications)
                }
                Text("Scegli un disco o una cartella per esplorare lo spazio occupato. La scansione può richiedere l’accesso ad alcune cartelle.")
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 6)
            }
            .frame(maxWidth: 760)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .onAppear { volumes = DiskVolume.localVolumes() }
    }

    private func volumeRow(_ volume: DiskVolume) -> some View {
        let used = max(0, volume.capacity - volume.available)
        let ratio = Double(used) / Double(volume.capacity)
        return HStack(spacing: 24) {
            ZStack {
                Circle().stroke(.secondary.opacity(0.13), lineWidth: 11)
                Circle().trim(from: 0, to: ratio)
                    .stroke(AngularGradient(colors: [.blue, .indigo, .purple, .blue], center: .center),
                            style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(ratio.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 6) {
                Text(volume.name).font(.title2.weight(.medium)).lineLimit(1)
                Text("\(DiskStyle.size(used)) occupati su \(DiskStyle.size(volume.capacity))")
                Text("\(DiskStyle.size(volume.available)) liberi").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Analizza") { model.scan(volume.url) }
                .controlSize(.large)
        }
        .padding(26)
        .background(LinearGradient(colors: [.blue.opacity(0.10), .indigo.opacity(0.045)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.blue.opacity(0.14)))
    }

    private func quickFolder(_ name: String, icon: String, url: URL) -> some View {
        Button { model.scan(url) } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(.blue)
                Text(name)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(15)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func scanning(_ state: DiskScanProgress) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Analisi in corso").font(.title2.weight(.semibold))
            Text("\(state.files.formatted()) file  ·  \(DiskStyle.size(state.bytes))")
                .font(.headline).monospacedDigit()
            Text(state.folder).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                .frame(maxWidth: 400, minHeight: 18)
            Button("Annulla") { model.reset() }
        }
    }

    private func results(_ location: DiskLocation) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { model.goBack(to: model.stack.count - 2) } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(model.stack.count < 2)
                .help("Risali di un livello")
                Menu {
                    ForEach(Array(model.stack.enumerated().reversed()), id: \.offset) { index, entry in
                        Button(entry.item.name) { model.goBack(to: index) }
                    }
                } label: {
                    Label(location.item.name, systemImage: "folder.fill").lineLimit(1)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 230)
                Text(location.url.path).lineLimit(1).truncationMode(.middle)
                    .font(.caption).foregroundStyle(.secondary).help(location.url.path)
                Spacer(minLength: 0)
                Button { reveal(location.url) } label: {
                    Image(systemName: "arrow.up.forward.square")
                }.help("Mostra nel Finder")
            }
            .padding(.horizontal, 20).padding(.vertical, 11)
            Divider()
            if location.item.items.isEmpty {
                ContentUnavailableView("Nessun file con spazio allocato", systemImage: "folder",
                                       description: Text("Prova un’altra cartella o verifica i permessi di lettura."))
            } else {
                HStack(spacing: 0) {
                    VStack(spacing: 10) {
                        DiskUsageChart(location: location, focused: $focused, open: model.open,
                                       back: model.stack.count > 1 ? { model.goBack(to: model.stack.count - 2) } : nil)
                        Text(focused?.name ?? "Seleziona un settore per esplorarlo. Ogni anello mostra un livello.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .lineLimit(2).truncationMode(.middle).frame(height: 32)
                    }
                    .padding(20)
                    Divider()
                    fileList(location)
                        .frame(minWidth: 310, idealWidth: 360, maxWidth: 420)
                        .background(.background)
                }
            }
        }
    }

    private func fileList(_ location: DiskLocation) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(location.item.items.count.formatted()) elementi")
                Spacer()
                Text(DiskStyle.size(location.item.bytes)).monospacedDigit()
            }
            .font(.headline).padding(.horizontal, 18).padding(.vertical, 13)
            Divider()
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(location.item.items.indices, id: \.self) { index in
                        row(location, index: index)
                    }
                }.padding(8)
            }
            .id(model.stack.count)
        }
    }

    private func row(_ location: DiskLocation, index: Int) -> some View {
        let item = location.item.items[index]
        let selection = location.row(index)
        let highlighted = focused?.path.first == index
        let color = DiskStyle.color(index)
        let target = DiskTarget(location: location, index: index)
        let allowed = model.cleanup.allows(target)
        let selected = model.selected.contains(index)
        return HStack(spacing: 7) {
            if allowed {
                Toggle("Seleziona " + item.name, isOn: Binding(
                    get: { selected }, set: { _ in model.toggle(index) }
                ))
                .toggleStyle(.checkbox).labelsHidden()
            } else {
                Image(systemName: "lock").foregroundStyle(.secondary).frame(width: 14)
                    .help("Percorso protetto o analisi incompleta")
            }
            Button { model.open(selection) } label: {
                HStack(spacing: 10) {
                    Image(systemName: target.isApp ? "app.dashed" : item.isDirectory ? "folder.fill" : "doc.fill")
                        .foregroundStyle(color).frame(width: 18)
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(DiskStyle.size(item.bytes)).fontWeight(.medium)
                        Text(DiskStyle.percentage(item.bytes, of: location.item.bytes))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    Image(systemName: item.isDirectory ? "chevron.right" : "arrow.up.forward")
                        .font(.caption2).foregroundStyle(.secondary).frame(width: 10)
                }
                .contentShape(Rectangle())
            }
            .help(item.isDirectory ? item.name : "Mostra \(item.name) nel Finder")
            Button { reveal(target.url) } label: {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            }
            .help("Mostra nel Finder")
            if allowed && model.selected.isEmpty {
                Button { model.prepareTrash([target]) } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                .help("Rivedi prima di spostare nel Cestino")
                .accessibilityLabel("Sposta nel Cestino " + item.name)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(color.opacity(selected ? 0.2 : highlighted ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 8))
        .onHover { over in
            if over { focused = selection }
            else if focused == selection { focused = nil }
        }
    }

    @ViewBuilder private var footer: some View {
        if !model.selected.isEmpty {
            let targets = model.selection
            HStack {
                Text("Selezionati: \(targets.count) · \(DiskStyle.size(targets.reduce(0) { $0 + $1.item.bytes }))")
                    .font(.headline).monospacedDigit()
                Spacer()
                Button("Deseleziona") { model.clearSelection() }
                Button { model.prepareTrash(targets) } label: {
                    Label("Rivedi e sposta…", systemImage: "trash")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        } else {
            scanSummary
        }
    }

    private var scanSummary: some View {
        HStack {
            if model.moved > 0 {
                Label("Spostati nel Cestino: \(model.moved)", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            } else {
                Label("Scansione locale", systemImage: "internaldrive")
            }
            if model.stack.last != nil {
                Text("·  \(model.totals.files.formatted()) file esaminati")
                if model.totals.unreadable > 0 {
                    Label("\(model.totals.unreadable.formatted()) elementi non leggibili", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            Text("Spazio allocato stimato")
            Image(systemName: "info.circle")
                .help("I file collegati più volte vengono contati una volta. Permessi, cloni APFS, snapshot e dati di sistema possono far differire la stima dallo spazio usato dal volume.")
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 20).padding(.vertical, 11)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Analizza"
        if panel.runModal() == .OK, let url = panel.url { model.scan(url) }
    }

    private func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
