import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let dell = DellVolume(), light = DellBrightness(), audio = AudioOutput(), keys = MediaKeys(), hud = HUD(), osd = SystemOSD()
    private var item: NSStatusItem!
    private var state: DellState?
    /// Usa o indicador antigo do macOS em vez do Liquid Glass.
    private var classic: Bool {
        get { UserDefaults.standard.bool(forKey: "classicOSD") }
        set { UserDefaults.standard.set(newValue, forKey: "classicOSD") }
    }
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = NSMenu()
        item.menu?.delegate = self
        dell.onChange = { [weak self] s, showHUD in
            self?.state = s
            self?.updateIcon()
            guard showHUD, let self else { return }
            self.show(.volume(s))
        }
        light.onChange = { [weak self] in self?.show(.brightness($0)) }
        // Conectar, desligar ou acordar um monitor muda quem fica com as teclas de brilho.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateKeys()
        }
        audio.onChange = { [weak self] in self?.outputChanged() }
        keys.handler = { [weak self] in self?.handle($0, $1, $2) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.outputChanged() }
        }
        outputChanged()
        // Devolve as teclas ao macOS também quando o app é encerrado por sinal.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signals.append(src)
        }
        enableLoginOnFirstRun()
    }

    /// Liga o início automático uma única vez, só na cópia instalada; depois vale a escolha feita no menu.
    private func enableLoginOnFirstRun() {
        let key = "loginConfigured"
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"), !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: key)
        } catch { NSLog("DellVolume: início automático falhou: %@", error.localizedDescription) }
    }

    func applicationWillTerminate(_ n: Notification) { keys.setActive([]) }

    private func show(_ c: HUDContent) {
        if !(classic && osd.show(c)) { hud.show(c) }
    }

    /// Volume: só com o som no Dell. Brilho: sempre que o Dell estiver ligado.
    private func updateKeys() {
        keys.setActive((audio.isDell ? MediaKey.volume : []).union(DellBrightness.display != nil ? MediaKey.brightness : []))
    }

    private func outputChanged() {
        updateKeys()
        updateIcon()
        guard audio.isDell else { return }
        if let l = audio.takeCarry() { dell.adopt(l) } else { dell.refresh() }
    }

    private func handle(_ key: MediaKey, _ isRepeat: Bool, _ fine: Bool) {
        switch key {
        case .brighter: light.change(by: fine ? 1 : 4)
        case .dimmer: light.change(by: fine ? -1 : -4)
        case .up: dell.change(by: fine ? 1 : 4)
        case .down: dell.change(by: fine ? -1 : -4)
        case .mute: if !isRepeat { dell.toggleMute() }
        }
    }

    private func updateIcon() {
        let symbol = !audio.isDell ? "speaker" : state?.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Volume do Dell")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, on: Bool = false) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
        }
        add("Saída: \(audio.name)")
        if audio.isDell {
            add(state.map { "Volume: \($0.volume)" } ?? "O Dell não respondeu")
            add("Mudo", #selector(toggleMute), on: state?.muted == true)
        } else {
            add("Volume: teclas com o macOS")
        }
        add(DellBrightness.display == nil ? "Brilho: Dell desconectado" : "Brilho: teclas ativas no Dell")
        if !keys.working { add("Falha ao ativar as teclas") }
        menu.addItem(.separator())
        add("Gráfico clássico do macOS", #selector(toggleClassic), on: classic)
        add("Abrir ao iniciar sessão", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add("Encerrar", #selector(quit))
    }

    @objc private func toggleMute() { dell.toggleMute() }
    @objc private func toggleClassic() {
        classic.toggle()
        if let state { show(.volume(state)) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}
