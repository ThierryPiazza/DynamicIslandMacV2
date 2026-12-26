import Combine
import SwiftUI

private enum NotchDesign {
    static let compactRadius: CGFloat = 13
    static let expandedRadius: CGFloat = 24
    static let tabRadius: CGFloat = 8

    static let hoverSpring = Animation.interpolatingSpring(mass: 1.0, stiffness: 560, damping: 44)
    static let morphSpring = Animation.interpolatingSpring(mass: 1.0, stiffness: 390, damping: 38)
    static let contentSpring = Animation.interpolatingSpring(mass: 1.0, stiffness: 420, damping: 36)
    static let quickSpring = Animation.interpolatingSpring(mass: 1.0, stiffness: 700, damping: 48)
    static let fade = Animation.easeInOut(duration: 0.18)
}

struct NotchView: View {
    let geometry: NotchGeometry
    private var currentGeometry: NotchGeometry { notchState.geometry ?? geometry }
    @ObservedObject var notchState: NotchState
    @ObservedObject var nowPlaying: NowPlayingMonitor
    let shelf: ShelfManager
    let clipboard: ClipboardMonitor
    let notes: NotesStore
    @ObservedObject var activities: CompactActivityController
    @ObservedObject private var awake = AwakeController.shared
    @ObservedObject private var settings = ModuleSettings.shared

    // Hover sopra il notch chiuso
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var artworkPalette: ArtworkAccent?
    @State private var isHovering = false
    @State private var downloading = false

    private var musicColor: Color {
        settings.dynamicAccent && nowPlaying.info.hasContent ? artworkPalette?.primary ?? settings.accentColor : settings.accentColor
    }

    private var animateDetails: Bool {
        !reduceMotion && !settings.reduceAnimations && settings.motion != .minimal
    }

    private var artworkKey: String? {
        let info = nowPlaying.info
        guard !notchState.isSuspended, info.artwork != nil,
              settings.dynamicAccent || settings.dynamicBorder || settings.usesCoverClock else { return nil }
        return info.contentIdentity + "|" + info.artworkURL
    }
    // Bounce offset per feedback swipe canzone
    @State private var bounceOffset: CGFloat = 0
    // Task per apertura ritardata in hover mode
    @State private var hoverOpenTask: DispatchWorkItem? = nil
    // Peek al cambio brano: il notch compatto raddoppia in altezza e mostra
    // il titolo del brano appena partito tra cover e wave.
    @State private var peekTitle: String? = nil

    /// Deve coincidere con il valore in NotchState.
    private let compactPaddingH: CGFloat = NotchState.compactPaddingH

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                if !notchState.isSuspended {
                    islandShape(proxySize: proxy.size)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            // Click: apre in modalità click e mix
            .onTapGesture {
                guard settings.openOnClick else { return }
                if case .compact = notchState.displayState { openCompactContent() }
            }
            .background(
                DropHoverView(
                    onEnter: {
                        // Deferiamo al ciclo successivo per evitare mutazioni @State
                        // mentre SwiftUI sta ancora processando un aggiornamento pubblicato.
                        DispatchQueue.main.async {
                            guard !notchState.isSuspended else { return }
                            withAnimation(settings.motion.animation(NotchDesign.hoverSpring)) { isHovering = true }
                            scheduleHoverOpen()
                        }
                    },
                    onExit: {
                        DispatchQueue.main.async {
                            withAnimation(settings.motion.animation(NotchDesign.hoverSpring)) { isHovering = false }
                            hoverOpenTask?.cancel()
                            hoverOpenTask = nil
                            notchState.collapseIfNotHovered()
                        }
                    },
                    isDragOver: .constant(false),
                    isActiveAt: { point, bounds in
                        notchState.interactionShape(in: bounds).contains(point)
                    }
                )
            )
        }
        // ignoresSafeArea DEVE stare fuori dal GeometryReader: se è dentro, il GeometryReader
        // riporta comunque dimensioni ridotte del safe area e il layout viene spinto in basso.
        // Posizionato qui, annulla completamente gli inset che macOS aggiunge all'NSHostingView
        // per la zona menu bar, così y=0 del panel corrisponde davvero alla cima dello schermo.
        .ignoresSafeArea(.all)
        .environment(\.colorScheme, .dark)
        .transaction { if reduceMotion || settings.reduceAnimations { $0.animation = nil; $0.disablesAnimations = true } }
        .onReceive(DownloadMonitor.shared.$state.map { $0 != nil }.removeDuplicates()) {
            if downloading != $0 { downloading = $0 }
        }
        .task(id: artworkKey) {
            artworkPalette = nil
            guard artworkKey != nil,
                  let image = nowPlaying.info.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { return }
            let palette = await Task.detached(priority: .utility) { ArtworkAccent.palette(in: image) }.value
            guard !Task.isCancelled else { return }
            artworkPalette = palette
        }
        .onChange(of: notchState.isSuspended) { _, suspended in
            guard suspended else { return }
            isHovering = false
            peekTitle = nil
            hoverOpenTask?.cancel()
        }
        .onDisappear {
            hoverOpenTask?.cancel()
        }
        .animation(settings.motion.animation(NotchDesign.fade), value: settings.notchOpacity)
        .onChange(of: settings.visibleTabs) { _, tabs in
            if case .expanded(let current) = notchState.displayState, !tabs.contains(current), let first = tabs.first {
                notchState.switchTab(first)
            }
        }
        .onChange(of: notchState.displayState.isExpanded) { _, expanded in
            if expanded { peekTitle = nil }
        }
        .onChange(of: nowPlaying.info.title) { _, newTitle in
            guard !notchState.isSuspended, settings.compactTitle, settings.showsCompactMusic,
                  nowPlaying.info.isActivelyPlaying, !notchState.displayState.isExpanded else {
                peekTitle = nil
                return
            }
            peekTitle = newTitle
        }
        .task(id: peekTitle) {
            guard peekTitle != nil else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            peekTitle = nil
        }
        .onChange(of: notchState.lastSwipe) { _, direction in
            guard let dir = direction else { return }

            // Swipe in hover/mix mode: cancella il timer e lo riavvia (non aprire mentre si swipa)
            if settings.openOnHover && isHovering {
                // Async per evitare "Publishing changes from within view updates"
                DispatchQueue.main.async {
                    hoverOpenTask?.cancel()
                    hoverOpenTask = nil
                    scheduleHoverOpen()
                }
            }

            let dx: CGFloat = settings.motion == .minimal || reduceMotion || settings.reduceAnimations ? 0 : (dir == .right ? -20 : 20)
            withAnimation(settings.motion.animation(.interpolatingSpring(mass: 1.0, stiffness: 760, damping: 34))) { bounceOffset = dx }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                withAnimation(settings.motion.animation(NotchDesign.quickSpring)) { bounceOffset = 0 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                notchState.lastSwipe = nil
            }
        }
    }

    // MARK: - Hover open helper

    private func scheduleHoverOpen() {
        guard settings.openOnHover, case .compact = notchState.displayState else { return }
        hoverOpenTask?.cancel()
        let delay = settings.hoverDelay
        // Differisce la creazione del task al ciclo successivo per evitare
        // "Publishing changes from within view updates" quando le impostazioni cambiano.
        DispatchQueue.main.async {
            let task = DispatchWorkItem {
                guard isHovering else { return }
                openCompactContent()
            }
            hoverOpenTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
        }
    }

    private var compactActivity: CompactActivity? {
        settings.showsCompactActivity(musicPlaying: nowPlaying.info.isActivelyPlaying) ? activities.current : nil
    }

    private func openCompactContent() {
        if awake.session == nil, compactActivity != nil { activities.openCurrent(in: notchState) }
        else { notchState.expand() }
    }

    // MARK: - Island shape (compact ↔ expanded)

    // Only fade the contents. The surface owns all changes of size and position.
    private var contentTransition: AnyTransition {
        guard !reduceMotion, !settings.reduceAnimations else { return .identity }
        let timing: (delay: Double, fadeIn: Double, fadeOut: Double)
        switch settings.motion {
        case .smooth:  timing = (0.16, 0.12, 0.07)
        case .elastic: timing = (0.14, 0.14, 0.07)
        case .fast:    timing = (0.09, 0.08, 0.04)
        case .minimal: timing = (0.06, 0.06, 0.03)
        }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: timing.fadeIn).delay(timing.delay)),
            removal: .opacity.animation(.easeIn(duration: timing.fadeOut))
        )
    }

    @ViewBuilder
    private func islandShape(proxySize: CGSize) -> some View {
        let expanded = notchState.displayState.isExpanded
        let progressActivity = compactActivity
        let isAwake = awake.session != nil
        let activity = expanded || isAwake ? nil : progressActivity
        let bottomRadius = expanded ? NotchDesign.expandedRadius : NotchDesign.compactRadius
        let playing = nowPlaying.info.isActivelyPlaying && !expanded && activity == nil
        let mini = settings.miniIsland
        let left = settings.visibleIndicator(settings.leftIndicator, playing: playing)
        let right = isAwake ? awakeRightIndicator : settings.visibleIndicator(settings.rightIndicator, playing: playing)
        let peeking = settings.compactTitle && peekTitle != nil && playing && settings.showsCompactMusic
        let showDownload = downloading && settings.showsCompactProgress
        let downloadSides = !isAwake && showDownload && !playing && activity == nil && settings.compactSideViewsEnabled
        let sideWidth = downloadSides ? CGFloat(mini ? 42 : 56) : activity != nil ? compactPaddingH : max(
            isAwake ? (mini ? 32 : compactPaddingH) : left.sideWidth(mini: mini, horizontalClock: settings.horizontalClock),
            right.sideWidth(mini: mini, horizontalClock: settings.horizontalClock))
        // On displays without a camera cutout the gap can shrink as well.
        let narrow = mini && !currentGeometry.hasPhysicalNotch && !peeking && activity == nil
        let centerWidth = narrow ? CGFloat(52) : currentGeometry.frame.width
        let compactW = centerWidth + sideWidth * 2
        let shapeW: CGFloat = expanded ? proxySize.width  : compactW
        let stripHeight = narrow ? CGFloat(26) : currentGeometry.frame.height
        let compactH = stripHeight * (peeking ? 2 : 1) + NotchState.compactVisibleExtension
        let shapeH: CGFloat = expanded ? currentGeometry.frame.height + notchState.expandedContentHeight : compactH
        // Il perimetro mantiene la sua posizione; l'isola compatta resta al suo interno.
        let islandInset: CGFloat = expanded ? 0 : NotchState.compactVisibleExtension
        let islandRadius = max(0, bottomRadius - islandInset)
        let pixelSize = 1 / currentGeometry.screen.backingScaleFactor
        let progressRightExtension = 0.5 * pixelSize
        let islandW = shapeW - islandInset * 2 + (expanded ? 0 : pixelSize)
        let islandH = shapeH - islandInset + (expanded ? 0 : 2 * pixelSize)
        let progressW = shapeW + (expanded ? 0 : -10 * pixelSize) + progressRightExtension
        let progressH = shapeH + (expanded ? 0 : -3 * pixelSize)
        // Il bordo esterno più basso richiede un raggio maggiore per mantenere
        // il centro della curva allineato a quello della sagoma nera.
        let progressRadius = max(0, islandRadius + progressH - islandH)
        let hoverScale = isHovering && !expanded && !mini && settings.motion != .minimal
        let interactionScale: CGFloat = hoverScale ? 1.06 : 1
        let interactionRect = CGRect(
            x: -islandW * interactionScale / 2 + bounceOffset * interactionScale,
            y: -0.8 * interactionScale,
            width: islandW * interactionScale, height: islandH * interactionScale)

        // The same animated frame clips incoming and outgoing views, including
        // a quick reversal or a switch between tabs of different heights.
        ZStack(alignment: .top) {
            if case .expanded(let tab) = notchState.displayState {
                expandedContent(tab: tab)
                    .frame(width: proxySize.width, height: islandH)
                    .transition(contentTransition)
            } else if let activity {
                CompactActivityView(activity: activity, sideWidth: compactPaddingH - 5) {
                    activities.openCurrent(in: notchState)
                }
                .frame(width: islandW, height: currentGeometry.frame.height)
                .transition(contentTransition)
            } else if sideWidth > 0 || peeking {
                HStack(spacing: 0) {
                    Group {
                        if isAwake { awakeCup }
                        else if downloadSides {
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.white)
                        } else { indicator(left) }
                    }
                    .frame(width: max(0, sideWidth - islandInset))
                    if peeking, let title = peekTitle {
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 6)
                            .transition(contentTransition)
                    } else {
                        Spacer(minLength: 0)
                    }
                    Group {
                        if downloadSides { DownloadLabel() }
                        else { indicator(right) }
                    }
                    .frame(width: max(0, sideWidth - islandInset))
                }
                .foregroundStyle(playing ? musicColor : settings.accentColor)
                .frame(height: stripHeight)
                .frame(width: islandW, height: islandH,
                       alignment: peeking ? .bottom : .top)
                .transition(contentTransition)
            }
        }
        .frame(width: islandW, height: islandH, alignment: .top)
        .background { islandBackground(radius: islandRadius, expanded: expanded) }
        // Ritaglia anche l’ombra di Liquid Glass, lasciando il bordo musicale sopra.
        .clipShape(NotchShape(bottomRadius: islandRadius))
        .frame(width: shapeW, height: shapeH, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) {
            if showDownload {
                DownloadIndicator(radius: progressRadius, animated: animateDetails)
                    .frame(width: progressW, height: progressH)
                    .offset(x: progressRightExtension / 2)
                    .allowsHitTesting(false)
            } else if progressActivity?.destination == .timer {
                NotchPerimeterShape(bottomRadius: progressRadius, lineWidth: 2.5)
                    .trim(from: 0, to: activities.timerProgress)
                    .stroke(settings.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .frame(width: progressW, height: progressH)
                    .offset(x: progressRightExtension / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else if (expanded || activity == nil) && settings.showsCompactProgress && nowPlaying.info.isActivelyPlaying {
                NotchProgressIndicator(
                    timeline: nowPlaying.timeline,
                    color: musicColor,
                    border: settings.dynamicBorder ? artworkPalette : nil,
                    animated: animateDetails,
                    bottomRadius: progressRadius,
                    shapeWidth: progressW,
                    shapeHeight: progressH
                )
                .offset(x: progressRightExtension / 2)
                .allowsHitTesting(false)
            }
        }
        .offset(x: expanded ? 0 : bounceOffset, y: expanded ? 0 : -0.8)
        // Scala uniforme: anche durante l'hover la copertina resta quadrata.
        .scaleEffect(hoverScale ? 1.06 : 1.0, anchor: .top)
        .animation(settings.motion.animation(NotchDesign.hoverSpring), value: isHovering)
        .animation(settings.motion.animation(NotchDesign.morphSpring), value: CGSize(width: shapeW, height: shapeH))
        .onChange(of: interactionRect, initial: true) { _, rect in
            guard !expanded else { return }
            notchState.compactInteractionRadius = islandRadius * interactionScale
            notchState.compactInteractionRect = rect
        }
    }

    private func islandBackground(radius: CGFloat, expanded: Bool) -> some View {
        let shape = NotchShape(bottomRadius: radius)
        let glass = expanded && settings.glassEnabled && !reduceTransparency
        // Keep the base shape mounted while the glass material appears or disappears.
        return shape.fill(Color.black.opacity(glass ? 0 : reduceTransparency ? 1 : settings.notchOpacity))
            .background {
                if glass {
                    if #available(macOS 26, *) {
                        Color.clear.glassEffect(.regular.tint(.black.opacity(0.48 * settings.notchOpacity)), in: shape)
                    } else {
                        shape.fill(.ultraThinMaterial)
                            .overlay(shape.fill(.black.opacity(0.52 * settings.notchOpacity)))
                            .overlay(shape.stroke(.white.opacity(0.15), lineWidth: 1))
                    }
                }
            }
    }

    // MARK: - Compact pills

    @ViewBuilder
    private func indicator(_ kind: CompactIndicator) -> some View {
        let mini = settings.miniIsland
        switch kind {
        case .off: Color.clear
        case .artwork:
            let cover = AlbumCover(artwork: nowPlaying.info.artwork, fallbackIcon: nowPlaying.sourceIcon,
                                   size: mini ? 17 : 22, vinyl: settings.vinylArtwork,
                                   spinning: animateDetails && nowPlaying.info.isActivelyPlaying)
            cover
                .shadow(color: settings.artworkGlow && cover.hasImage
                        ? musicColor.opacity(0.6) : .clear, radius: mini ? 2 : 4)
        case .clock:
            let tint = nowPlaying.info.isActivelyPlaying ? musicColor : settings.accentColor
            let minutes = settings.usesCoverClock ? artworkPalette?.primary ?? settings.accentColor : tint
            CompactClock(accent: minutes,
                         horizontal: settings.horizontalClock, mini: mini,
                         animated: settings.flipClock && animateDetails)
        case .remaining: RemainingTimeIndicator(timeline: nowPlaying.timeline)
        case .cpu, .battery, .memory: CompactSystemIndicator(indicator: kind, mini: mini)
        case .wave: compactBarsPill
        }
    }

    /// Tre barre animate su sfondo nero a capsula.
    private var compactBarsPill: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                if !animateDetails {
                    Capsule().fill(musicColor).frame(width: 3, height: CGFloat(6 + i * 4))
                } else {
                    MusicBar(delay: Double(i) * 0.15, color: musicColor)
                }
            }
        }
        .padding(.horizontal, settings.miniIsland ? 2 : 6)
        .frame(height: settings.miniIsland ? 17 : 22)
        .background(Capsule().fill(Color.black))
    }

    private var awakeRightIndicator: CompactIndicator {
        let right = settings.rightIndicator
        return right.requiresPlayback && !nowPlaying.info.isActivelyPlaying ? .off : right
    }

    private var awakeCup: some View {
        Image(systemName: "cup.and.saucer.fill")
            .font(.system(size: settings.miniIsland ? 13 : 16, weight: .medium))
            .foregroundStyle(settings.accentColor)
            .accessibilityLabel("Mac sveglio attivo")
    }

    // MARK: - Content (expanded / HUD only)

    private func expandedContent(tab: ExpandedTab) -> some View {
        VStack(spacing: 0) {
            Spacer().frame(maxWidth: .infinity).frame(height: currentGeometry.frame.height)
                .overlay {
                    if awake.session != nil {
                        HStack(spacing: 0) {
                            awakeCup.frame(maxWidth: .infinity)
                            Color.clear.frame(width: currentGeometry.frame.width)
                            indicator(awakeRightIndicator).frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(nowPlaying.info.isActivelyPlaying ? musicColor : settings.accentColor)
                    }
                }
            if settings.showTabBar {
                tabBar(active: tab)
                    .padding(.top, 6)
            }
            ZStack(alignment: .top) {
                tabContent(tab: tab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(tab)
                    .transition(contentTransition)
            }
            .padding(.bottom, 8)
            .animation(settings.motion.animation(NotchDesign.contentSpring), value: tab)
        }
    }

    // MARK: - Tab bar

    @Namespace private var tabIndicatorNS

    private func tabBar(active: ExpandedTab) -> some View {
        HStack(spacing: settings.visibleTabs.count > 7 ? 8 : 12) {
            ForEach(settings.visibleTabs, id: \.rawValue) { tab in
                tabButton(tab, icon: tab.icon, active: active)
            }
        }
        .animation(settings.motion.animation(NotchDesign.contentSpring), value: active)
    }

    private func tabButton(_ tab: ExpandedTab, icon: String, active: ExpandedTab) -> some View {
        let isActive = active == tab
        let accent = settings.accentColor
        return Button { notchState.switchTab(tab) } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isActive ? accent : .white.opacity(0.3))
                .frame(width: 26, height: 20)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: NotchDesign.tabRadius, style: .continuous)
                            .fill(accent.opacity(0.18))
                            .matchedGeometryEffect(id: "tabPill", in: tabIndicatorNS)
                    }
                }
                .animation(settings.motion.animation(NotchDesign.contentSpring), value: isActive)
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .accessibilityLabel(tab.title)
    }

    // MARK: - Tab content

    @ViewBuilder
    private func tabContent(tab: ExpandedTab) -> some View {
        switch tab {
        case .nowPlaying:
            NowPlayingView(monitor: nowPlaying, accent: musicColor, glow: settings.artworkGlow,
                           vinyl: settings.vinylArtwork, animate: animateDetails)
        case .shelf:
            FileHubView(vm: activities.fileHub, shelf: shelf, isDragging: notchState.isDragging)
                .onReceive(shelf.$showsActions) { notchState.isShowingShelfActions = $0 }
                .onReceive(shelf.$renameItem.combineLatest(shelf.$actionMessage, shelf.$moveItem)) { item, message, moveItem in
                    notchState.isPresentingShelfAction = item != nil || message != nil || moveItem != nil
                    notchState.isChoosingShelfDestination = moveItem != nil
                }
                .onDisappear {
                    notchState.isPresentingShelfAction = false
                    notchState.isChoosingShelfDestination = false
                }
        case .clipboard:
            ClipboardView(monitor: clipboard, notchState: notchState)
        case .notes:
            NotesView(store: notes, notchState: notchState)
        case .timer:
            ActivityTimerView(activities: activities)
        case .stats:
            SystemStatsView()
        case .awake:
            AwakeView(accent: settings.accentColor)
        case .files:
            FileBrowserView(notchState: notchState, shelf: shelf)
        }
    }

}

// MARK: - Music bar

struct MusicBar: View {
    let delay: Double
    var color: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 4

    var body: some View {
        Capsule()
            .fill(color.opacity(0.68))
            .frame(width: 3, height: height)
            .onAppear {
                guard !reduceMotion else { height = 7; return }
                withAnimation(.easeInOut(duration: 0.62).repeatForever(autoreverses: true).delay(delay)) {
                    height = [7, 13, 9].randomElement() ?? 10
                }
            }
    }
}

// MARK: - DropHoverView

/// NSViewRepresentable solo per hover — il drop è gestito da DropContainerView nel panel.
struct DropHoverView: NSViewRepresentable {
    var onEnter: () -> Void
    var onExit:  () -> Void
    @Binding var isDragOver: Bool
    /// Limita la zona di hover: la view copre l'intero panel (sempre a dimensione
    /// espansa), ma in compact solo la striscia del notch deve reagire.
    var isActiveAt: ((NSPoint, NSRect) -> Bool)? = nil

    func makeNSView(context: Context) -> DropHoverNSView {
        let v = DropHoverNSView()
        v.onEnter = onEnter
        v.onExit  = onExit
        v.isActiveAt = isActiveAt
        return v
    }

    func updateNSView(_ nsView: DropHoverNSView, context: Context) {
        nsView.onEnter = onEnter
        nsView.onExit  = onExit
        nsView.isActiveAt = isActiveAt
    }
}

class DropHoverNSView: NSView {
    var onEnter: (() -> Void)?
    var onExit:  (() -> Void)?
    var isActiveAt: ((NSPoint, NSRect) -> Bool)?
    private var trackingArea: NSTrackingArea?
    private var inside = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea { removeTrackingArea(old) }
        let opts: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        let area = NSTrackingArea(rect: bounds, options: opts, owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { evaluate(event) }
    override func mouseMoved(with event: NSEvent)   { evaluate(event) }
    override func mouseExited(with event: NSEvent)  { setInside(false) }

    private func evaluate(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        setInside(isActiveAt?(p, bounds) ?? true)
    }

    private func setInside(_ value: Bool) {
        guard value != inside else { return }
        inside = value
        value ? onEnter?() : onExit?()
    }
}

// MARK: - Notch perimeter progress indicator

struct NotchProgressIndicator: View {
    @ObservedObject var timeline: PlaybackTimeline
    let color: Color
    let border: ArtworkAccent?
    let animated: Bool
    let bottomRadius: CGFloat
    let shapeWidth: CGFloat
    let shapeHeight: CGFloat

    var body: some View {
        if timeline.info.duration > 0 || border != nil {
            PlaybackStroke(info: timeline.info, color: color, radius: bottomRadius,
                           border: border, animated: animated)
                .frame(width: shapeWidth, height: shapeHeight)
                .clipShape(NotchShape(bottomRadius: bottomRadius))
        }
    }
}

// MARK: - NotchShape

/// Shape del notch con bordo superiore piatto e bordi inferiori arrotondati.
/// Il raggio è animabile: l'eventuale undershoot dello spring sotto zero
/// viene clampato in path(in:), quindi nessun flash a raggio 0.
struct NotchShape: Shape {
    /// Raggio degli angoli inferiori. Superiori sempre 0.
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Coordinate SwiftUI: y=0 in alto, y=rect.maxY in basso.
        // Bordo superiore (minY) piatto; bordi inferiori (maxY) arrotondati.
        let r = max(0, min(bottomRadius, rect.height / 2, rect.width / 2))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))          // top-left  (flat)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))        // top-right (flat)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))    // lato destro
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                 tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY),
                 radius: r)                                        // angolo bottom-right
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))   // bordo inferiore
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                 tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r),
                 radius: r)                                        // angolo bottom-left
        p.closeSubpath()
        return p
    }
}


// MARK: - File drop routing

extension Notification.Name {
    static let fileHubConvertDrop = Notification.Name("fileHub.convertDrop")
    static let fileHubBGDrop = Notification.Name("fileHub.bgDrop")
}
