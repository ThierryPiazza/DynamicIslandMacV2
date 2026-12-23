import SwiftUI

struct AppearanceSettingsView: View {
  @ObservedObject var settings: ModuleSettings
  let section: Int
  @State private var previewPlaying = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var animate: Bool {
    !reduceMotion && !settings.reduceAnimations && settings.motion != .minimal
  }

  var body: some View {
    Section(section == 0 ? "Aspetto e colore" : section == 1 ? "Interazione" : "Island compatta") {
      if section != 1 { preview }
      if section == 0 {
        VStack(alignment: .leading, spacing: 12) {
          Text("Palette accento").font(.headline)
          LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
            ForEach(ModuleSettings.accentColors.indices, id: \.self) { index in
              Button {
                settings.customAccentRGB = []
                settings.accentColorIndex = index
              } label: {
                Circle().fill(ModuleSettings.accentColors[index])
                  .frame(width: 22, height: 22)
                  .overlay {
                    if settings.customAccentRGB.isEmpty && settings.accentColorIndex == index {
                      Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.black)
                    }
                  }
              }
              .buttonStyle(.plain)
              .accessibilityLabel(ModuleSettings.accentColorNames[index])
              .accessibilityAddTraits(
                settings.customAccentRGB.isEmpty && settings.accentColorIndex == index
                  ? .isSelected : [])
            }
          }
        }
        ColorPicker(
          "Colore personalizzato",
          selection: Binding(
            get: { settings.accentColor },
            set: { settings.setCustomAccent($0) }
          ), supportsOpacity: false)
        HStack {
          Text("Opacità sfondo")
          Slider(value: $settings.notchOpacity, in: 0.3...1, step: 0.05)
            .accessibilityLabel("Opacità dello sfondo")
          Text("\(Int((settings.notchOpacity * 100).rounded()))%")
            .monospacedDigit().frame(width: 40)
        }
      } else if section == 1 {
        Picker("Apri l’Island", selection: $settings.openModeIndex) {
          Text("Con un clic").tag(0)
          Text("Al passaggio del mouse").tag(1)
          Text("Clic e passaggio del mouse").tag(2)
        }
        if settings.openOnHover {
          HStack {
            Text("Ritardo apertura")
            Slider(value: $settings.hoverDelay, in: 0.2...1, step: 0.1)
              .accessibilityLabel("Ritardo apertura")
            Text("\(Int((settings.hoverDelay * 1000).rounded())) ms").monospacedDigit()
          }
        }
        Picker("Animazione", selection: $settings.motion) {
          ForEach(IslandMotion.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .disabled(settings.reduceAnimations)
        Toggle("Animazioni ridotte", isOn: $settings.reduceAnimations)
        Text(
          "Riduce le transizioni e ferma le barre musicali. L’opzione di accessibilità di macOS ha sempre precedenza."
        )
        .font(.caption).foregroundStyle(.secondary)
      } else {
        Picker("Quando è chiusa", selection: $settings.compactContent) {
          Text("Automatico").tag(0)
          Text("Prima la musica").tag(1)
          Text("Prima timer e attività").tag(2)
          Text("Solo Island").tag(3)
        }
        Toggle("Mini Island", isOn: $settings.miniIsland)
        Toggle("Viste laterali", isOn: $settings.compactSideViewsEnabled)
          .disabled(!settings.showsCompactProgress)
        Group {
          sidePicker("Sinistra", selection: $settings.leftIndicator)
          sidePicker("Destra", selection: $settings.rightIndicator)
          Toggle("Mostra indicatori anche senza musica", isOn: $settings.showIdleIndicators)
          if settings.leftIndicator == .clock || settings.rightIndicator == .clock {
            Picker("Orologio", selection: $settings.horizontalClock) {
              Text("08 · Compatto").tag(false)
              Text("Affiancato").tag(true)
            }
            .pickerStyle(.segmented)
            if !settings.horizontalClock {
              Text("Ore in bianco e minuti nel colore della copertina. Senza copertina viene usato il colore di accento.")
                .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Flip Clock al cambio del minuto", isOn: $settings.flipClock)
              .disabled(!animate)
          }
          Toggle("Mostra titolo al cambio brano", isOn: $settings.compactTitle)
        }
        .disabled(!settings.showsCompactMusic)
        Text("Orario, batteria, CPU e RAM possono restare visibili durante le pause. Le attività prioritarie occupano temporaneamente entrambi i lati.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if section == 0 {
        Toggle("Liquid Glass con l’Island aperta", isOn: $settings.glassEnabled)
        Toggle("Colore dalla copertina", isOn: $settings.dynamicAccent)
        Toggle("Alone intorno alla copertina", isOn: $settings.artworkGlow)
        Toggle("Copertina rotante in stile vinile", isOn: $settings.vinylArtwork)
        Toggle("Bordo dinamico a due colori", isOn: $settings.dynamicBorder)
        Text("Il colore della copertina si applica all’indicatore musicale e all’avanzamento. Senza copertina viene usato il colore scelto.")
          .font(.caption).foregroundStyle(.secondary)
        Button("Ripristina aspetto") { settings.resetAppearance() }.font(.caption)
      }
    }
  }

  private func sidePicker(_ title: String, selection: Binding<CompactIndicator>) -> some View {
    Picker(title, selection: selection) {
      ForEach(CompactIndicator.allCases, id: \.self) { Text($0.title).tag($0) }
    }
  }

  private var preview: some View {
    let mini = settings.miniIsland
    let left = settings.visibleIndicator(settings.leftIndicator, playing: previewPlaying)
    let right = settings.visibleIndicator(settings.rightIndicator, playing: previewPlaying)
    let sample = ArtworkAccent(primary: Color(red: 0.32, green: 0.85, blue: 1),
                               secondary: Color(red: 1, green: 0.45, blue: 0.68))
    let tint = settings.dynamicAccent && previewPlaying ? sample.primary : settings.accentColor
    let clockTint = settings.usesCoverClock && previewPlaying ? sample.primary : tint
    let width = max(left.sideWidth(mini: mini, horizontalClock: settings.horizontalClock),
                    right.sideWidth(mini: mini, horizontalClock: settings.horizontalClock))
    return VStack(spacing: 12) {
      HStack(spacing: 0) {
        sampleIndicator(left, tint: left == .clock ? clockTint : tint).frame(width: max(0, width - 5))
        Spacer(minLength: 0).frame(width: mini ? 82 : 164)
        sampleIndicator(right, tint: right == .clock ? clockTint : tint).frame(width: max(0, width - 5))
      }
      .foregroundStyle(tint)
      .frame(height: mini ? 28 : 34)
      .background(.black.opacity(settings.notchOpacity), in: NotchShape(bottomRadius: 9))
      .overlay {
        if previewPlaying && settings.showsCompactProgress {
          let path = NotchPerimeterShape(bottomRadius: 9, lineWidth: 2)
          if settings.dynamicBorder {
            FlowingGradient(palette: sample, animated: animate)
              .mask {
                ZStack {
                  path.stroke(.white.opacity(0.45), lineWidth: 1)
                  path.trim(from: 0, to: 0.63).stroke(.white, lineWidth: 2)
                }
              }
          } else {
            path.trim(from: 0, to: 0.63).stroke(tint, lineWidth: 2)
          }
        }
      }
      Picker("Anteprima", selection: $previewPlaying) {
        Text("Con musica").tag(true)
        Text("Senza musica").tag(false)
      }
      .pickerStyle(.segmented)
      .frame(width: 290)
      .controlSize(.small)
    }
    .frame(maxWidth: .infinity)
    .padding(.bottom, 12)
    .background(settings.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
  }

  private static func sampleCover(symbol: String, mini: Bool = false) -> some View {
    ZStack {
      LinearGradient(colors: [.cyan, .indigo, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
      Image(systemName: symbol).foregroundStyle(.white).font(.system(size: mini ? 11 : 14, weight: .medium))
    }
  }

  @MainActor private static let previewRecord: NSImage = {
    let renderer = ImageRenderer(content: sampleCover(symbol: "record.circle").frame(width: 22, height: 22))
    renderer.scale = 2
    return renderer.nsImage ?? NSImage(size: NSSize(width: 22, height: 22))
  }()

  @ViewBuilder
  private func sampleIndicator(_ kind: CompactIndicator, tint: Color) -> some View {
    let mini = settings.miniIsland
    switch kind {
    case .off: Color.clear
    case .artwork:
      let size: CGFloat = mini ? 17 : 22
      let shape = RoundedRectangle(cornerRadius: settings.vinylArtwork ? size / 2 : 6)
      Group {
        if settings.vinylArtwork {
          VinylImage(image: Self.previewRecord, active: animate)
        } else {
          Self.sampleCover(symbol: "music.note", mini: mini)
        }
      }
      .frame(width: size, height: size)
      .clipShape(shape)
      .shadow(color: settings.artworkGlow ? tint.opacity(0.6) : .clear, radius: 4)
    case .wave: Image(systemName: "waveform").font(.system(size: mini ? 12 : 15))
    case .clock:
      CompactClock(accent: tint, horizontal: settings.horizontalClock, mini: mini,
                   animated: animate && settings.flipClock)
    case .remaining:
      Text("−2:18").font(.system(size: 10, weight: .semibold).monospacedDigit())
    case .cpu, .battery, .memory:
      let stats = SystemStatsSnapshot(cpu: 0.17, memory: 0.63, battery: 0.84)
      SystemIndicatorLabel(indicator: kind, mini: mini, stats: stats)
    }
  }
}
