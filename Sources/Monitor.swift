import AppKit

/// Um Dell que o app pode controlar, com o nome dado pelo macOS e só os ajustes que ele aceita.
struct Monitor: Equatable {
    static let dellVendor: UInt32 = 0x10AC
    /// S3225QC, o único modelo testado. Os demais Dell só entram se provarem usar os mesmos códigos.
    static let referenceProduct: UInt32 = 0xD1B5

    var id: CGDirectDisplayID
    var product: UInt32
    var model: String
    var features: Set<VCP>

    /// Bytes 8...11 do EDID: fabricante e produto.
    var edid: [UInt8] { [0x10, 0xAC, UInt8(product & 0xFF), UInt8(product >> 8 & 0xFF)] }

    /// Compara o que o monitor declara com o que o app sabe usar.
    /// Nos códigos padrão, exige a escala de 0 a 100; nos da Dell, exige todos os valores conhecidos.
    static func compatible(capabilities: String, max: (VCP) -> Int?) -> Set<VCP> {
        let declared = parse(capabilities)
        return Set(VCP.allCases.filter { code in
            guard let values = declared[code.rawValue] else { return false }
            return code.values.isEmpty ? max(code) == 100 : values.isSuperset(of: code.values)
        })
    }

    /// Lê o trecho `vcp(10 12 69(20 22) …)`: código e, entre parênteses, os valores aceitos.
    static func parse(_ capabilities: String) -> [UInt8: Set<Int>] {
        guard let start = capabilities.range(of: "vcp(") else { return [:] }
        var out: [UInt8: Set<Int>] = [:], depth = 1, token = "", last: UInt8?
        func flush() {
            var t = Substring(token); token = ""
            if depth == 1 {
                while t.count >= 2 { if let c = UInt8(t.prefix(2), radix: 16) { out[c] = out[c] ?? []; last = c }; t = t.dropFirst(2) }
            } else if let last, let v = Int(t, radix: 16) { out[last]?.insert(v) }
        }
        for ch in capabilities[start.upperBound...] {
            switch ch {
            case "(": flush(); depth += 1
            case ")": flush(); depth -= 1
            case " ": flush()
            default: token.append(ch)
            }
            if depth == 0 { break }
        }
        return out
    }
}

/// Procura o monitor sempre que as telas mudam. Sem um Dell compatível, o app não controla nada.
final class MonitorFinder {
    enum State: Equatable {
        case none(other: String?)
        case checking(String)
        case incompatible(String)
        case ready(Monitor)
    }
    /// Na thread principal.
    var onChange: (() -> Void)?
    private(set) var state = State.none(other: nil) {
        didSet {
            guard state != oldValue else { return }
            let m = monitor
            Self.lock.lock(); Self._current = m; Self.lock.unlock()
            DellDDC.queue.async { DellDDC.shared.target = m?.edid }
            onChange?()
        }
    }
    var monitor: Monitor? { if case .ready(let m) = state { m } else { nil } }

    private static let lock = NSLock()
    private static var _current: Monitor?
    /// O monitor em uso, de qualquer thread.
    static var current: Monitor? { lock.lock(); defer { lock.unlock() }; return _current }

    private var known: [UInt32: Set<VCP>] = [Monitor.referenceProduct: Set(VCP.allCases)]
    private var generation = 0

    func refresh() {
        generation += 1
        let screens = Self.screens()
        let dells = screens.filter { CGDisplayVendorNumber($0.id) == Monitor.dellVendor }.map {
            Monitor(id: $0.id, product: CGDisplayModelNumber($0.id), model: $0.name, features: [])
        }
        // Já conhecidos primeiro, com o S3225QC na frente.
        let ready = dells.filter { known[$0.product]?.isEmpty == false }
        if var m = ready.first(where: { $0.product == Monitor.referenceProduct }) ?? ready.first {
            m.features = known[m.product]!
            state = .ready(m)
            return
        }
        guard let first = dells.first else { state = .none(other: screens.first?.name); return }
        let unknown = dells.filter { known[$0.product] == nil }
        guard !unknown.isEmpty else { state = .incompatible(first.model); return }
        state = .checking(unknown[0].model)
        probe(unknown, first.model, generation, tries: 3)
    }

    /// Só lê: nenhum ajuste é escrito durante a verificação.
    private func probe(_ list: [Monitor], _ name: String, _ gen: Int, tries: Int) {
        DellDDC.queue.async {
            let ddc = DellDDC.shared
            var found: [UInt32: Set<VCP>] = [:]
            for m in list {
                ddc.target = m.edid
                guard let caps = ddc.capabilities() else { continue }
                found[m.product] = Monitor.compatible(capabilities: caps) { ddc.read($0)?.max }
            }
            ddc.target = nil
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.known.merge(found) { $1 }
                if found.count == list.count || found.values.contains(where: { !$0.isEmpty }) { return self.refresh() }
                // Um monitor que acabou de acordar pode demorar a responder.
                guard tries > 1 else { self.state = .incompatible(name); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    if gen == self.generation { self.probe(list, name, gen, tries: tries - 1) }
                }
            }
        }
    }

    /// Telas externas ativas, com o nome que o macOS mostra ("DELL S3225QC" vira "S3225QC").
    private static func screens() -> [(id: CGDirectDisplayID, name: String)] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [] }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return ids.prefix(Int(n)).filter { CGDisplayIsBuiltin($0) == 0 }.map { id in
            let full = NSScreen.screens.first { $0.deviceDescription[key] as? CGDirectDisplayID == id }?.localizedName ?? ""
            return (id, clean(full))
        }
    }

    static func clean(_ name: String) -> String {
        name.replacingOccurrences(of: #"^dell\s+|\s+\(\d+\)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
}
