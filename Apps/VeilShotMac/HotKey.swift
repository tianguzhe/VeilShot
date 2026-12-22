import Carbon
import SwiftUI

@MainActor
final class HotKey {
    static let shared = HotKey()
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var open: (() -> Void)?

    func install(_ action: @escaping () -> Void) -> Bool {
        open = action
        if hotKey != nil { return true }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x5645_494C else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in HotKey.shared.open?() }
                return noErr
            }, 1, &event, nil, &handler)
            guard result == noErr else { return false }
        }
        return RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x5645_494C, id: 1), GetApplicationEventTarget(), 0, &hotKey) == noErr
    }
}
