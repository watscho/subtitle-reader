import Carbon

final class ReplayHotKey {
    static let label = "⌃⇧R"
    private static let identifier = EventHotKeyID(signature: 0x53554252, id: 1)
    private let action: @MainActor () -> Void
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?

    @MainActor
    init?(action: @escaping @MainActor () -> Void) {
        self.action = action
        guard let target = GetEventDispatcherTarget() else { return nil }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == ReplayHotKey.identifier.signature,
                  key.id == ReplayHotKey.identifier.id else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<ReplayHotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak hotKey] in hotKey?.action() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return nil }

        let modifiers = UInt32(controlKey | shiftKey)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_R), modifiers, Self.identifier, target,
                                  OptionBits(kEventHotKeyNoOptions), &registration) == noErr,
              registration != nil else {
            return nil
        }
    }

    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
