import Carbon.HIToolbox

/// A system-wide hotkey (default ⌘⇧Space) that reports both press and release.
/// Carbon hot keys need no Input Monitoring permission and swallow the keystroke,
/// so the focused app never sees the shortcut.
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onPress: () -> Void
    private let onRelease: () -> Void

    /// nil when registration worked; otherwise a reason to show the user.
    private(set) var registrationError: String?

    init(
        keyCode: UInt32 = UInt32(kVK_Space),
        modifiers: UInt32 = UInt32(cmdKey | shiftKey),
        onPress: @escaping () -> Void,
        onRelease: @escaping () -> Void
    ) {
        self.onPress = onPress
        self.onRelease = onRelease

        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                switch Int(GetEventKind(event)) {
                case kEventHotKeyPressed: hotKey.onPress()
                case kEventHotKeyReleased: hotKey.onRelease()
                default: return OSStatus(eventNotHandledErr)
                }
                return noErr
            },
            types.count, &types, context, &handlerRef
        )
        guard installStatus == noErr else {
            registrationError = "Couldn't listen for the shortcut (error \(installStatus))."
            return
        }

        let id = EventHotKeyID(signature: OSType(0x5654_5950) /* 'VTYP' */, id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status == OSStatus(eventHotKeyExistsErr) {
            registrationError = "Another app already uses ⌘⇧Space."
        } else if status != noErr {
            registrationError = "Couldn't register ⌘⇧Space (error \(status))."
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
