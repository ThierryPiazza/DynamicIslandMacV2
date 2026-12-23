import AppKit
import CoreGraphics

struct NotchGeometry {
    let frame: CGRect
    let screen: NSScreen
    /// true = notch fisico dell'housing della fotocamera; false = island virtuale su Mac senza notch
    let hasPhysicalNotch: Bool

    // MARK: - Detection

    /// Restituisce la geometria del notch fisico sullo schermo indicato.
    /// Su Mac senza notch costruisce un rettangolo virtuale centrato in alto.
    static func detect(on screen: NSScreen) -> NotchGeometry {
        let insets = screen.safeAreaInsets
        let screenFrame = screen.frame

        if insets.top > 0 {
            // auxiliaryTopLeftArea/Right = aree menu bar ai lati del notch
            let leftW  = screen.auxiliaryTopLeftArea?.width  ?? 0
            let rightW = screen.auxiliaryTopRightArea?.width ?? 0
            let notchWidth  = screenFrame.width - leftW - rightW
            let notchHeight = insets.top
            let notchX = screenFrame.minX + leftW
            let notchY = screenFrame.maxY - notchHeight
            let frame = CGRect(x: notchX, y: notchY, width: notchWidth, height: notchHeight)
            return NotchGeometry(frame: frame, screen: screen, hasPhysicalNotch: true)
        } else {
            // Island virtuale per Mac senza tacca fisica
            let notchWidth: CGFloat = 200
            let notchHeight: CGFloat = 32
            let notchX = screenFrame.midX - notchWidth / 2
            let notchY = screenFrame.maxY - notchHeight
            let frame = CGRect(x: notchX, y: notchY, width: notchWidth, height: notchHeight)
            return NotchGeometry(frame: frame, screen: screen, hasPhysicalNotch: false)
        }
    }

    /// Le larghezze sono in punti del desktop, già orientati e scalati da macOS.
    /// A parità di larghezza resta il primo in ordine di sistema (principale per primo).
    static func preferredIndex(in displays: [(id: Int?, width: CGFloat)], preferredID: Int) -> Int? {
        if preferredID != 0, let index = displays.firstIndex(where: { $0.id == preferredID }) {
            return index
        }
        return displays.indices.max { displays[$0].width < displays[$1].width }
    }

    static func preferredScreen(in screens: [NSScreen], preferredID: Int) -> NSScreen? {
        let displays = screens.map { (id: $0.islandDisplayID, width: $0.frame.width) }
        return preferredIndex(in: displays, preferredID: preferredID).map { screens[$0] }
    }

    static func detectPreferred() -> NotchGeometry? {
        preferredScreen(in: NSScreen.screens, preferredID: ModuleSettings.shared.preferredDisplayID)
            .map { detect(on: $0) }
    }
}

extension NSScreen {
    var islandDisplayID: Int? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue
    }
}
