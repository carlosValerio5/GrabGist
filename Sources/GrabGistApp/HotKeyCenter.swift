import Carbon.HIToolbox
import SwiftUI

/// System-wide hotkeys through Carbon's RegisterEventHotKey, which works
/// without Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var actions: [UInt32: () -> Void] = [:]
    private var references: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private let signature: OSType = 0x4752_4753 // "GRGS"

    private static let digitKeyCodes: [Int: Int] = [
        0: kVK_ANSI_0, 1: kVK_ANSI_1, 2: kVK_ANSI_2, 3: kVK_ANSI_3, 4: kVK_ANSI_4, 5: kVK_ANSI_5,
        6: kVK_ANSI_6, 7: kVK_ANSI_7, 8: kVK_ANSI_8, 9: kVK_ANSI_9,
    ]
    private var nextID: UInt32 = 1

    /// Registers <modifiers><digit>. Returns false if another app already owns it.
    @discardableResult
    func register(digit: Int, modifiers: HotKeyModifiers, action: @escaping () -> Void) -> Bool {
        guard let keyCode = Self.digitKeyCodes[digit] else { return false }
        return register(keyCode: UInt32(keyCode), modifiers: modifiers.carbonFlags, action: action)
    }

    func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode, modifiers, EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(), 0, &reference
        )
        guard status == noErr, let reference else { return false }
        references.append(reference)
        actions[id] = action
        return true
    }

    func unregisterAll() {
        for reference in references { UnregisterEventHotKey(reference) }
        references = []
        actions = [:]
    }

    fileprivate func fire(_ id: UInt32) {
        actions[id]?()
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey
            )
            guard status == noErr else { return status }
            let id = hotKey.id
            Task { @MainActor in HotKeyCenter.shared.fire(id) }
            return noErr
        }, 1, &eventType, nil, nil)
    }
}

/// Modifier sets offered for the digit shortcuts.
enum HotKeyModifiers: String, CaseIterable, Identifiable {
    case controlShift
    case optionShift
    case controlOption
    case commandShift

    var id: String { rawValue }

    var symbols: String {
        switch self {
        case .controlShift: "⌃⇧"
        case .optionShift: "⌥⇧"
        case .controlOption: "⌃⌥"
        case .commandShift: "⌘⇧"
        }
    }

    var carbonFlags: UInt32 {
        switch self {
        case .controlShift: UInt32(controlKey | shiftKey)
        case .optionShift: UInt32(optionKey | shiftKey)
        case .controlOption: UInt32(controlKey | optionKey)
        case .commandShift: UInt32(cmdKey | shiftKey)
        }
    }

    var eventModifiers: SwiftUI.EventModifiers {
        switch self {
        case .controlShift: [.control, .shift]
        case .optionShift: [.option, .shift]
        case .controlOption: [.control, .option]
        case .commandShift: [.command, .shift]
        }
    }
}
