import AppKit
import IOKit.hidsystem

/// Pisca a luz de Caps Lock do NuPhy Air75, que é a barrinha da esquerda, enquanto o microfone está mudo.
/// É o mesmo comando que o macOS manda ao apertar Caps Lock: nada fica gravado no teclado e nenhuma permissão é pedida.
/// A cor das teclas não é usada porque o Air75 grava cada troca na memória permanente, que se desgasta.
final class KeyboardLight {
    private typealias SetElement = @convention(c) (IOHIDServiceClient, UInt32, UInt32, Int) -> Int32
    /// Função interna do IOKit; se um macOS futuro a retirar, o recurso some do painel.
    private static let setElement = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOHIDServiceClientSetElementValue").map { unsafeBitCast($0, to: SetElement.self) }
    private static var client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    private var blinking: Bool?
    private var timer: Timer?

    static var connected: Bool { setElement != nil && !keyboards().isEmpty }

    /// Na thread principal. A primeira chamada sempre acerta a luz, caso o app tenha caído com ela acesa.
    func set(blinking on: Bool) {
        guard on != blinking else { return }
        blinking = on
        timer?.invalidate()
        timer = nil
        if on { tick(true) } else { Self.reset() }
    }

    /// Mais tempo acesa do que apagada; piscar a diferencia do Caps Lock, que a deixa contínua.
    private func tick(_ lit: Bool) {
        Self.light(lit)
        let t = Timer(timeInterval: lit ? 1.5 : 0.5, repeats: false) { [weak self] _ in self?.tick(!lit) }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Devolve a luz ao estado real do Caps Lock.
    static func reset() { light(CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)) }

    private static func light(_ on: Bool) {
        guard let setElement else { return }
        // Página 0x08 (luzes), uso 0x02 (Caps Lock).
        let done = keyboards().filter { setElement($0, 0x08, 0x02, on ? 1 : 0) == kIOReturnSuccess }
        // Teclado desligado ou religado: procura de novo na próxima vez.
        if done.isEmpty { client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault) }
    }

    private static func keyboards() -> [IOHIDServiceClient] {
        (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []).filter {
            (IOHIDServiceClientCopyProperty($0, kIOHIDProductKey as CFString) as? String)?.contains("Air75") == true
                && IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
        }
    }
}
