import Carbon
import Foundation
import GridDrawCore

@MainActor
final class HotkeyCenter {
    enum Action: UInt32 { case draw = 1, apply, undo }

    var onPress: ((Action, HotkeyChord) -> Void)?
    private var registrations: [Action: (ref: EventHotKeyRef, chord: HotkeyChord)] = [:]
    private var handlerRef: EventHandlerRef?
    private let signature: OSType = 0x47524457 // GRDW

    func start(draw: HotkeyChord, apply: HotkeyChord) -> String? {
        stop()
        installHandler()
        guard handlerRef != nil else { return "Couldn’t start global shortcuts. Try restarting GridDraw." }
        var warnings: [String] = []
        let shortcuts: [(Action, HotkeyChord)] = [(.undo, .undoDefault), (.draw, draw), (.apply, apply)]
        for (action, chord) in shortcuts {
            if let warning = replace(action, with: chord) { warnings.append(warning) }
        }
        return warnings.isEmpty ? nil : warnings.joined(separator: "\n")
    }

    /// Change only one binding. A rejected chord must never take the other
    /// actions offline or leave the previous working binding unregistered.
    func replace(_ action: Action, with chord: HotkeyChord) -> String? {
        guard chord.hasRequiredModifiers else {
            return "Use ⌘, ⌥ or ⌃ with the key, or choose F1–F20."
        }
        guard !registrations.contains(where: { $0.key != action && $0.value.chord == chord }) else {
            return "\(chord.displayString) is already used by GridDraw. Choose another shortcut."
        }
        guard handlerRef != nil else { return "Global shortcuts are unavailable. Try restarting GridDraw." }
        let old = registrations[action]
        if let old {
            if old.chord == chord { return nil }
            guard UnregisterEventHotKey(old.ref) == noErr else {
                return "Couldn’t change \(old.chord.displayString). Try restarting GridDraw."
            }
            registrations.removeValue(forKey: action)
        }
        let status = register(chord, for: action)
        if registrations[action] != nil { return nil }
        if let old {
            _ = register(old.chord, for: action)
            if registrations[action] == nil {
                return "Both \(chord.displayString) and \(old.chord.displayString) are unavailable. Choose another shortcut."
            }
        }
        return "\(chord.displayString) is unavailable (macOS error \(status)). Check for conflicts or choose another shortcut."
    }

    func stop() {
        for binding in registrations.values { UnregisterEventHotKey(binding.ref) }
        registrations.removeAll()
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
    }

    private func installHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            let id = hotKeyID.id
            DispatchQueue.main.async {
                guard let action = HotkeyCenter.Action(rawValue: id), let binding = center.registrations[action] else { return }
                center.onPress?(action, binding.chord)
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
    }

    private func register(_ chord: HotkeyChord, for action: Action) -> OSStatus {
        var modifiers: UInt32 = 0
        if chord.command { modifiers |= UInt32(cmdKey) }
        if chord.option { modifiers |= UInt32(optionKey) }
        if chord.control { modifiers |= UInt32(controlKey) }
        if chord.shift { modifiers |= UInt32(shiftKey) }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
        let status = RegisterEventHotKey(chord.keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { registrations[action] = (ref, chord) }
        return status
    }
}
