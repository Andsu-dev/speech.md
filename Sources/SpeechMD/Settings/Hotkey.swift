import AppKit
import ApplicationServices
import Carbon.HIToolbox
@preconcurrency import CoreGraphics

struct HotkeyBinding: Equatable, Codable {
    var keyCode: UInt32
    var modifiers: UInt

    static let fnKeyCode: UInt32 = 63
    static let fn = HotkeyBinding(keyCode: fnKeyCode, modifiers: 0)

    var isFunctionKey: Bool { keyCode == Self.fnKeyCode }
    var modifierFlags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var isValid: Bool {
        isFunctionKey || !modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty
    }

    var displayString: String {
        if isFunctionKey { return "fn" }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifierFlags.contains($0.0) }.map(\.1).joined() + Self.keyName(for: keyCode)
    }

    private static func keyName(for keyCode: UInt32) -> String {
        if let named = namedKeys[keyCode] { return named }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return OSStatus(-1) }
            return UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                UInt32(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }

    private static let namedKeys: [UInt32: String] = [
        49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]
}

@MainActor
final class GlobalHotkey {
    private static let signature = OSType(0x53504348)

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var tapRetry: Task<Void, Never>?
    private var isFunctionKeyDown = false
    private var onPress: (() -> Void)?
    private var onRelease: (() -> Void)?

    func register(_ binding: HotkeyBinding, onPress: @escaping () -> Void, onRelease: @escaping () -> Void) {
        unregister()
        guard binding.isValid else { return }
        self.onPress = onPress
        self.onRelease = onRelease
        if binding.isFunctionKey {
            if !installTap() { retryTapUntilTrusted() }
            return
        }
        installHandlerIfNeeded()
        var carbon: UInt32 = 0
        let flags = binding.modifierFlags
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        RegisterEventHotKey(binding.keyCode, carbon, EventHotKeyID(signature: Self.signature, id: 1), GetEventDispatcherTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        tapRetry?.cancel()
        tapRetry = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        isFunctionKeyDown = false
    }

    private func retryTapUntilTrusted() {
        tapRetry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if AXIsProcessTrusted(), installTap() { return }
            }
        }
    }

    private func installTap() -> Bool {
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.flagsChanged.rawValue),
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(userInfo).takeUnretainedValue()
                return MainActor.assumeIsolated { hotkey.handleTap(type: type, event: event) }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let isDown = event.flags.contains(.maskSecondaryFn)
        guard event.getIntegerValueField(.keyboardEventKeycode) == Int64(HotkeyBinding.fnKeyCode),
              isDown != isFunctionKeyDown
        else { return Unmanaged.passUnretained(event) }
        isFunctionKeyDown = isDown
        isDown ? onPress?() : onRelease?()
        return nil
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, userData in
                guard let userData else { return noErr }
                let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
                var fired = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &fired
                )
                guard fired.signature == GlobalHotkey.signature, fired.id == 1 else { return OSStatus(eventNotHandledErr) }
                let isRelease = GetEventKind(event) == UInt32(kEventHotKeyReleased)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { isRelease ? hotkey.onRelease?() : hotkey.onPress?() }
                }
                return noErr
            },
            2,
            &eventTypes,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }
}
