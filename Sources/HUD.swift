import AppKit
import SwiftUI

/// O que o indicador mostra. `level` vai de 0 a 64; `nil` = o monitor não respondeu.
struct HUDContent {
    let symbol: String, level: Int?
    /// Texto no lugar das barrinhas.
    var text: LocalizedStringKey = "The monitor did not respond"
    private static let error = "exclamationmark.triangle.fill"

    static func volume(_ s: DellState?) -> HUDContent {
        guard let s else { return .init(symbol: error, level: nil) }
        let silent = s.muted || s.volume == 0
        return .init(symbol: silent ? "speaker.slash.fill" : "speaker.wave.3.fill",
                     level: s.muted ? 0 : DellVolume.level(s.volume))
    }

    static func microphone(_ s: Microphone.Status) -> HUDContent {
        switch s {
        case .open: .init(symbol: "mic.fill", level: nil, text: "Microphone on")
        case .muted: .init(symbol: "mic.slash.fill", level: nil, text: "Microphone muted")
        case .failed: .init(symbol: error, level: nil, text: "This microphone cannot be muted")
        case .none: .init(symbol: error, level: nil, text: "No microphone")
        }
    }

    static func brightness(_ v: Double?) -> HUDContent {
        .init(symbol: v == nil ? error : "sun.max.fill", level: v.map { Int(($0 * 64).rounded()) })
    }
}

private final class HUDModel: ObservableObject { @Published var content = HUDContent.volume(nil) }

/// Conteúdo no formato do indicador clássico; o vidro fica por conta do NSGlassEffectView.
private struct HUDView: View {
    @ObservedObject var model: HUDModel
    private var level: Int { model.content.level ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            // No sol, os raios não devem sumir com o nível baixo.
            Image(systemName: model.content.symbol, variableValue: model.content.symbol == "sun.max.fill" ? 1 : Double(level) / Double(DellVolume.levels))
                .font(.system(size: 68, weight: .regular))
                .frame(maxHeight: .infinity)
            if model.content.level == nil {
                Text(model.content.text).font(.callout.weight(.medium)).multilineTextAlignment(.center)
            } else {
                HStack(spacing: 2) {
                    ForEach(0..<16, id: \.self) { i in
                        let fill = min(1, max(0, Double(level - i * 4) / 4))
                        Rectangle().fill(.white.opacity(0.3))
                            .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: 8 * fill) }
                            .frame(width: 8, height: 7)
                    }
                }
                .background(.black.opacity(0.45))
                .clipShape(Capsule())
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 3)
        .padding(.vertical, 22)
        .frame(width: HUD.side, height: HUD.side)
        .background {
            // Leve escurecimento para o branco continuar legível sobre janelas claras.
            HUD.shape.fill(.black.opacity(0.2))
        }
        .overlay { HUD.shape.strokeBorder(.white.opacity(0.55), lineWidth: 1) }
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }
}

/// Desfoca o miolo e deixa a faixa da borda nítida, onde aparece a refração do vidro.
/// Usa CABackdropLayer (privado); se não existir, o vidro fica sem desfoque.
private final class FrostView: NSView {
    init(frame: NSRect, radius: Double, band: CGFloat, feather: CGFloat) {
        super.init(frame: frame)
        guard let cls = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let filterClass = NSClassFromString("CAFilter") as AnyObject?,
              let blur = filterClass.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
        else { return }
        blur.setValue(radius, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        let backdrop = cls.init()
        backdrop.setValue(true, forKey: "windowServerAware")
        backdrop.filters = [blur]
        backdrop.frame = bounds
        layer = backdrop
        wantsLayer = true
        let renderer = MainActor.assumeIsolated {
            let r = ImageRenderer(content: HUD.shape.inset(by: band).fill(.black).blur(radius: feather)
                .frame(width: frame.width, height: frame.height))
            r.scale = 2
            return r.cgImage
        }
        let mask = CALayer()
        mask.frame = bounds
        mask.contents = renderer
        backdrop.mask = mask
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class HUD {
    fileprivate static let radius: CGFloat = 26
    fileprivate static let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    static let side: CGFloat = 200
    /// Folga em volta do vidro para a refração e o brilho das bordas não serem cortados pela janela.
    private static let margin: CGFloat = 40
    private static var windowSide: CGFloat { side + margin * 2 }
    private let model = HUDModel()
    private let panel: NSPanel
    private var hide: DispatchWorkItem?

    init() {
        let rect = NSRect(x: 0, y: 0, width: Self.windowSide, height: Self.windowSide)
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let glass = NSGlassEffectView(frame: rect.insetBy(dx: Self.margin, dy: Self.margin))
        glass.style = .regular
        glass.cornerRadius = Self.radius
        glass.appearance = NSAppearance(named: .darkAqua)
        let content = NSView(frame: glass.bounds)
        content.addSubview(FrostView(frame: content.bounds, radius: 3.5, band: 20, feather: 9))
        let face = NSHostingView(rootView: HUDView(model: model))
        face.frame = content.bounds
        content.addSubview(face)
        glass.contentView = content
        Self.useLensing(glass)
        let container = NSView(frame: rect)
        container.addSubview(glass)
        panel.contentView = container
    }

    /// Variante privada com refração forte nas bordas. Os estilos públicos desfocam o fundo;
    /// se ela deixar de existir, fica o vidro padrão.
    private static func useLensing(_ glass: NSGlassEffectView) {
        let sel = NSSelectorFromString("set_variant:")
        guard glass.responds(to: sel), let imp = glass.method(for: sel) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(imp, to: Setter.self)(glass, sel, 11)
    }

    func show(_ content: HUDContent) {
        hide?.cancel()
        model.content = content
        if let f = NSScreen.screens.first?.frame {
            // Mesma posição do indicador clássico.
            panel.setFrame(NSRect(x: f.midX - Self.windowSide / 2, y: f.minY + 140 - Self.margin, width: Self.windowSide, height: Self.windowSide), display: true)
        }
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
        panel.orderFrontRegardless()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; self.panel.animator().alphaValue = 0 }) {
                // Não esconde se uma nova tecla reapareceu com o indicador durante o esmaecimento.
                if self.panel.alphaValue == 0 { self.panel.orderOut(nil) }
            }
        }
        hide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
    }
}
