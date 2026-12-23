import Foundation

/// `volume` é o valor atual ou, no mudo, o valor que será restaurado.
struct DellState: Equatable { var volume: Int; var muted: Bool }

/// Volume e mudo do Dell. Toques rápidos são somados para não enfileirar comandos DDC lentos.
/// O S3225QC ignora o comando DDC de mudo (0x8D), então o mudo é volume 0 com o valor anterior guardado.
final class DellVolume {
    /// Mesma escala do macOS: 16 barrinhas, divididas em 4 com Option+Shift.
    static let levels = 64
    static func level(_ volume: Int) -> Int { Int((Double(volume) * 64 / 100).rounded()) }
    static func volume(_ level: Int) -> Int { Int((Double(min(64, max(0, level))) * 100 / 64).rounded()) }

    private let ddc = DellDDC.shared
    private let queue = DellDDC.queue
    private let lock = NSLock()
    private var pendingDelta = 0
    private var pendingVolume: Int?
    private var state: DellState?
    private var lastSync = Date.distantPast
    /// Chamado na thread principal. `nil` = monitor não respondeu. `showHUD` = veio de uma ação do usuário.
    var onChange: ((DellState?, _ showHUD: Bool) -> Void)?

    /// Persistido para o volume poder ser restaurado mesmo se o app for encerrado no mudo.
    private var mutedFrom: Int? {
        get { UserDefaults.standard.object(forKey: "mutedFrom") as? Int }
        set { UserDefaults.standard.set(newValue, forKey: "mutedFrom") }
    }

    private func notify(_ s: DellState?, hud: Bool) {
        DispatchQueue.main.async { self.onChange?(s, hud) }
    }

    /// Relê o monitor quando o valor guardado é antigo, pois os botões do próprio Dell podem tê-lo mudado.
    private func sync(force: Bool = false) -> DellState? {
        if !force, let state, Date().timeIntervalSince(lastSync) < 3 { return state }
        guard let v = ddc.read(.volume)?.current else { state = nil; return nil }
        if v > 0 { mutedFrom = nil }
        state = mutedFrom.map { DellState(volume: $0, muted: true) } ?? DellState(volume: v, muted: false)
        lastSync = Date()
        return state
    }

    func refresh() { queue.async { self.notify(self.sync(force: true), hud: false) } }

    /// Aplica o volume que estava sendo ouvido em outra saída.
    func adopt(_ l: OutputLevel) {
        queue.async { self.apply(DellState(volume: min(100, max(0, Int((l.volume * 100).rounded()))), muted: l.muted), hud: false) }
    }

    /// Volume direto, do controle deslizante. Só o último valor de um arrasto é enviado.
    func set(_ volume: Int) {
        lock.lock(); let idle = pendingVolume == nil; pendingVolume = min(100, max(0, volume)); lock.unlock()
        guard idle else { return }
        queue.async {
            self.lock.lock(); let v = self.pendingVolume; self.pendingVolume = nil; self.lock.unlock()
            if let v { self.apply(DellState(volume: v, muted: false), hud: false) }
        }
    }

    /// `delta` em níveis de 1/64.
    func change(by delta: Int) {
        lock.lock(); pendingDelta += delta; lock.unlock()
        queue.async {
            self.lock.lock(); let d = self.pendingDelta; self.pendingDelta = 0; self.lock.unlock()
            guard d != 0 else { return }
            guard let s = self.sync() else { return self.notify(nil, hud: true) }
            // Diminuir não tira do mudo; aumentar tira.
            if s.muted && d < 0 { return self.notify(s, hud: true) }
            self.apply(DellState(volume: Self.volume(Self.level(s.volume) + d), muted: false))
        }
    }

    func toggleMute(hud: Bool = true) {
        queue.async {
            guard let s = self.sync() else { return self.notify(nil, hud: hud) }
            self.apply(DellState(volume: s.volume, muted: !s.muted), hud: hud)
        }
    }

    private func apply(_ s: DellState, hud: Bool = true) {
        // Ao silenciar, guarda antes de escrever; ao restaurar, só esquece o valor se a escrita der certo.
        if s.muted { mutedFrom = s.volume }
        let ok = ddc.write(.volume, s.muted ? 0 : s.volume)
        if ok, !s.muted { mutedFrom = nil }
        state = ok ? s : nil
        lastSync = Date()
        notify(state, hud: hud)
    }
}
