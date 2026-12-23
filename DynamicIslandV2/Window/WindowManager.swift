import AppKit
import Combine

@MainActor
class WindowManager {
    private var panel: NotchPanel?
    let notchState        = NotchState()
    let nowPlayingMonitor = NowPlayingMonitor()
    let shelf             = ShelfManager.shared
    let clipboard         = ClipboardMonitor()
    let notes = NotesStore()
    lazy var activities = CompactActivityController(shelf: shelf)

    private let dragProximity      = DragProximityMonitor()
    private let settings           = ModuleSettings.shared
    private let hotkey             = HotkeyManager()
    private let automaticVisibility = AutomaticVisibility()
    private var manuallyHidden = false
    private var automaticallyHidden = false
    private var revealedDuringFullScreen = false
    /// Auto-chiusura dell'island 5s dopo l'apertura via hotkey.
    private var hotkeyCollapseTask: DispatchWorkItem?

    // Monitor per togglare ignoresMouseEvents: il panel resta sempre alla dimensione
    // espansa, quindi in compact la zona trasparente sotto il notch catturerebbe i click
    // (e ruberebbe il focus all'app sottostante). Quando il mouse è fuori dalla striscia
    // attiva la finestra ignora del tutto gli eventi → la hitbox fantasma sparisce.
    private var mouseMoveGlobalMonitor: Any?
    private var mouseMoveLocalMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    // Monitor globale per swipe a due dita sul notch compatto
    private var scrollMonitor: Any?
    private var swipeAccumulated: CGFloat = 0
    private var swipeFired = false
    private var scrollBelongsToActionFiles = false
    private var swipeVerticalAccumulated: CGFloat = 0
    private enum SwipeAxis { case horizontal, vertical }
    private var swipeAxis: SwipeAxis?

    deinit {
        hotkeyCollapseTask?.cancel()
        [mouseMoveGlobalMonitor, mouseMoveLocalMonitor, scrollMonitor]
            .compactMap { $0 }.forEach(NSEvent.removeMonitor)
    }

    func show() {
        guard let geometry = NotchGeometry.detectPreferred() else { return }
        notchState.updateGeometry(geometry)

        let p = NotchPanel(geometry: geometry, notchState: notchState,
                           nowPlaying: nowPlayingMonitor, shelf: shelf, clipboard: clipboard,
                           notes: notes, activities: activities)
        p.orderFrontRegardless()
        panel = p

        // Il panel non viene mai ridimensionato all'apertura/chiusura: resta alla
        // dimensione espansa e SwiftUI anima la forma nera al suo interno.
        setupDragProximity()
        observeScreenChanges()
        setupCompactSwipe()
        observeAppActivation()
        setupHitboxTracking()
        FileBrowserModel.shared.$choosingFolder
            .receive(on: DispatchQueue.main)
            .sink { [weak self] choosing in
                self?.notchState.isFileDialogActive = choosing
            }.store(in: &cancellables)
        setupHotkey()
        automaticVisibility.start(state: notchState, settings: settings) { [weak self] hidden in
            guard let self else { return }
            self.automaticallyHidden = hidden
            if !hidden { self.revealedDuringFullScreen = false }
            self.updateVisibility()
        }
        observeDisplayPreference()
    }

    // MARK: - Scorciatoie globali

    private func setupHotkey() {
        hotkey.onActivate = { [weak self] action in
            guard let self else { return }
            self.hotkeyCollapseTask?.cancel()
            switch action {
            case .expansion:
                self.toggleExpansion()
            case .visibility:
                if self.automaticallyHidden {
                    self.revealedDuringFullScreen = self.notchState.isSuspended
                    self.manuallyHidden = false
                } else {
                    self.manuallyHidden.toggle()
                }
                self.updateVisibility()
            }
        }
        settings.$expansionHotkeyEnabled.combineLatest(settings.$visibilityHotkeyEnabled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] expansion, visibility in
                guard let self else { return }
                var enabled: Set<IslandHotkey> = []
                if expansion { enabled.insert(.expansion) }
                if visibility { enabled.insert(.visibility) }
                let unavailable = self.hotkey.configure(enabled)
                self.settings.unavailableHotkeys = unavailable
                // Evita di lasciare l'Island nascosta senza un comando per ripristinarla.
                if !visibility || unavailable.contains(.visibility) {
                    self.manuallyHidden = false
                    self.revealedDuringFullScreen = false
                    self.updateVisibility()
                }
            }
            .store(in: &cancellables)
    }

    private func toggleExpansion() {
        guard !notchState.isSuspended else { return }
        if notchState.displayState.isExpanded {
            notchState.collapse()
            return
        }
        if settings.showsCompactActivity(musicPlaying: nowPlayingMonitor.info.isActivelyPlaying) {
            activities.openCurrent(in: notchState)
        } else {
            notchState.expand()
        }
        let task = DispatchWorkItem { [weak self] in
            self?.notchState.collapseIfNotHovered()
        }
        hotkeyCollapseTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: task)
    }

    private func updateVisibility() {
        let suspended = manuallyHidden || (automaticallyHidden && !revealedDuringFullScreen)
        guard let panel, notchState.isSuspended != suspended else { return }
        notchState.isSuspended = suspended
        if suspended {
            hotkeyCollapseTask?.cancel()
            dragProximity.stop()
            resetSwipe()
            scrollBelongsToActionFiles = false
            notchState.isDragging = false
            notchState.collapse()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        } else {
            dragProximity.start()
            updateMouseInteractivity()
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Schermo preferito

    private func observeDisplayPreference() {
        settings.$preferredDisplayID
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.repositionPanel() }
            .store(in: &cancellables)
    }

    // MARK: - Hitbox dinamica (ignoresMouseEvents)

    private func setupHitboxTracking() {
        // Global: eventi destinati ad altre app (mouse fuori dal nostro panel,
        // o panel in modalità ignoresMouseEvents). Local: eventi nel nostro panel.
        mouseMoveGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.updateMouseInteractivity()
        }
        mouseMoveLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.updateMouseInteractivity()
            return event
        }
        // Riallinea subito la hitbox quando lo stato cambia (expand/collapse),
        // senza attendere il prossimo movimento del mouse.
        notchState.$displayState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateMouseInteractivity() }
            .store(in: &cancellables)
        notchState.$isChoosingShelfDestination
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateMouseInteractivity() }
            .store(in: &cancellables)
        notchState.$compactInteractionRect
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateMouseInteractivity() }
            .store(in: &cancellables)
        updateMouseInteractivity()
    }

    private func updateMouseInteractivity() {
        guard !notchState.isSuspended, let p = panel else { return }
        // File access can trigger macOS permission dialogs; never cover them with a screen-saver-level window.
        if !notchState.isDragging {
            let level: NSWindow.Level = notchState.displayState == .expanded(tab: .files) ? .floating : .screenSaver
            if p.level != level { p.level = level }
        }

        // Durante drag il panel deve ricevere tutti gli eventi (drop target).
        if notchState.isDragging {
            if p.ignoresMouseEvents { p.ignoresMouseEvents = false }
            return
        }

        let inside = notchState.interactionShape(in: p.frame).contains(NSEvent.mouseLocation)
        if p.ignoresMouseEvents == inside {
            p.ignoresMouseEvents = !inside
        }
    }

    private func setupDragProximity() {
        dragProximity.targetFrame = { [weak self] in self?.panel?.frame }
        dragProximity.isAlreadyExpanded = { [weak self] in
            self?.notchState.displayState.isExpanded ?? false
        }
        dragProximity.onDragNearNotch = { [weak self] in
            guard self?.notchState.isSuspended == false else { return }
            // Il drag manager di macOS cerca destinazioni solo in finestre SOTTO
            // kCGDraggingWindowLevel (500). Abbassiamo il livello temporaneamente
            // così il nostro panel viene trovato come drop target.
            self?.panel?.level = NSWindow.Level(rawValue: 200)
            // Il panel deve ricevere eventi per essere trovato come drop target
            self?.panel?.ignoresMouseEvents = false
            self?.notchState.isDragging = true
            self?.notchState.showDropZone()
        }
        dragProximity.onDragEnded = { [weak self] in
            self?.notchState.isDragging = false
            self?.notchState.collapseIfNotHovered()
            // Ripristina il livello originale dopo che performDragOperation è terminato
            self?.panel?.level = .screenSaver
            self?.updateMouseInteractivity()
        }
        dragProximity.start()
    }

    // MARK: - Two-finger swipe on compact notch

    private func setupCompactSwipe() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleScrollEvent(event)
            return event   // propaga sempre l'evento
        }
    }

    private func handleScrollEvent(_ event: NSEvent) {
        guard !notchState.isSuspended else { return }
        // Solo gesti trackpad (phase settato); ignora mouse wheel fisico
        guard event.phase != [] else { return }

        if event.phase.contains(.began) {
            resetSwipe()
            scrollBelongsToActionFiles = false
        }
        // Once the file list owns a gesture, keep ownership until the next gesture,
        // even if the pointer leaves the list. The monitor still forwards events.
        if notchState.displayState == .expanded(tab: .shelf),
           shelf.showsActions, shelf.isHoveringActionFiles {
            scrollBelongsToActionFiles = true
        }
        if scrollBelongsToActionFiles {
            resetSwipe()
            return
        }

        let state = notchState.displayState
        if state == .compact, settings.showsCompactActivity(musicPlaying: nowPlayingMonitor.info.isActivelyPlaying), activities.current != nil {
            resetSwipe()
            return
        }

        // Gestures attive solo in compact o expanded; ignora HUD
        guard state == .compact || state.isExpanded else {
            resetSwipe(); return
        }

        // Il cursore deve essere nella zona attiva. Il panel è sempre alla dimensione
        // espansa, quindi in compact NON basta "dentro il frame": serve la fascia del notch.
        guard let p = panel,
              notchState.interactionShape(in: p.frame).contains(NSEvent.mouseLocation) else {
            resetSwipe(); return
        }

        // Fine gesto → reset
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            resetSwipe(); return
        }

        guard !swipeFired else { return }
        swipeAccumulated += event.scrollingDeltaX
        swipeVerticalAccumulated += event.scrollingDeltaY

        // Blocca l’asse per l’intero gesto: lo scroll verticale di testo e file non
        // deve diventare un cambio tab per una piccola deriva laterale.
        if swipeAxis == nil {
            let horizontal = abs(swipeAccumulated)
            let vertical = abs(swipeVerticalAccumulated)
            if horizontal >= 6, horizontal > vertical * 1.2 {
                swipeAxis = .horizontal
            } else if vertical >= 6, vertical > horizontal * 1.2 {
                swipeAxis = .vertical
            }
        }
        guard swipeAxis == .horizontal else { return }

        let threshold: CGFloat = 35
        guard abs(swipeAccumulated) > threshold else { return }
        let direction: SwipeDirection = swipeAccumulated > 0 ? .left : .right
        swipeFired = true
        DispatchQueue.main.async {
            guard !self.notchState.isSuspended else { return }
            if case .compact = self.notchState.displayState {
                self.notchState.lastSwipe = direction
                if direction == .left { self.nowPlayingMonitor.prevTrack() }
                else { self.nowPlayingMonitor.nextTrack() }
            } else {
                self.notchState.switchToAdjacentTab(direction: direction)
            }
        }
    }

    private func resetSwipe() {
        swipeAccumulated = 0
        swipeVerticalAccumulated = 0
        swipeAxis = nil
        swipeFired = false
    }

    private func observeScreenChanges() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.repositionPanel() }
            .store(in: &cancellables)
    }

    // MARK: - Auto-collapse quando un'altra app diventa attiva

    private func observeAppActivation() {
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
                if let state = self?.notchState, state.displayState == .expanded(tab: .files),
                   state.isFileDialogActive { return }
                self?.notchState.collapse()
            }.store(in: &cancellables)
    }

    private func repositionPanel() {
        guard let geometry = NotchGeometry.detectPreferred(), let p = panel else { return }
        notchState.updateGeometry(geometry)
        // Sposta il panel sullo schermo giusto e aggiorna la geometria
        p.setFrame(notchState.currentFrame(for: geometry), display: true)
        updateMouseInteractivity()
    }
}
