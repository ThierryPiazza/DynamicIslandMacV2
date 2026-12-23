import Carbon
import AppKit

enum IslandHotkey: UInt32, CaseIterable {
    case expansion = 1
    case visibility = 2

    private static let signature = OSType(0x444E4948) // "DNIH"
    var eventID: EventHotKeyID { EventHotKeyID(signature: Self.signature, id: rawValue) }
    var modifiers: UInt32 {
        UInt32(controlKey | (self == .expansion ? optionKey : cmdKey))
    }

    init?(eventID: EventHotKeyID) {
        guard eventID.signature == Self.signature else { return nil }
        self.init(rawValue: eventID.id)
    }
}

/// Un solo gestore Carbon per le due combinazioni globali, senza permessi di accessibilità.
final class HotkeyManager {
    var onActivate: ((IslandHotkey) -> Void)?
    private var registrations: [IslandHotkey: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?

    /// Mantiene attive le scorciatoie già registrate anche se l'altra è occupata.
    func configure(_ enabled: Set<IslandHotkey>) -> Set<IslandHotkey> {
        for action in IslandHotkey.allCases where !enabled.contains(action) {
            if let ref = registrations.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        }
        if !enabled.isEmpty && handlerRef == nil && !installHandler() { return enabled }

        for action in enabled where registrations[action] == nil {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(kVK_Space), action.modifiers, action.eventID,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr { registrations[action] = ref }
        }
        if registrations.isEmpty, let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        return enabled.subtracting(registrations.keys)
    }

    private func installHandler() -> Bool {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let action = IslandHotkey(eventID: id) else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { [weak manager] in
                guard let manager, manager.registrations[action] != nil else { return }
                manager.onActivate?(action)
            }
            return noErr
        }, 1, &eventType, selfPtr, &handlerRef) == noErr
    }

    deinit { _ = configure([]) }
}
