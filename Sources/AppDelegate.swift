import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let dell = DellVolume(), light = DellBrightness(), audio = AudioOutput(), keys = MediaKeys(), hud = HUD(), controls = DellControls(), model = PanelModel(), finder = MonitorFinder(), microphone = Microphone(), keyboard = KeyboardLight()
    private lazy var panel = PanelWindow(model: model)
    private var item: NSStatusItem!
    /// Só aparece com o microfone mudo; clicar libera.
    private var microphoneItem: NSStatusItem?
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
        // Conectar, desligar ou acordar um monitor muda quem fica com as teclas.
        finder.onChange = { [weak self] in self?.monitorChanged() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.finder.refresh()
            self?.syncDisplay()
        }
        audio.onChange = { [weak self] in self?.outputChanged() }
        keys.handler = { [weak self] in self?.handle($0, $1, $2) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.finder.refresh(); self?.outputChanged() }
        }
        microphone.onChange = { [weak self] s, showHUD in
            self?.syncMicrophone()
            if showHUD { self?.show(.microphone(s)) }
        }
        keys.microphoneHandler = { [weak self] in self?.toggleMicrophone() }
        setMicrophoneShortcut(UserDefaults.standard.bool(forKey: Self.shortcutKey))
        model.keyboardLight = UserDefaults.standard.bool(forKey: Self.keyboardLightKey)
        syncMicrophone()
        finder.refresh()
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

    func applicationWillTerminate(_ n: Notification) { keys.setActive([]); microphone.release(); keyboard.set(blinking: false); KeyGuard.stop() }

    private func show(_ c: HUDContent) {
        hud.show(c)
    }

    /// O som está num monitor compatível, que aceita o comando de volume.
    private var controlsVolume: Bool { audio.isDell && finder.monitor?.features.contains(.volume) == true }

    /// Volume: só com o som no monitor. Brilho: sempre que ele estiver ligado. Sem monitor compatível, nenhuma tecla.
    private func updateKeys() {
        let brightness = finder.monitor?.features.contains(.brightness) == true
        let active = (controlsVolume ? MediaKey.volume : []).union(brightness ? MediaKey.brightness : [])
        if !active.isEmpty { KeyGuard.start() }
        keys.setActive(active)
    }

    private func monitorChanged() {
        if let m = finder.monitor, !m.model.isEmpty { AudioOutput.dellName = m.model }
        model.values = [:]
        model.pending = []
        syncDisplay()
        outputChanged()
        if panel.isVisible { refreshPanel() }
    }

    private func outputChanged() {
        updateKeys()
        updateIcon()
        syncVolume()
        guard controlsVolume else { return }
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
        let icon: StatusIcon = !controlsVolume ? .other : state?.muted == true ? .muted : .dell
        item.button?.image = icon.image
    }

    private func setUpPanel() {
        model.setVolume = { [weak self] in self?.dell.set(Int($0.rounded())) }
        model.toggleMute = { [weak self] in self?.dell.toggleMute(hud: false) }
        model.setBrightness = { [weak self] in self?.light.set(to: $0) }
        model.setValue = { [weak self] in self?.controls.set($0, $1) }
        model.toggleLogin = { [weak self] in self?.toggleLogin() }
        model.toggleMicrophone = { [weak self] in self?.toggleMicrophone() }
        model.toggleMicrophoneShortcut = { [weak self] in
            guard let self else { return }
            self.setMicrophoneShortcut(!self.model.microphoneShortcut)
        }
        model.toggleKeyboardLight = { [weak self] in self?.toggleKeyboardLight() }
        model.openPage = { [weak self] in
            if let url = self?.finder.monitor.flatMap(DisplayInfo.page) { NSWorkspace.shared.open(url) }
            self?.panel.dismiss()
        }
        model.quit = { NSApp.terminate(nil) }
        controls.onChange = { [weak self] code, value in
            self?.model.values[code] = value
            self?.model.pending.remove(code)
        }
    }

    @objc private func toggleMicrophone() {
        KeyGuard.start()
        microphone.toggle()
        syncMicrophone()
    }

    /// Desligado por padrão: numa instalação nova, ninguém deve ficar mudo por um atalho que não conhece.
    private static let shortcutKey = "microphoneShortcut"
    private func setMicrophoneShortcut(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.shortcutKey)
        model.microphoneShortcut = on
        keys.setMicrophoneShortcut(on)
    }

    private static let keyboardLightKey = "keyboardLightWhileMuted"
    private func toggleKeyboardLight() {
        model.keyboardLight.toggle()
        UserDefaults.standard.set(model.keyboardLight, forKey: Self.keyboardLightKey)
        syncLight()
    }

    private func syncLight() {
        let on = model.keyboardLight && microphone.status == .muted
        if on { KeyGuard.start() }
        keyboard.set(blinking: on)
    }

    private func syncMicrophone() {
        let s = microphone.status
        model.microphone = s
        syncLight()
        guard s == .muted else {
            microphoneItem.map(NSStatusBar.system.removeStatusItem)
            microphoneItem = nil
            return
        }
        guard microphoneItem == nil else { return }
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let red = NSImage.SymbolConfiguration(paletteColors: [.systemRed]).applying(.init(pointSize: 15, weight: .semibold))
        let label = NSLocalizedString("Microphone muted", comment: "")
        i.button?.image = NSImage(systemSymbolName: "mic.slash.fill", accessibilityDescription: label)?.withSymbolConfiguration(red)
        i.button?.toolTip = label
        i.button?.target = self
        i.button?.action = #selector(toggleMicrophone)
        microphoneItem = i
    }

    private func syncVolume() {
        model.output = audio.name
        model.isDell = controlsVolume
        model.muted = state?.muted == true
        if !model.dragging { model.volume = state.map { Double($0.volume) } }
    }

    private func syncDisplay() {
        model.monitor = finder.state
        model.info = finder.monitor.flatMap { DisplayInfo.read($0.id) }
    }

    /// Relê os ajustes, pois os botões do próprio monitor podem tê-los mudado.
    private func refreshPanel() {
        guard let m = finder.monitor else { return }
        if m.features.contains(.volume) { dell.refresh() }
        if m.features.contains(.brightness) { light.refresh() }
        controls.refresh(PanelModel.codes.filter { m.features.contains($0) && !model.pending.contains($0) })
    }

    @objc private func togglePanel() {
        syncDisplay()
        model.login = SMAppService.mainApp.status == .enabled
        model.keyboard = KeyboardLight.connected
        if !panel.isVisible { refreshPanel() }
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
