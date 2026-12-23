import AudioToolbox
import CoreAudio
import Foundation

struct OutputLevel { var volume: Double; var muted: Bool }

/// Acompanha a saída de som padrão e o último volume ouvido fora do Dell.
final class AudioOutput {
    /// Modelo do monitor em uso. Guardado porque, ao acordar, o som pode voltar antes da imagem.
    static var dellName = UserDefaults.standard.string(forKey: "model") ?? "S3225QC" {
        didSet { if dellName != oldValue { UserDefaults.standard.set(dellName, forKey: "model") } }
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    /// Saídas que duram menos que isso são passagens automáticas do macOS, não escolha do usuário.
    private static let settle: TimeInterval = 1

    var onChange: (() -> Void)?
    private(set) var name = ""
    var isDell: Bool { name.contains(Self.dellName) }

    private var device = AudioDeviceID(0)
    private var since = Date()
    private var level: OutputLevel?          // da saída atual, guardado porque o aparelho pode sumir ao desconectar
    private var touched = false              // o usuário mexeu no volume da saída atual
    private var heard: OutputLevel?          // último volume de uma saída realmente usada fora do Dell
    private var dellVanished = false         // o Dell sumiu (repouso/desligado) em vez de ser trocado
    private var carry: OutputLevel?
    private var levelListener: AudioObjectPropertyListenerBlock?

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let levelAddresses = [address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput),
                                         address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)]

    init() {
        update()
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(Self.system, &a, .main) { [weak self] _, _ in
            self?.update()
            self?.onChange?()
        }
        a = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(Self.system, &a, .main) { [weak self] _, _ in
            guard let self, !Self.dellPresent() else { return }
            // Cobre a ordem inversa: a saída muda primeiro e o Dell some logo depois.
            if self.isDell || Date().timeIntervalSince(self.since) < 3 { self.dellVanished = true }
        }
    }

    /// Volume a aplicar ao Dell nesta entrada; só é devolvido uma vez.
    func takeCarry() -> OutputLevel? { defer { carry = nil }; return carry }

    private func update() {
        let new: AudioDeviceID = Self.get(Self.system, Self.address(kAudioHardwarePropertyDefaultOutputDevice), 0) ?? 0
        guard new != device else { return }
        let wasDell = isDell
        if wasDell {
            dellVanished = dellVanished || !Self.dellPresent()
        } else if device != 0, touched || Date().timeIntervalSince(since) >= Self.settle {
            // Se o Dell só estava em repouso e ninguém mexeu no volume, o Dell mantém o dele.
            heard = dellVanished && !touched ? nil : level
        }
        removeLevelListener()
        device = new
        since = Date()
        touched = false
        name = Self.name(of: new)
        level = Self.level(of: new)
        if isDell {
            carry = heard
            heard = nil
            dellVanished = false
        } else {
            if !wasDell { dellVanished = false }
            addLevelListener()
        }
    }

    private func addLevelListener() {
        let id = device
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.device == id, let l = Self.level(of: id) else { return }
            self.level = l
            if Date().timeIntervalSince(self.since) >= Self.settle { self.touched = true }
        }
        levelListener = block
        for var a in Self.levelAddresses { AudioObjectAddPropertyListenerBlock(id, &a, .main, block) }
    }

    private func removeLevelListener() {
        guard let block = levelListener else { return }
        for var a in Self.levelAddresses { AudioObjectRemovePropertyListenerBlock(device, &a, .main, block) }
        levelListener = nil
    }

    private static func get<T>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = address, value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// `nil` para saídas sem volume controlável.
    private static func level(of id: AudioDeviceID) -> OutputLevel? {
        guard let v: Float32 = get(id, levelAddresses[0], 0) else { return nil }
        let m: UInt32 = get(id, levelAddresses[1], 0) ?? 0
        return OutputLevel(volume: Double(v), muted: m != 0)
    }

    private static func name(of id: AudioDeviceID) -> String {
        let ref: Unmanaged<CFString>?? = get(id, address(kAudioObjectPropertyName), nil as Unmanaged<CFString>?)
        return (ref ?? nil)?.takeRetainedValue() as String? ?? ""
    }

    private static func dellPresent() -> Bool {
        var a = address(kAudioHardwarePropertyDevices), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return false }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return false }
        return ids.contains { name(of: $0).contains(dellName) }
    }
}
