import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let dell = DellVolume(), light = DellBrightness(), audio = AudioOutput(), keys = MediaKeys(), hud = HUD(), controls = DellControls(), model = PanelModel()
    private lazy var panel = PanelWindow(model: model)
    private var item: NSStatusItem!
    private var state: DellState?
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        setUpPanel()
        dell.onChange = { [weak self] s, showHUD in
            self?.state = s
            self?.updateIcon()
            self?.syncVolume()
            guard showHUD, let self else { return }
            self.show(.volume(s))
        }
        light.onChange = { [weak self] v, showHUD in
            guard let self else { return }
            if !self.model.dragging { self.model.brightness = v }
            if showHUD { self.show(.brightness(v)) }
        }
        // Conectar, desligar ou acordar um monitor muda quem fica com as teclas de brilho.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateKeys()
            self?.syncDisplay()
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
        if CommandLine.arguments.contains("--panel") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.togglePanel() } }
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
        hud.show(c)
    }

    /// Volume: só com o som no Dell. Brilho: sempre que o Dell estiver ligado.
    private func updateKeys() {
        keys.setActive((audio.isDell ? MediaKey.volume : []).union(DellBrightness.display != nil ? MediaKey.brightness : []))
    }

    private func outputChanged() {
        updateKeys()
        updateIcon()
        syncVolume()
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
        let icon: StatusIcon = !audio.isDell ? .other : state?.muted == true ? .muted : .dell
        item.button?.image = icon.image
    }

    private func setUpPanel() {
        model.setVolume = { [weak self] in self?.dell.set(Int($0.rounded())) }
        model.toggleMute = { [weak self] in self?.dell.toggleMute(hud: false) }
        model.setBrightness = { [weak self] in self?.light.set(to: $0) }
        model.setValue = { [weak self] in self?.controls.set($0, $1) }
        model.toggleLogin = { [weak self] in self?.toggleLogin() }
        model.openPage = { [weak self] in
            NSWorkspace.shared.open(DisplayInfo.page)
            self?.panel.dismiss()
        }
        model.quit = { NSApp.terminate(nil) }
        controls.onChange = { [weak self] code, value in
            self?.model.values[code] = value
            self?.model.pending.remove(code)
        }
    }

    private func syncVolume() {
        model.output = audio.name
        model.isDell = audio.isDell
        model.muted = state?.muted == true
        if !model.dragging { model.volume = state.map { Double($0.volume) } }
    }

    private func syncDisplay() {
        let id = DellBrightness.display
        model.connected = id != nil
        model.info = id.flatMap(DisplayInfo.read)
    }

    @objc private func togglePanel() {
        syncDisplay()
        model.login = SMAppService.mainApp.status == .enabled
        if model.connected, !panel.isVisible {
            dell.refresh()
            light.refresh()
            controls.refresh(PanelModel.codes.filter { !model.pending.contains($0) })
        }
        let icon = item.button.flatMap { b in b.window?.convertToScreen(b.convert(b.bounds, to: nil)) }
        panel.toggle(icon: icon)
    }

    private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
        model.login = SMAppService.mainApp.status == .enabled
    }
}
