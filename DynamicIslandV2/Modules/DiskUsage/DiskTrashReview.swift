import SwiftUI

struct DiskTrashReview: View {
    let review: DiskReview
    let confirm: (Set<URL>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var checked: Set<URL> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Spostare nel Cestino?", systemImage: "trash")
                .font(.title2.weight(.semibold))
            Text("Le cartelle verranno spostate con tutto il loro contenuto. Lo spazio si libera solo dopo aver svuotato il Cestino.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if review.entries.contains(where: { $0.target.isApp }) {
                Text("I dati collegati sono facoltativi. Controlla i percorsi prima di selezionarli. Documenti, preferenze e contenitori condivisi sono esclusi dalla ricerca.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(review.entries) { entry in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: entry.target.isApp ? "app.dashed" : entry.target.item.isDirectory ? "folder.fill" : "doc.fill")
                                    .foregroundStyle(.blue)
                                detail(entry.target, title: entry.target.item.name)
                            }
                            if let note = entry.note {
                                Text(note).foregroundStyle(.secondary).font(.caption)
                            }
                            if !entry.extras.isEmpty {
                                Divider()
                                Text("Facoltativi · " + (entry.bundleID ?? "")).font(.caption.weight(.medium))
                                ForEach(entry.extras) { extra in
                                    HStack {
                                        Toggle("Includi " + extra.url.path, isOn: Binding(
                                            get: { checked.contains(extra.url) },
                                            set: { on in
                                                if on { checked.insert(extra.url) } else { checked.remove(extra.url) }
                                            }
                                        ))
                                        .toggleStyle(.checkbox).labelsHidden()
                                        detail(extra, title: extra.url.deletingLastPathComponent().lastPathComponent == "Caches"
                                               ? "Cache locale" : "Registri dell’app")
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .frame(minHeight: 100, maxHeight: review.entries.count > 1 ? 295 : (review.entries.first?.target.isApp == true ? 210 : 100))
            Divider()
            HStack {
                let count = review.entries.count + checked.count
                Text((count == 1 ? "1 elemento" : "\(count) elementi") + " · " + DiskStyle.size(review.bytes(including: checked)))
                    .font(.headline).monospacedDigit()
                Spacer()
                Button("Annulla", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sposta nel Cestino", role: .destructive) { confirm(checked) }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding(22).frame(width: 550)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func detail(_ target: DiskTarget, title: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(target.url.path).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(DiskStyle.size(target.item.bytes)).monospacedDigit().fixedSize()
            Button { NSWorkspace.shared.activateFileViewerSelecting([target.url]) } label: {
                Image(systemName: "magnifyingglass")
            }.buttonStyle(.plain).help("Mostra nel Finder")
        }
    }
}
