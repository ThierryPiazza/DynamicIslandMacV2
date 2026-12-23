import Foundation
import Combine
import SwiftUI
import AppKit

enum CompactIndicator: String, CaseIterable {
    case artwork, wave, clock, battery, remaining, cpu, memory, off

    var title: String {
        switch self {
        case .artwork: "Copertina"
        case .wave: "Onda"
        case .clock: "Orario"
        case .battery: "Batteria"
        case .remaining: "Tempo rimanente"
        case .cpu: "Uso CPU"
        case .memory: "Uso RAM"
        case .off: "Niente"
        }
    }

    var requiresPlayback: Bool {
        self == .artwork || self == .wave || self == .remaining
    }

    func sideWidth(mini: Bool, horizontalClock: Bool) -> CGFloat {
        switch self {
        case .off: 0
        case .clock where horizontalClock: mini ? 54 : 64
        case .clock: mini ? 30 : 36
        case .wave, .artwork: mini ? 32 : NotchState.compactPaddingH
        case .remaining: mini ? 56 : 65
        case .battery, .cpu, .memory: mini ? 42 : 68
        }
    }
}

enum IslandMotion: String, CaseIterable {
    case smooth, elastic, fast, minimal

    var title: String {
        switch self {
        case .smooth: "Fluida"
        case .elastic: "Elastica"
        case .fast: "Veloce"
        case .minimal: "Minimale"
        }
    }

    func animation(_ standard: Animation) -> Animation {
        switch self {
        case .smooth: standard
        case .elastic: .spring(duration: 0.46, bounce: 0.28)
        case .fast: standard.speed(1.65)
        case .minimal: .easeOut(duration: 0.12)
        }
    }
}

struct AutoHideRules: Codable, Equatable {
    var enabled = true
    var games = true
    var presentations = true
    // Bundle identifier → hide in full screen. Explicit rules take priority.
    var overrides: [String: Bool] = [:]

    func matches(bundleID: String, category: String?) -> Bool {
        guard enabled else { return false }
        if let choice = overrides[bundleID] { return choice }
        if presentations && ["com.apple.iWork.Keynote", "com.microsoft.Powerpoint"].contains(bundleID) {
            return true
        }
        guard games, let category else { return false }
        return category == "public.app-category.games" ||
            (category.hasPrefix("public.app-category.") && category.hasSuffix("-games"))
    }
}

final class ModuleSettings: ObservableObject {
    static let shared = ModuleSettings()
    private let defaults: UserDefaults
    private let usesSystemServices: Bool

    // Palette accent colors — index 0 = white (default)
    static let accentColors: [Color] = [
        .white,
        Color(red: 0.30, green: 0.60, blue: 1.00),  // Blu
        Color(red: 0.65, green: 0.35, blue: 1.00),  // Viola
        Color(red: 0.25, green: 0.85, blue: 0.50),  // Verde
        Color(red: 1.00, green: 0.62, blue: 0.15),  // Arancio
        Color(red: 1.00, green: 0.30, blue: 0.40),  // Rosso
        .pink, .cyan, .teal, .mint, .yellow, .indigo,
    ]
    static let accentColorNames = ["Bianco", "Blu", "Viola", "Verde", "Arancio", "Rosso", "Rosa", "Ciano", "Petrolio", "Menta", "Giallo", "Indaco"]
    @Published var customAccentRGB: [Double] = [] { didSet { save() } }

    func setCustomAccent(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        customAccentRGB = [Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent)]
    }

    @Published var nowPlayingEnabled: Bool       = true  { didSet { save() } }
    @Published var systemMediaEnabled: Bool = true { didSet { save() } }
    @Published var browserObserverEnabled: Bool  = true  { didSet { save() } }
    @Published var compactSideViewsEnabled: Bool = true  { didSet { save() } }
    @Published var compactActivitiesEnabled: Bool = true { didSet { save() } }
    @Published var notchOpacity: Double          = 1.0   { didSet { save() } }
    @Published var lastActiveTab: Int            = 0     { didSet { save() } }
    @Published var accentColorIndex: Int         = 0     { didSet { save() } }

    @Published var reduceAnimations = false { didSet { save() } }
    @Published var leftIndicator = CompactIndicator.artwork { didSet { save() } }
    @Published var rightIndicator = CompactIndicator.wave { didSet { save() } }
    @Published var showIdleIndicators = true { didSet { save() } }
    @Published var horizontalClock = false { didSet { save() } }
    @Published var flipClock = true { didSet { save() } }
    @Published var vinylArtwork = false { didSet { save() } }
    @Published var dynamicBorder = false { didSet { save() } }
    @Published var miniIsland = false { didSet { save() } }
    @Published var motion = IslandMotion.smooth {
        didSet { if !isLoading { defaults.set(motion.rawValue, forKey: "mod.motion") } }
    }
    @Published var autoHide = AutoHideRules() {
        didSet {
            if !isLoading, let data = try? JSONEncoder().encode(autoHide) {
                defaults.set(data, forKey: "mod.autoHide")
            }
        }
    }
    @Published var dynamicAccent = true { didSet { save() } }
    @Published var artworkGlow = true { didSet { save() } }
    @Published var glassEnabled = false { didSet { save() } }
    @Published var compactTitle = true { didSet { save() } }
    /// 0 automatico, 1 musica prioritaria, 2 attività prioritarie, 3 nessun contenuto.
    @Published var compactContent = 0 { didSet { save() } }

    // Playback progress remains visible even when artwork and music bars are hidden.
    var showsCompactProgress: Bool { compactContent != 3 }
    var showsCompactMusic: Bool { showsCompactProgress && compactSideViewsEnabled }
    var usesCoverClock: Bool {
        showsCompactMusic && !horizontalClock && (leftIndicator == .clock || rightIndicator == .clock)
    }

    func visibleIndicator(_ indicator: CompactIndicator, playing: Bool) -> CompactIndicator {
        guard showsCompactMusic, playing || (showIdleIndicators && !indicator.requiresPlayback) else { return .off }
        return indicator
    }

    func showsCompactActivity(musicPlaying: Bool) -> Bool {
        compactContent != 3 && compactActivitiesEnabled && !(compactContent == 1 && musicPlaying && showsCompactProgress)
    }

    func resetAppearance() {
        dynamicBorder = false
        vinylArtwork = false
        dynamicAccent = true
        artworkGlow = true
        glassEnabled = false
        notchOpacity = 1
        accentColorIndex = 0
        customAccentRGB = []
    }

    // ── Interazione ──────────────────────────────────────────────────────────
    /// 0 = click, 1 = hover
    @Published var openModeIndex: Int            = 0     { didSet { save() } }
    /// Ritardo hover in secondi (0.2 – 1.0)
    @Published var hoverDelay: Double            = 0.4   { didSet { save() } }
    /// Mostra la barra dei tab quando il notch è aperto
    @Published var showTabBar: Bool              = true  { didSet { save() } }
    @Published private(set) var tabOrder = ExpandedTab.allCases.map(\.rawValue) { didSet { save() } }
    @Published private(set) var hiddenTabs: [Int] = [] { didSet { save() } }

    var orderedTabs: [ExpandedTab] { tabOrder.compactMap(ExpandedTab.init(rawValue:)) }
    var visibleTabs: [ExpandedTab] { orderedTabs.filter { !hiddenTabs.contains($0.rawValue) } }

    func setTab(_ tab: ExpandedTab, visible: Bool) {
        if visible { hiddenTabs.removeAll { $0 == tab.rawValue } }
        else if visibleTabs.count > 1, !hiddenTabs.contains(tab.rawValue) { hiddenTabs.append(tab.rawValue) }
        if !visibleTabs.contains(where: { $0.rawValue == defaultTabIndex }) { defaultTabIndex = -1 }
    }

    func moveTab(_ tab: ExpandedTab, offset: Int) {
        guard let index = tabOrder.firstIndex(of: tab.rawValue), tabOrder.indices.contains(index + offset) else { return }
        tabOrder.swapAt(index, index + offset)
    }
    /// Usa sempre un tab specifico anziché ricordare l'ultimo (−1 = ricorda ultimo)
    @Published var defaultTabIndex: Int          = -1    { didSet { save() } }

    // ── Schermo ──────────────────────────────────────────────────────────────
    /// CGDirectDisplayID dello schermo scelto per il notch; 0 = automatico
    /// (desktop più largo, con preferenza per il principale a parità di larghezza).
    @Published var preferredDisplayID: Int = 0 { didSet { save() } }

    // ── Sistema ──────────────────────────────────────────────────────────────
    @Published var invertMouseScroll = false { didSet { save() } }
    @Published var mouseScrollUnavailable = false
    @Published var expansionHotkeyEnabled = true { didSet { save() } }
    @Published var visibilityHotkeyEnabled = true { didSet { save() } }
    @Published var unavailableHotkeys: Set<IslandHotkey> = []
    @Published var replaceEditedOriginal = false
    @Published var statsMenuBarEnabled = true { didSet { save() } }
    /// Mantieni i file della shelf tra un riavvio e l'altro dell'app.
    @Published var shelfPersistenceEnabled: Bool = true { didSet { save() } }

    @Published var launchAtLogin: Bool = false {
        didSet {
            guard !isLoading else { return }
            if usesSystemServices { LaunchAtLoginManager.shared.isEnabled = launchAtLogin }
            save()
        }
    }
    @Published var outputDirectory: URL = FileManager.default
        .homeDirectoryForCurrentUser.appendingPathComponent("Desktop") {
        didSet { save() }
    }

    /// Hover apre il notch (mode 1 = solo hover, mode 2 = mix)
    var openOnHover: Bool { openModeIndex == 1 || openModeIndex == 2 }
    /// Click apre il notch (mode 0 = solo click, mode 2 = mix)
    var openOnClick: Bool { openModeIndex == 0 || openModeIndex == 2 }

    var lastTab: ExpandedTab {
        get {
            // Se c'è un tab fisso scelto dall'utente, usa quello; altrimenti l'ultimo usato
            if defaultTabIndex >= 0, let fixed = ExpandedTab(rawValue: defaultTabIndex), visibleTabs.contains(fixed) {
                return fixed
            }
            return visibleTabs.first(where: { $0.rawValue == lastActiveTab }) ?? visibleTabs.first ?? .nowPlaying
        }
        set { if lastActiveTab != newValue.rawValue { lastActiveTab = newValue.rawValue } }
    }

    var accentColor: Color {
        if customAccentRGB.count == 3, customAccentRGB.allSatisfy({ $0.isFinite && (0...1).contains($0) }) {
            return Color(.sRGB, red: customAccentRGB[0], green: customAccentRGB[1], blue: customAccentRGB[2], opacity: 1)
        }
        let colors = ModuleSettings.accentColors
        let idx = max(0, min(accentColorIndex, colors.count - 1))
        return colors[idx]
    }

    /// Durante load() i didSet scattano a ogni assegnazione: senza questo flag
    /// il primo save() sovrascriverebbe su disco i valori non ancora caricati
    /// con i default, azzerando le impostazioni a ogni avvio.
    private var isLoading = false

    init(defaults: UserDefaults = .standard, usesSystemServices: Bool = true) {
        self.defaults = defaults
        self.usesSystemServices = usesSystemServices
        load()
    }

    private func save() {
        guard !isLoading else { return }
        func persist(_ value: Any, forKey key: String) {
            if let previous = defaults.object(forKey: key) as? NSObject,
               previous.isEqual(value) { return }
            defaults.set(value, forKey: key)
        }
        persist(customAccentRGB, forKey: "mod.customAccentRGB")
        persist(reduceAnimations, forKey: "mod.reduceAnimations")
        persist(dynamicAccent, forKey: "mod.dynamicAccent")
        persist(artworkGlow, forKey: "mod.artworkGlow")
        persist(glassEnabled, forKey: "mod.glassEnabled")
        persist(invertMouseScroll, forKey: "mod.invertMouseScroll")
        persist(expansionHotkeyEnabled, forKey: "mod.expansionHotkey")
        persist(visibilityHotkeyEnabled, forKey: "mod.visibilityHotkey")
        persist(leftIndicator.rawValue, forKey: "mod.leftIndicator")
        persist(rightIndicator.rawValue, forKey: "mod.rightIndicator")
        persist(showIdleIndicators, forKey: "mod.showIdleIndicators")
        persist(horizontalClock, forKey: "mod.horizontalClock")
        persist(flipClock, forKey: "mod.flipClock")
        persist(vinylArtwork, forKey: "mod.vinylArtwork")
        persist(dynamicBorder, forKey: "mod.dynamicBorder")
        persist(miniIsland, forKey: "mod.miniIsland")
        persist(compactTitle, forKey: "mod.compactTitle")
        persist(compactContent, forKey: "mod.compactContent")
        persist(compactActivitiesEnabled, forKey: "mod.compactActivities")
        persist(systemMediaEnabled, forKey: "mod.systemMedia")
        persist(nowPlayingEnabled,       forKey: "mod.nowPlaying")
        persist(browserObserverEnabled,  forKey: "mod.browser")
        persist(compactSideViewsEnabled, forKey: "mod.compactSideViews")
        persist(notchOpacity,            forKey: "mod.notchOpacity")
        persist(lastActiveTab,           forKey: "mod.lastActiveTab")
        persist(accentColorIndex,        forKey: "mod.accentColor")
        persist(openModeIndex,           forKey: "mod.openMode")
        persist(hoverDelay,              forKey: "mod.hoverDelay")
        persist(showTabBar,              forKey: "mod.showTabBar")
        persist(tabOrder, forKey: "mod.tabOrder")
        persist(hiddenTabs, forKey: "mod.hiddenTabs")
        persist(defaultTabIndex,         forKey: "mod.defaultTab")
        persist(launchAtLogin,           forKey: "mod.launchAtLogin")
        persist(preferredDisplayID,      forKey: "mod.preferredDisplay")
        persist(statsMenuBarEnabled, forKey: "mod.statsMenuBar")
        persist(shelfPersistenceEnabled, forKey: "mod.shelfPersistence")
        persist(outputDirectory.path,    forKey: "mod.outputDirectory")
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        let d = defaults
        statsMenuBarEnabled = d.object(forKey: "mod.statsMenuBar") == nil ? true : d.bool(forKey: "mod.statsMenuBar")
        let known = ExpandedTab.allCases.map(\.rawValue)
        let savedOrder = d.array(forKey: "mod.tabOrder") as? [Int] ?? known
        var seen = Set<Int>()
        tabOrder = (savedOrder + known).filter { known.contains($0) && seen.insert($0).inserted }
        hiddenTabs = (d.array(forKey: "mod.hiddenTabs") as? [Int] ?? []).filter { known.contains($0) }
        if visibleTabs.isEmpty { hiddenTabs.removeAll { $0 == tabOrder[0] } }
        func bool(_ key: String, default def: Bool) -> Bool {
            d.object(forKey: key) != nil ? d.bool(forKey: key) : def
        }
        let rgb = d.array(forKey: "mod.customAccentRGB") as? [Double] ?? []
        customAccentRGB = rgb.count == 3 && rgb.allSatisfy({ $0.isFinite && (0...1).contains($0) }) ? rgb : []
        reduceAnimations = bool("mod.reduceAnimations", default: false)
        leftIndicator = CompactIndicator(rawValue: d.string(forKey: "mod.leftIndicator") ?? "")
            ?? (bool("mod.compactArtwork", default: true) ? .artwork : .off)
        rightIndicator = CompactIndicator(rawValue: d.string(forKey: "mod.rightIndicator") ?? d.string(forKey: "mod.musicIndicator") ?? "")
            ?? (d.bool(forKey: "mod.compactClock") ? .clock : .wave)
        motion = IslandMotion(rawValue: d.string(forKey: "mod.motion") ?? "") ?? .smooth
        dynamicAccent = bool("mod.dynamicAccent", default: true)
        artworkGlow = bool("mod.artworkGlow", default: true)
        glassEnabled = d.bool(forKey: "mod.glassEnabled")
        if let data = d.data(forKey: "mod.autoHide"),
           let rules = try? JSONDecoder().decode(AutoHideRules.self, from: data) {
            autoHide = rules
        }
        invertMouseScroll = bool("mod.invertMouseScroll", default: false)
        let legacyHotkeyEnabled = bool("mod.hotkey", default: true)
        expansionHotkeyEnabled = bool("mod.expansionHotkey", default: legacyHotkeyEnabled)
        visibilityHotkeyEnabled = bool("mod.visibilityHotkey", default: legacyHotkeyEnabled)
        showIdleIndicators = bool("mod.showIdleIndicators", default: true)
        horizontalClock = bool("mod.horizontalClock", default: false)
        flipClock = bool("mod.flipClock", default: true)
        vinylArtwork = bool("mod.vinylArtwork", default: false)
        dynamicBorder = bool("mod.dynamicBorder", default: false)
        miniIsland = bool("mod.miniIsland", default: false)
        compactTitle = bool("mod.compactTitle", default: true)
        compactContent = d.integer(forKey: "mod.compactContent")
        if !(0...3).contains(compactContent) { compactContent = 0 }
        compactActivitiesEnabled = bool("mod.compactActivities", default: true)
        systemMediaEnabled = bool("mod.systemMedia", default: true)
        nowPlayingEnabled       = bool("mod.nowPlaying",       default: true)
        browserObserverEnabled  = bool("mod.browser",          default: true)
        compactSideViewsEnabled = bool("mod.compactSideViews", default: true)
        notchOpacity            = d.object(forKey: "mod.notchOpacity") != nil ? d.double(forKey: "mod.notchOpacity") : 1.0
        showTabBar              = bool("mod.showTabBar",        default: true)
        lastActiveTab           = d.object(forKey: "mod.lastActiveTab")   != nil ? d.integer(forKey: "mod.lastActiveTab")   : 0
        accentColorIndex        = d.object(forKey: "mod.accentColor")     != nil ? d.integer(forKey: "mod.accentColor")     : 0
        openModeIndex           = d.object(forKey: "mod.openMode")        != nil ? d.integer(forKey: "mod.openMode")        : 0
        defaultTabIndex         = d.object(forKey: "mod.defaultTab")      != nil ? d.integer(forKey: "mod.defaultTab")      : -1
        // L’ex tab Meteo apre ora il blocco note; gli altri ID restano invariati.
        if lastActiveTab == 4 { lastActiveTab = ExpandedTab.notes.rawValue }
        if defaultTabIndex == 4 { defaultTabIndex = ExpandedTab.notes.rawValue }
        if !visibleTabs.contains(where: { $0.rawValue == defaultTabIndex }) { defaultTabIndex = -1 }
        hoverDelay              = d.object(forKey: "mod.hoverDelay")      != nil ? d.double(forKey: "mod.hoverDelay")       : 0.4
        launchAtLogin           = usesSystemServices ? LaunchAtLoginManager.shared.isEnabled : bool("mod.launchAtLogin", default: false)
        preferredDisplayID      = d.object(forKey: "mod.preferredDisplay") != nil ? d.integer(forKey: "mod.preferredDisplay") : 0
        shelfPersistenceEnabled = bool("mod.shelfPersistence", default: true)
        notchOpacity = notchOpacity.isFinite ? min(1, max(0.3, notchOpacity)) : 1
        hoverDelay = hoverDelay.isFinite ? min(1, max(0.2, hoverDelay)) : 0.4
        if !(0...2).contains(openModeIndex) { openModeIndex = 0 }
        if !Self.accentColors.indices.contains(accentColorIndex) { accentColorIndex = 0 }
        if let path = d.string(forKey: "mod.outputDirectory"), !path.isEmpty {
            outputDirectory = URL(fileURLWithPath: path)
        }
    }
}
