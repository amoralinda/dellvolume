import AppKit
import SwiftUI

/// Painel de vidro preso logo abaixo da barra de menus.
/// Substitui o NSPopover, que pode perder a âncora do ícone e aparecer solto no meio da tela.
final class PanelWindow: NSPanel {
    private static let gap: CGFloat = 6
    /// Folga transparente para o vidro desenhar a própria sombra; a da janela sairia quadrada nos cantos.
    private static let margin: CGFloat = 30
    private var anchorX: CGFloat = 0
    private var top: CGFloat = 0
    private var area = NSRect.zero
    private var clickMonitor: Any?
    private var closedAt = Date.distantPast

    init(model: PanelModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let glass = NSGlassEffectView()
        glass.cornerRadius = 24
        let host = NSHostingView(rootView: ControlPanel(model: model).fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in
            self?.place($0)
        })
        glass.contentView = host
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
        glass.frame = container.bounds.insetBy(dx: Self.margin, dy: Self.margin)
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        contentView = container
        place(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }
    /// Mantém os botões na cor de destaque do sistema mesmo se outra janela tomar o foco (seletores internos do AppKit).
    @objc(hasKeyAppearance) var keyAppearance: Bool { true }
    @objc(_hasActiveAppearance) var activeAppearance: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    /// `icon` é a posição do ícone na tela, se o sistema a informar.
    func toggle(icon: NSRect?) {
        if isVisible { return dismiss() }
        // O clique no próprio ícone já fechou o painel pelo monitor de cliques: não reabrir.
        guard Date().timeIntervalSince(closedAt) > 0.3 else { return }
        let mouse = NSEvent.mouseLocation
        func onBar(_ p: NSPoint) -> NSScreen? { NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) && $0.frame.maxY - p.y < 45 } }
        // Só confia na posição informada se ela estiver mesmo na barra de menus; senão usa o ponto do clique.
        let screen: NSScreen
        if let icon, let s = onBar(NSPoint(x: icon.midX, y: icon.midY)), onBar(mouse).map({ $0 == s && abs(mouse.x - icon.midX) < 40 }) ?? true {
            (screen, anchorX) = (s, icon.midX)
        } else if let s = onBar(mouse) {
            (screen, anchorX) = (s, mouse.x)
        } else if let s = NSScreen.screens.first {
            (screen, anchorX) = (s, s.frame.maxX)
        } else { return }
        area = screen.frame
        top = min(screen.visibleFrame.maxY, screen.frame.maxY - NSStatusBar.system.thickness) - Self.gap
        place(frame.insetBy(dx: Self.margin, dy: Self.margin).size)
        makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.dismiss() }
    }

    func dismiss() {
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        closedAt = Date()
        orderOut(nil)
    }

    /// Mantém o topo fixo quando o conteúdo muda de altura.
    private func place(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let x = min(max(anchorX - size.width / 2, area.minX + 8), max(area.minX + 8, area.maxX - size.width - 8))
        setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height).insetBy(dx: -Self.margin, dy: -Self.margin), display: true)
    }
}
