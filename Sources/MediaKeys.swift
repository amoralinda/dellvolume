import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem
import os

enum MediaKey: UInt32, CaseIterable {
    case mute = 1, down, up, dimmer, brighter
    static let volume: Set<MediaKey> = [.mute, .down, .up]
    static let brightness: Set<MediaKey> = [.dimmer, .brighter]

    /// Códigos HID originais: página Consumer e, no brilho, também a página de teclado da Apple.
    var sources: [UInt64] {
        switch self {
        case .mute: [0xC000000E2]
        case .down: [0xC000000EA]
        case .up: [0xC000000E9]
        case .dimmer: [0xFF0100000021, 0xC00000070]
        case .brighter: [0xFF0100000020, 0xC0000006F]
        }
    }
    /// Teclas substitutas: F18, F19, F20 e, no brilho, F16, F17 (F14 e F15 já têm uso no macOS).
    var target: UInt64 {
        switch self {
        case .mute: 0x70000006D
        case .down: 0x70000006E
        case .up: 0x70000006F
        case .dimmer: 0x70000006B
        case .brighter: 0x70000006C
        }
    }
    var keyCode: UInt32 {
        switch self {
        case .mute: UInt32(kVK_F18)
        case .down: UInt32(kVK_F19)
        case .up: UInt32(kVK_F20)
        case .dimmer: UInt32(kVK_F16)
        case .brighter: UInt32(kVK_F17)
        }
    }
}

/// Enquanto ativo, remapeia as teclas de volume e brilho para F16...F20 e as recebe como atalhos globais.
/// Não exige Acessibilidade nem Input Monitoring e não enxerga nenhuma outra tecla.
final class MediaKeys {
    var handler: ((_ key: MediaKey, _ isRepeat: Bool, _ fine: Bool) -> Void)?
    var microphoneHandler: (() -> Void)?
    private(set) var working = false
    private let log = Logger(subsystem: "local.dellvolume", category: "teclas")
    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var hotKeys: [UInt32: EventHotKeyRef] = [:]
    private var microphoneKey: EventHotKeyRef?
    private var repeatTimer: Timer?
    private static let fineFlag: UInt32 = 100
    private static let microphoneID: UInt32 = 200

    init() {
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, ref in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<MediaKeys>.fromOpaque(ref!).takeUnretainedValue()
                .hotKey(id.id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, 2, &specs, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    /// Define quais teclas são do app; as demais ficam com o macOS. Reaplicar é seguro e cobre teclados reconectados.
    func setActive(_ keys: Set<MediaKey>) {
        repeatTimer?.invalidate()
        let mapped = remap(keys)
        for key in MediaKey.allCases {
            for (modifiers, id) in [(UInt32(0), key.rawValue), (UInt32(optionKey | shiftKey), key.rawValue + Self.fineFlag)] {
                if keys.contains(key), hotKeys[id] == nil {
                    var ref: EventHotKeyRef?
                    let r = RegisterEventHotKey(key.keyCode, modifiers, EventHotKeyID(signature: 0x44564F4C, id: id), GetEventDispatcherTarget(), 0, &ref)
                    if r == noErr { hotKeys[id] = ref } else { log.error("atalho \(id) falhou: \(r)") }
                } else if !keys.contains(key), let ref = hotKeys.removeValue(forKey: id) {
                    UnregisterEventHotKey(ref)
                }
            }
        }
        working = mapped && hotKeys.count == keys.count * 2
        log.notice("teclas=\(keys.count) remapeado=\(mapped) atalhos=\(self.hotKeys.count)")
    }

    /// Fn (Globo) + Espaço, que é o que a tecla do gatinho do NuPhy Air75 envia. Não passa por remapeamento.
    func setMicrophoneShortcut(_ on: Bool) {
        if on, microphoneKey == nil {
            let r = RegisterEventHotKey(UInt32(kVK_Space), UInt32(kEventKeyModifierFnMask), EventHotKeyID(signature: 0x44564F4C, id: Self.microphoneID), GetEventDispatcherTarget(), 0, &microphoneKey)
            if r != noErr { log.error("atalho do microfone falhou: \(r)") }
        } else if !on, let ref = microphoneKey {
            UnregisterEventHotKey(ref)
            microphoneKey = nil
        }
    }

    /// Acrescenta ou retira só as nossas trocas, preservando outros remapeamentos.
    private func remap(_ keys: Set<MediaKey>) -> Bool {
        let src = kIOHIDKeyboardModifierMappingSrcKey, dst = kIOHIDKeyboardModifierMappingDstKey
        let prop = kIOHIDUserKeyUsageMapKey as CFString
        let current = IOHIDEventSystemClientCopyProperty(client, prop) as? [[String: NSNumber]] ?? []
        let ours = Set(MediaKey.allCases.map(\.target))
        var map = current.filter { !ours.contains($0[dst]?.uint64Value ?? 0) }
        for key in MediaKey.allCases where keys.contains(key) {
            map += key.sources.map { [src: NSNumber(value: $0), dst: NSNumber(value: key.target)] }
        }
        return IOHIDEventSystemClientSetProperty(client, prop, map as CFArray)
    }

    private func hotKey(_ id: UInt32, pressed: Bool) {
        if id == Self.microphoneID {
            if pressed { microphoneHandler?() }
            return
        }
        repeatTimer?.invalidate()
        let fine = id > Self.fineFlag
        guard pressed, let key = MediaKey(rawValue: fine ? id - Self.fineFlag : id) else { return }
        log.notice("tecla \(id)")
        handler?(key, false, fine)
        guard key != .mute else { return }
        // Atalhos globais não repetem sozinhos ao segurar a tecla.
        let t = Timer(fire: Date().addingTimeInterval(0.4), interval: 0.1, repeats: true) { [weak self] _ in self?.handler?(key, true, fine) }
        repeatTimer = t
        RunLoop.main.add(t, forMode: .common)
    }
}
