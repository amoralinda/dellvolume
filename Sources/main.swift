// DellVolume: teclas de volume, mudo e brilho para o Dell S3225QC e outros Dell com os mesmos códigos.
// Solicitante: Paulo | Data: 2026-12-23
// Referência: ISO/IEC 27001 A.9 (privilégio mínimo: só teclas de mídia, sem rede)
import AppKit
import ServiceManagement

/// Exercita a mesma lógica das teclas no monitor real e devolve o volume inicial.
func selfTest() -> Bool {
    let finder = MonitorFinder()
    finder.refresh()
    while case .checking = finder.state { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    guard let m = finder.monitor else { print("FAIL: no compatible monitor (\(finder.state))"); return false }
    print("monitor: \(m.model), codes \(m.features.map { String($0.rawValue, radix: 16, uppercase: true) }.sorted())")
    guard m.features.isSuperset(of: [.volume, .brightness]) else { print("FAIL: volume or brightness not supported"); return false }
    let raw = DellDDC(), dell = DellVolume()
    raw.target = m.edid
    guard let v = raw.read(.volume)?.current else { print("FAIL: the monitor did not respond"); return false }
    guard v >= 2 else { print("Volume is 0 or muted: turn it up and try again"); return false }
    print("start: volume=\(v)")
    var last: DellState?, got = false, ok = true
    dell.onChange = { s, _ in last = s; got = true }
    func step(_ name: String, _ expected: DellState, raw expectedRaw: Int, _ action: () -> Void) {
        got = false
        action()
        let limit = Date().addingTimeInterval(3)
        while !got, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        let r = raw.read(.volume)?.current
        let pass = got && last == expected && r == expectedRaw
        ok = ok && pass
        print("\(name): monitor=\(r.map(String.init) ?? "nothing") \(pass ? "OK" : "FAIL")")
    }
    let l = DellVolume.volume(DellVolume.level(v) - 1), up = DellVolume.volume(DellVolume.level(v))
    let low = DellState(volume: l, muted: false), start = DellState(volume: up, muted: false)
    step("down", low, raw: l) { dell.change(by: -1) }
    step("mute", DellState(volume: l, muted: true), raw: 0) { dell.toggleMute() }
    step("down while muted", DellState(volume: l, muted: true), raw: 0) { dell.change(by: -1) }
    step("unmute", low, raw: l) { dell.toggleMute() }
    step("mute again", DellState(volume: l, muted: true), raw: 0) { dell.toggleMute() }
    step("up while muted", start, raw: up) { dell.change(by: 1) }
    if raw.read(.volume)?.current != v { _ = raw.write(.volume, v) }
    // Brilho: um passo para baixo e de volta ao valor exato.
    let light = DellBrightness()
    if let b = light.read() {
        let target = b > 0.2 ? b - 0.0625 : b + 0.0625
        let wrote = light.write(target), r = light.read() ?? -1
        let back = light.write(b), r2 = light.read() ?? -1
        let pass = wrote && back && abs(r - target) < 0.011 && abs(r2 - b) < 0.011
        ok = ok && pass
        print(String(format: "brightness: %.2f -> %.2f -> %.2f %@", b, r, r2, pass ? "OK" : "FAIL"))
    } else { ok = false; print("brightness: FAIL to read") }
    print("end: volume=\(raw.read(.volume)?.current ?? -1)")
    return ok
}

if let i = CommandLine.arguments.firstIndex(of: "--guard"), let pid = CommandLine.arguments.dropFirst(i + 1).first.flatMap(pid_t.init) {
    KeyGuard.run(watching: pid)
}
if CommandLine.arguments.contains("--login-status") {
    print(SMAppService.mainApp.status == .enabled ? "on" : "off"); exit(0)
}
if CommandLine.arguments.contains("--selftest") { exit(selfTest() ? 0 : 1) }

let app = NSApplication.shared
if CommandLine.arguments.contains("--hud") {
    // Demonstração visual: não toca no monitor.
    app.setActivationPolicy(.accessory)
    let hud = HUD()
    for s in [HUDContent.volume(DellState(volume: 70, muted: false)), .volume(DellState(volume: 70, muted: true)), .brightness(0.6)] {
        hud.show(s)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
    }
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
