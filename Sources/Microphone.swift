import CoreAudio
import Foundation

/// Corta o som de todos os microfones no nível do macOS. Os apps continuam com o microfone aberto e recebem silêncio.
/// Só ajusta mudo e volume: não ouve nada e não precisa de permissão.
final class Microphone {
    enum Status: Equatable { case open, muted, failed, none }
    /// Na thread principal. `showHUD` = veio de uma ação do usuário.
    var onChange: ((Status, _ showHUD: Bool) -> Void)?
    private(set) var status = Status.none

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let savedKey = "microphonesBeforeMute"
    private var holding = false                 // o mudo é nosso e deve ser mantido
    private var watched: [AudioDeviceID: AudioObjectPropertyListenerBlock] = [:]
    private var checking = false

    init() {
        // Se o app morreu com o microfone mudo, libera agora.
        Self.restore()
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var a = Self.address(s, kAudioObjectPropertyScopeGlobal)
            AudioObjectAddPropertyListenerBlock(Self.system, &a, .main) { [weak self] _, _ in self?.check() }
        }
        check()
    }

    func toggle() {
        if status == .muted || status == .failed { unmute() } else { mute() }
        onChange?(status, true)
    }

    /// Ao encerrar, ninguém deve ficar com o microfone mudo sem saber.
    func release() { if holding { unmute() } }

    private func mute() {
        holding = true
        check(notify: false)
    }

    private func unmute() {
        holding = false
        Self.restore()
        // Um mudo feito por outro programa também é desfeito: quem apertou quer ser ouvido.
        for d in Self.microphones() { Self.write(d, kAudioDevicePropertyMute, UInt32(0)) }
        check(notify: false)
    }

    /// Reaplica o mudo em microfones novos ou religados por outro app e confere o resultado.
    private func check(notify: Bool = true) {
        let mics = Self.microphones()
        for (id, block) in watched where !mics.contains(id) { listen(id, block, false); watched[id] = nil }
        for id in mics where watched[id] == nil {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
            watched[id] = block
            listen(id, block, true)
        }
        var ok = true
        if holding { for id in mics where !Self.silent(id) { ok = Self.silence(id) && ok } }
        let new: Status
        if mics.isEmpty { new = holding ? .muted : .none }
        else if holding { new = ok ? .muted : .failed }
        else { new = Self.defaultInput().map(Self.silent) == true ? .muted : .open }
        guard new != status else { return }
        status = new
        if notify { onChange?(new, false) }
    }

    /// Junta avisos seguidos e evita disputar sem parar com um app que insista em religar.
    private func changed() {
        guard !checking else { return }
        checking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.checking = false; self.check() }
    }

    private func listen(_ id: AudioDeviceID, _ block: @escaping AudioObjectPropertyListenerBlock, _ on: Bool) {
        for s in [kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar] {
            var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementWildcard)
            if on { AudioObjectAddPropertyListenerBlock(id, &a, .main, block) } else { AudioObjectRemovePropertyListenerBlock(id, &a, .main, block) }
        }
    }

    // MARK: - Aparelhos

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeInput, _ element: UInt32 = 0) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: element)
    }

    /// Entradas físicas. As virtuais ficam de fora: levam som do computador, como o compartilhamento do Teams, ou repetem uma física.
    private static func microphones() -> [AudioDeviceID] {
        list(system, address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)).filter { id in
            let transport: UInt32 = read(id, address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal), 0) ?? 0
            return ![kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate].contains(transport)
                && !list(id, address(kAudioDevicePropertyStreams)).isEmpty
        }
    }

    private static func defaultInput() -> AudioDeviceID? {
        read(system, address(kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal), UInt32(0)).flatMap { $0 == 0 ? nil : $0 }
    }

    /// Canal 0 é o geral; sem ele, cada canal é ajustado.
    private static func elements(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> [UInt32] {
        func settable(_ e: UInt32) -> Bool {
            var a = address(s, kAudioObjectPropertyScopeInput, e), b = DarwinBoolean(false)
            return AudioObjectHasProperty(id, &a) && AudioObjectIsPropertySettable(id, &a, &b) == noErr && b.boolValue
        }
        return settable(0) ? [0] : (1...32).filter(settable)
    }

    private static func silent(_ id: AudioDeviceID) -> Bool {
        let mutes = elements(id, kAudioDevicePropertyMute)
        if !mutes.isEmpty, mutes.allSatisfy({ read(id, address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, $0), UInt32(0)) == 1 }) { return true }
        let volumes = elements(id, kAudioDevicePropertyVolumeScalar)
        return !volumes.isEmpty && volumes.allSatisfy { read(id, address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, $0), Float32(1)) == 0 }
    }

    /// Usa o mudo do aparelho; se não houver, volume zero. Guarda antes o que será devolvido.
    private static func silence(_ id: AudioDeviceID) -> Bool {
        guard let uid = uid(id) else { return false }
        var saved = UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [String: Double]] ?? [:]
        let useMute = !elements(id, kAudioDevicePropertyMute).isEmpty
        if saved[uid] == nil {
            saved[uid] = useMute ? [:] : Dictionary(uniqueKeysWithValues: elements(id, kAudioDevicePropertyVolumeScalar).map {
                (String($0), Double(read(id, address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, $0), Float32(1)) ?? 1))
            })
            UserDefaults.standard.set(saved, forKey: savedKey)
        }
        if useMute { write(id, kAudioDevicePropertyMute, UInt32(1)) } else { write(id, kAudioDevicePropertyVolumeScalar, Float32(0)) }
        return silent(id)
    }

    /// Devolve os microfones que o app silenciou. Os desconectados continuam guardados para quando voltarem.
    static func restore() {
        guard var saved = UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [String: Double]] else { return }
        for id in microphones() {
            guard let uid = uid(id), let volumes = saved.removeValue(forKey: uid) else { continue }
            if volumes.isEmpty { write(id, kAudioDevicePropertyMute, UInt32(0)) }
            for (e, v) in volumes { if let e = UInt32(e) { write(id, address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, e), Float32(v)) } }
        }
        if saved.isEmpty { UserDefaults.standard.removeObject(forKey: savedKey) } else { UserDefaults.standard.set(saved, forKey: savedKey) }
    }

    private static func uid(_ id: AudioDeviceID) -> String? {
        let ref: Unmanaged<CFString>?? = read(id, address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal), nil as Unmanaged<CFString>?)
        return (ref ?? nil)?.takeRetainedValue() as String?
    }

    private static func write<T>(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector, _ value: T) {
        for e in elements(id, s) { write(id, address(s, kAudioObjectPropertyScopeInput, e), value) }
    }
    private static func write<T>(_ id: AudioDeviceID, _ a: AudioObjectPropertyAddress, _ value: T) {
        var a = a
        withUnsafeBytes(of: value) { _ = AudioObjectSetPropertyData(id, &a, 0, nil, UInt32($0.count), $0.baseAddress!) }
    }
    private static func read<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = a, value = initial, size = UInt32(MemoryLayout<T>.size)
        let r = withUnsafeMutableBytes(of: &value) { AudioObjectHasProperty(id, &a) ? AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0.baseAddress!) : -1 }
        return r == noErr ? value : nil
    }
    private static func list(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var a = a, size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / 4)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &out) == noErr ? out : []
    }
}
