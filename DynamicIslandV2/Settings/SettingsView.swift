import AppKit
import SwiftUI

struct SettingsView: View {
  @ObservedObject private var settings = ModuleSettings.shared
  @ObservedObject private var media = SystemMediaProvider.shared


  @State private var selection: SettingsPage = .appearance

  private enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance = "Aspetto"
    case behavior = "Comportamento"
    case content = "Contenuti"
    case modules = "Schede e moduli"
    case screen = "Schermo"
    case files = "File e Shelf"
    case system = "Generali"
    var id: String { rawValue }
    var icon: String {
      switch self {
      case .appearance: "paintpalette"
      case .behavior: "cursorarrow.motionlines"
      case .content: "rectangle.topthird.inset.filled"
      case .modules: "square.grid.2x2"
      case .screen: "display"
      case .files: "folder"
      case .system: "gearshape"
      }
    }
    var subtitle: String {
      switch self {
      case .appearance: "Colori e dettagli, con anteprima immediata."
      case .behavior: "Scegli come aprire e animare l’Island."
      case .content: "Decidi cosa vedere quando l’Island è chiusa."
      case .modules: "Organizza le schede e le sorgenti multimediali."
      case .screen: "Scegli il display su cui mostrare l’Island."
      case .files: "Gestisci la Shelf e la destinazione dei file."
      case .system: "Avvio dell’app, scorciatoie e aggiornamenti."
      }
    }
  }

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Dynamic Island").font(.headline).padding(.horizontal, 12).padding(.vertical, 16)
        ForEach(SettingsPage.allCases) { page in
          Button {
            selection = page
          } label: {
            Label(page.rawValue, systemImage: page.icon)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 12).padding(.vertical, 10)
              .background(
                selection == page ? Color.accentColor.opacity(0.15) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selection == page ? .isSelected : [])
        }
        Spacer()
      }
      .padding(12).frame(width: 200)
      .background(.quaternary.opacity(0.35))
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 6) {
          Text(selection.rawValue).font(.title2.weight(.semibold))
          Text(selection.subtitle).font(.callout).foregroundStyle(.secondary)
        }.padding(24)
        Form {
          switch selection {
          case .appearance: AppearanceSettingsView(settings: settings, section: 0)
          case .behavior:
            AppearanceSettingsView(settings: settings, section: 1)
            AutomaticVisibilitySettings(rules: $settings.autoHide)
          case .content: AppearanceSettingsView(settings: settings, section: 2)
          default: EmptyView()
          }

          // ── Schermo ──────────────────────────────────────────────────────
          if selection == .screen {
            DisplaySettingsSection(settings: settings)
          }

          // ── Vista ────────────────────────────────────────────────────────
          if selection == .content {
            Section("Vista") {
              Toggle("Mostra barra tab quando aperto", isOn: $settings.showTabBar)
              Toggle("Attività nel notch compatto", isOn: $settings.compactActivitiesEnabled)

              Picker("Tab di default", selection: $settings.defaultTabIndex) {
                Text("Ultimo usato").tag(-1)
                ForEach(settings.visibleTabs, id: \.rawValue) { tab in
                  Text(tab.title).tag(tab.rawValue)
                }
              }
            }
          }

          if selection == .modules {
            Section("Ordine e visibilità delle schede") {
              ForEach(settings.orderedTabs, id: \.rawValue) { tab in
                HStack {
                  Toggle(
                    tab.title,
                    isOn: Binding(
                      get: { settings.visibleTabs.contains(tab) },
                      set: { settings.setTab(tab, visible: $0) }
                    )
                  )
                  .disabled(settings.visibleTabs.count == 1 && settings.visibleTabs.contains(tab))
                  Button {
                    settings.moveTab(tab, offset: -1)
                  } label: {
                    Image(systemName: "arrow.up")
                  }
                  .disabled(settings.orderedTabs.first == tab).help("Sposta prima")
                  Button {
                    settings.moveTab(tab, offset: 1)
                  } label: {
                    Image(systemName: "arrow.down")
                  }
                  .disabled(settings.orderedTabs.last == tab).help("Sposta dopo")
                }
              }
              Text(
                "I gesti seguono questo ordine e saltano le schede nascoste. Mantieni almeno una scheda visibile."
              )
              .font(.system(size: 11)).foregroundStyle(.secondary)
            }
          }

          // ── Moduli ───────────────────────────────────────────────────────
          if selection == .modules {
            Section("Stats") {
              Toggle("Mostra Stats nella barra dei menu", isOn: $settings.statsMenuBarEnabled)
              Text("CPU, RAM e rete. La scheda Stats resta disponibile anche quando questi indicatori sono nascosti.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Section("Moduli") {
              Toggle("Now Playing", isOn: $settings.nowPlayingEnabled)
              Toggle("Lettura generica della riproduzione", isOn: $settings.systemMediaEnabled)
                .disabled(!settings.nowPlayingEnabled)
              Text(media.status).font(.system(size: 11)).foregroundStyle(.secondary)
              Toggle("Rilevamento browser alternativo", isOn: $settings.browserObserverEnabled)

            }
          }

          // ── FileHub ──────────────────────────────────────────────────────
          if selection == .files {
            DownloadSettings()
            Section("File e Shelf") {
              Toggle(
                "Ricorda i file della Shelf al riavvio", isOn: $settings.shelfPersistenceEnabled)
              HStack(spacing: 8) {
                Text(settings.outputDirectory.path)
                  .font(.system(size: 11))
                  .foregroundColor(.secondary)
                  .lineLimit(1)
                  .truncationMode(.middle)
                  .frame(maxWidth: .infinity, alignment: .leading)

                Button("Cambia…") {
                  let panel = NSOpenPanel()
                  panel.canChooseFiles = false
                  panel.canChooseDirectories = true
                  panel.allowsMultipleSelection = false
                  panel.prompt = "Scegli"
                  panel.message = "Scegli la cartella dove salvare i file convertiti"
                  if panel.runModal() == .OK, let url = panel.url {
                    settings.outputDirectory = url
                  }
                }
                .fixedSize()
              }
              Button("Ripristina Desktop") {
                settings.outputDirectory = FileManager.default
                  .homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
              }
              .foregroundColor(.secondary)
              .font(.system(size: 11))
            }
          }

          // ── Sistema ──────────────────────────────────────────────────────
          if selection == .system {
            AppUpdateSettings()
            Section("Sistema") {
              Toggle("Avvia al login", isOn: $settings.launchAtLogin)
              Toggle("Inverti scorrimento del mouse", isOn: $settings.invertMouseScroll)
              Text("Inverte la rotellina a scatti in tutte le app. Trackpad e scorrimento continuo restano invariati.")
                .font(.caption).foregroundStyle(.secondary)
              if settings.invertMouseScroll { MouseScrollStatusView() }
            }
            Section("Scorciatoie globali") {
              Toggle(isOn: $settings.expansionHotkeyEnabled) {
                LabeledContent("Espandi o richiudi", value: "⌃⌥Spazio")
              }
              if settings.unavailableHotkeys.contains(.expansion) {
                Text("⌃⌥Spazio non è disponibile. Controlla le scorciatoie delle altre app.")
                  .font(.caption).foregroundStyle(.orange)
              }
              Toggle(isOn: $settings.visibilityHotkeyEnabled) {
                LabeledContent("Nascondi o ripristina", value: "⌃⌘Spazio")
              }
              if settings.unavailableHotkeys.contains(.visibility) {
                Text("⌃⌘Spazio non è disponibile. Controlla se macOS lo usa per Emoji e simboli.")
                  .font(.caption).foregroundStyle(.orange)
              } else if settings.visibilityHotkeyEnabled {
                Text("Quando l’Island è nascosta, puoi cliccare e trascinare gli elementi sottostanti. Premi di nuovo ⌃⌘Spazio per ripristinarla.")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
        .formStyle(.grouped)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(width: 760, height: 660)
  }

}


private struct MouseScrollStatusView: View {
  @ObservedObject private var controller = MouseScrollController.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      switch controller.status {
      case .off:
        ProgressView("Attivazione…").controlSize(.small)
      case .needsAccess:
        Label("Scorrimento invariato. Manca il permesso di Accessibilità.", systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
        Text("Autorizza la copia in esecuzione. Se non è in elenco, premi + e seleziona l’app mostrata nel Finder.")
        HStack {
          Button("Apri Accessibilità…") { controller.requestAccess() }
          Button("Mostra app nel Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
          }
          Button("Riprova") { controller.retry() }
        }
        .controlSize(.small)
      case .unavailable:
        Label("Accessibilità concessa, ma il filtro di scorrimento non è attivo.", systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
        Button("Riprova") { controller.retry() }.controlSize(.small)
      case .waitingForWheel:
        Label("Filtro attivo. Gira la rotellina per verificarlo.", systemImage: "computermouse")
      case .gestureOnly:
        Label("Filtro attivo. Finora nessuno scatto della rotellina. Lo scorrimento continuo resta invariato.", systemImage: "hand.draw")
      case .inverted:
        Label("Rotellina rilevata e direzione invertita.", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green)
      }
    }
    .font(.caption)
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct DisplaySettingsSection: View {
  @ObservedObject var settings: ModuleSettings
  @State private var screens = NSScreen.screens

  var body: some View {
    let automatic = NotchGeometry.preferredScreen(in: screens, preferredID: 0)
    let disconnected = settings.preferredDisplayID != 0
      && !screens.contains { $0.islandDisplayID == settings.preferredDisplayID }

    Section("Schermo") {
      Picker("Mostra l’Island su", selection: $settings.preferredDisplayID) {
        Text("Automatico").tag(0)
        ForEach(screens, id: \.islandDisplayID) { screen in
          if let id = screen.islandDisplayID {
            Text("\(screen.localizedName) · \(Int(screen.frame.width)) pt").tag(id)
          }
        }
        if disconnected {
          Text("Display scollegato").tag(settings.preferredDisplayID)
        }
      }
      if let automatic, settings.preferredDisplayID == 0 || disconnected {
        LabeledContent("Schermo in uso", value: automatic.localizedName)
      }
      Text(disconnected
           ? "L’Island usa temporaneamente lo schermo più largo. Tornerà sul display scelto quando lo ricolleghi."
           : "Automatico sceglie il desktop più largo in punti macOS. A parità di larghezza ha la precedenza lo schermo principale.")
        .font(.caption).foregroundStyle(.secondary)
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
      screens = NSScreen.screens
    }
  }
}

private struct DownloadSettings: View {
  @ObservedObject private var monitor = DownloadMonitor.shared

  var body: some View {
    Section("Download") {
      Toggle("Mostra l’avanzamento sull’Island", isOn: $monitor.enabled)
      Text("La barra bianca sostituisce quella musicale per i trasferimenti nella cartella Download. Se il totale è sconosciuto, il segmento indica l’attività.")
        .font(.caption).foregroundStyle(.secondary)
      if let warning = monitor.errorMessage {
        Text(warning).font(.caption).foregroundStyle(.orange)
        Button("Riprova") { monitor.restart() }
      }
    }
  }
}
