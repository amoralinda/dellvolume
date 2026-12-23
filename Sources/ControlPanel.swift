import SwiftUI

final class PanelModel: ObservableObject {
    /// Nomes do manual do S3225QC. O monitor só informa números: a correspondência vem da ordem em que ele os lista, igual à dos menus.
    static let profiles = [(0x20, "Standard"), (0x22, "Movie"), (0x23, "Game"), (0x24, "Music"), (0x21, "Voice"), (0x2F, "Custom Audio")]
    static let hdrModes = [(0x34, "Desktop"), (0x31, "Movie HDR"), (0x32, "Game HDR"), (0x39, "Custom Color HDR"), (0x36, "DisplayHDR True Black"), (0x3A, "HDR Peak 1000")]
    static let codes: [VCP] = [.audioProfile, .spatialAudio, .hdrMode, .sharpness]

    @Published var monitor = MonitorFinder.State.none(other: nil)
    @Published var info: DisplayInfo?
    @Published var output = ""
    @Published var isDell = false
    @Published var volume: Double?
    @Published var muted = false
    @Published var brightness: Double?
    @Published var values: [VCP: Int] = [:]
    @Published var pending: Set<VCP> = []
    @Published var login = false
    @Published var microphone = Microphone.Status.none
    @Published var microphoneShortcut = false
    /// Há um NuPhy Air75 ligado.
    @Published var keyboard = false
    @Published var keyboardLight = false
    /// Enquanto o usuário arrasta, a resposta atrasada do monitor não deve puxar o controle de volta.
    var dragging = false

    var setVolume: (Double) -> Void = { _ in }
    var toggleMute: () -> Void = {}
    var setBrightness: (Double) -> Void = { _ in }
    var setValue: (VCP, Int) -> Void = { _, _ in }
    var toggleLogin: () -> Void = {}
    var toggleMicrophone: () -> Void = {}
    var toggleMicrophoneShortcut: () -> Void = {}
    var toggleKeyboardLight: () -> Void = {}
    var openPage: () -> Void = {}
    var quit: () -> Void = {}

    func choose(_ c: VCP, _ v: Int) {
        guard values[c] != v else { return }
        values[c] = v
        pending.insert(c)
        setValue(c, v)
    }
}

struct ControlPanel: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            if let m = ready { controls(m); Divider() }
            if model.microphone != .none {
                let muted = model.microphone == .muted
                row("Microphone", muted ? "mic.slash.fill" : "mic.fill") { toggle(!muted, model.toggleMicrophone) }
                if model.microphone == .failed { Text("This microphone cannot be muted").font(.caption).foregroundStyle(.red) }
                row("Mute with Fn + Space", "keyboard") { toggle(model.microphoneShortcut, model.toggleMicrophoneShortcut) }
                if model.keyboard { row("Blink keyboard while muted", "light.beacon.max") { toggle(model.keyboardLight, model.toggleKeyboardLight) } }
                Divider()
            }
            row("Open at login", "power") { toggle(model.login, model.toggleLogin) }
            Button(action: model.quit) {
                HStack(spacing: 10) { icon("xmark.circle"); Text("Quit DellVolume") }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 380)
        // Cor de destaque escolhida nos Ajustes do Sistema, mesmo sem a janela em foco.
        .tint(Color(nsColor: .controlAccentColor))
        .environment(\.controlActiveState, .key)
    }

    private var ready: Monitor? { if case .ready(let m) = model.monitor { m } else { nil } }

    @ViewBuilder private var header: some View {
        switch model.monitor {
        case .ready(let m): header(m)
        case .checking(let name): notice(name, "Checking the monitor…")
        case .incompatible(let name): notice(name, "This monitor does not use the same codes as the S3225QC, or DDC/CI is off in its menu.", keys: true)
        case .none(let other): notice(other, "Connect a Dell S3225QC, or another Dell that uses the same codes.", keys: true)
        }
    }

    /// Sem monitor compatível: diz o que foi encontrado e que nada está sendo controlado.
    private func notice(_ name: String?, _ text: LocalizedStringKey, keys: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "display").font(.system(size: 34)).foregroundStyle(.secondary).frame(width: 52, height: 40)
            VStack(alignment: .leading, spacing: 6) {
                if let name, !name.isEmpty { Text(verbatim: name).font(.title3.weight(.semibold)) } else { Text("No compatible monitor").font(.title3.weight(.semibold)) }
                Text(text)
                if keys { Text("The keys are working normally with macOS.").foregroundStyle(.secondary) }
            }
            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func header(_ m: Monitor) -> some View {
        HStack(alignment: .top, spacing: 14) {
            DellLogo().foregroundStyle(DellLogo.blue).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: m.model).font(.title3.weight(.semibold))
                if let i = model.info {
                    HStack(spacing: 6) {
                        Text(verbatim: "\(i.resolution)  ·  \(i.rate)").monospacedDigit()
                        if let hdr = i.hdr { HDRBadge(on: hdr, size: 10); Text(verbatim: hdr ? "On" : "Off") }
                    }
                    .font(.system(size: 13)).fixedSize()
                    if i.uiWidth != i.width { Text("Looks like \(i.ui)").font(.system(size: 12)).fixedSize().foregroundStyle(.secondary) }
                }
            }
            Spacer(minLength: 0)
            if !model.pending.isEmpty { ProgressView().controlSize(.small) }
            Button(action: model.openPage) { Image(systemName: "info.circle").font(.system(size: 20)) }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(Text("Specifications on Dell's website")).accessibilityLabel(Text("Specifications on Dell's website"))
        }
    }

    /// Mostra só o que o monitor aceita.
    @ViewBuilder private func controls(_ m: Monitor) -> some View {
        if m.features.contains(.volume) { VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Button(action: model.toggleMute) {
                    icon(model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(.plain).help(model.muted ? Text("Unmute") : Text("Mute")).accessibilityLabel(Text("Mute"))
                slider(model.volume, 0...100) { model.volume = $0; model.muted = false; model.setVolume($0) }.accessibilityLabel(Text("Volume"))
                number(model.muted ? nil : model.volume)
            }
            .disabled(!model.isDell)
            .opacity(model.isDell ? 1 : 0.45)
            if !model.isDell { Text("Sound is playing on \(model.output)").font(.caption).foregroundStyle(.secondary) }
        } }
        if m.features.contains(.brightness) { HStack(spacing: 10) {
            icon("sun.max.fill")
            slider(model.brightness.map { $0 * 100 }, 2...100) { model.brightness = $0 / 100; model.setBrightness($0 / 100) }.accessibilityLabel(Text("Brightness"))
            number(model.brightness.map { $0 * 100 })
        } }
        if !m.features.isDisjoint(with: [.audioProfile, .spatialAudio]) { section("Sound") }
        if m.features.contains(.audioProfile) { row("Audio Profile", "waveform") { picker(.audioProfile, PanelModel.profiles) } }
        if m.features.contains(.spatialAudio) { row("Spatial Audio", "dot.radiowaves.left.and.right") {
            toggle(model.values[.spatialAudio] == 4) { model.choose(.spatialAudio, model.values[.spatialAudio] == 4 ? 3 : 4) }
                .disabled(model.values[.spatialAudio] == nil || model.pending.contains(.spatialAudio))
        } }
        if !m.features.isDisjoint(with: [.hdrMode, .sharpness]) { section("Picture") }
        // Fora do HDR o mesmo código guarda outros modos, que não foram testados.
        if m.features.contains(.hdrMode), let v = model.values[.hdrMode], PanelModel.hdrModes.contains(where: { $0.0 == v }) {
            row("Smart HDR", nil) { picker(.hdrMode, PanelModel.hdrModes) }
        }
        if m.features.contains(.sharpness) { row("Sharpness", "triangle.lefthalf.filled") {
            Stepper(value: Binding(get: { model.values[.sharpness] ?? 50 }, set: { model.choose(.sharpness, $0) }), in: 0...100, step: 10) {
                Text(model.values[.sharpness].map(String.init) ?? "–").monospacedDigit()
            }
            .disabled(model.values[.sharpness] == nil)
        } }
    }

    private func section(_ t: LocalizedStringKey) -> some View { Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }

    /// Ícones 40% maiores que o texto; a altura fixa mantém as linhas alinhadas.
    private static let iconSize = CGSize(width: 32, height: 22)
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18)).frame(width: Self.iconSize.width, height: Self.iconSize.height)
    }

    /// Sem símbolo do sistema, usa o selo HDR.
    private func row<C: View>(_ t: LocalizedStringKey, _ symbol: String?, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 10) {
            if let symbol { icon(symbol) } else { HDRBadge(on: false, size: 10).frame(width: Self.iconSize.width, height: Self.iconSize.height) }
            Text(t).fixedSize()
            Spacer(minLength: 0)
            c()
        }
    }

    private func number(_ v: Double?) -> some View {
        Text(v.map { String(Int($0.rounded())) } ?? "–").monospacedDigit().foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
    }

    private func slider(_ v: Double?, _ range: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
        Slider(value: Binding(get: { v ?? range.lowerBound }, set: set), in: range) { model.dragging = $0 }.disabled(v == nil)
    }

    private func toggle(_ on: Bool, _ action: @escaping () -> Void) -> some View {
        Toggle("", isOn: Binding(get: { on }, set: { _ in action() })).toggleStyle(.switch).controlSize(.small).labelsHidden()
    }

    private func picker(_ c: VCP, _ options: [(Int, String)]) -> some View {
        Picker("", selection: Binding(get: { model.values[c] ?? -1 }, set: { model.choose(c, $0) })) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .labelsHidden().fixedSize().tint(.primary).disabled(model.values[c] == nil || model.pending.contains(c))
    }
}
