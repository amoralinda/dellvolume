import AppKit

/// Brilho do Dell. Em HDR o monitor ignora o comando DDC, mas o macOS controla o brilho; em SDR é o contrário.
final class DellBrightness {
    private typealias CanChange = @convention(c) (UInt32) -> Bool
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private let canChange: CanChange?, get: Get?, set: Set?
    private let lock = NSLock()
    private var pendingDelta = 0
    private var pendingValue: Double?
    /// Brilho de 0 a 1, na thread principal; `nil` = não foi possível ajustar.
    var onChange: ((Double?, _ showHUD: Bool) -> Void)?

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        func load<T>(_ name: String, _ type: T.Type) -> T? { dlsym(h, name).map { unsafeBitCast($0, to: type) } }
        canChange = load("DisplayServicesCanChangeBrightness", CanChange.self)
        get = load("DisplayServicesGetBrightness", Get.self)
        set = load("DisplayServicesSetBrightness", Set.self)
    }

    /// O S3225QC, se estiver conectado e ativo.
    static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).first { CGDisplayVendorNumber($0) == 0x10AC && CGDisplayModelNumber($0) == 0xD1B5 }
    }

    /// Chamar na fila do DDC.
    func read() -> Double? {
        guard let id = Self.display else { return nil }
        var v: Float = 0
        if let canChange, let get, canChange(id) { return get(id, &v) == 0 ? Double(v) : nil }
        return DellDDC.shared.read(.brightness).map { Double($0.current) / 100 }
    }

    func write(_ value: Double) -> Bool {
        guard let id = Self.display else { return false }
        if let canChange, let set, canChange(id) { return set(id, Float(value)) == 0 }
        return DellDDC.shared.write(.brightness, Int((value * 100).rounded()))
    }

    func refresh() {
        DellDDC.queue.async { let v = self.read(); DispatchQueue.main.async { self.onChange?(v, false) } }
    }

    /// Brilho direto, do controle deslizante. Só o último valor de um arrasto é enviado.
    func set(to value: Double) {
        lock.lock(); let idle = pendingValue == nil; pendingValue = min(1, max(1.0 / 64, value)); lock.unlock()
        guard idle else { return }
        DellDDC.queue.async {
            self.lock.lock(); let v = self.pendingValue; self.pendingValue = nil; self.lock.unlock()
            guard let v else { return }
            let ok = self.write(v)
            DispatchQueue.main.async { self.onChange?(ok ? v : nil, false) }
        }
    }

    /// `delta` em níveis de 1/64. Nunca chega a zero, para a tela não apagar.
    func change(by delta: Int) {
        lock.lock(); pendingDelta += delta; lock.unlock()
        DellDDC.queue.async {
            self.lock.lock(); let d = self.pendingDelta; self.pendingDelta = 0; self.lock.unlock()
            guard d != 0 else { return }
            var result: Double?
            if let now = self.read() {
                let target = Double(min(64, max(1, Int((now * 64).rounded()) + d))) / 64
                if self.write(target) { result = target }
            }
            DispatchQueue.main.async { self.onChange?(result, true) }
        }
    }
}
