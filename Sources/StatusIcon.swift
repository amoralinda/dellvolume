import AppKit

/// Ícone da barra de menus, em vetor. É "template": o macOS o pinta conforme a barra clara ou escura.
enum StatusIcon {
    case dell, muted, other

    var image: NSImage {
        let img = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            let c = NSGraphicsContext.current!.cgContext
            NSColor.black.set()
            c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(1.5)
            // Tela, haste e base
            let screen = CGPath(roundedRect: CGRect(x: 1.25, y: 5.25, width: 19.5, height: 11.5), cornerWidth: 2.75, cornerHeight: 2.75, transform: nil)
            c.addPath(screen); c.strokePath()
            c.fill(CGRect(x: 9.5, y: 1.5, width: 3, height: 3.5))
            c.move(to: CGPoint(x: 7.25, y: 1.75)); c.addLine(to: CGPoint(x: 14.75, y: 1.75)); c.strokePath()
            if self != .other {
                // Alto-falante
                c.setLineWidth(0.8)
                c.addLines(between: [CGPoint(x: 6.4, y: 9.9), CGPoint(x: 7.9, y: 9.9), CGPoint(x: 10.3, y: 7.9), CGPoint(x: 10.3, y: 14.1), CGPoint(x: 7.9, y: 12.1), CGPoint(x: 6.4, y: 12.1)])
                c.closePath(); c.drawPath(using: .fillStroke)
                if self == .dell {
                    c.setLineWidth(1.3)
                    for r in [2.5, 4.7] as [CGFloat] { c.addArc(center: CGPoint(x: 10.3, y: 11), radius: r, startAngle: -.pi / 4.6, endAngle: .pi / 4.6, clockwise: false); c.strokePath() }
                } else {
                    // Um "x" no lugar das ondas: um risco cobriria o alto-falante neste tamanho.
                    c.setLineWidth(1.3)
                    c.move(to: CGPoint(x: 12.6, y: 9.4)); c.addLine(to: CGPoint(x: 15.8, y: 12.6))
                    c.move(to: CGPoint(x: 12.6, y: 12.6)); c.addLine(to: CGPoint(x: 15.8, y: 9.4))
                    c.strokePath()
                }
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "DellVolume"
        return img
    }
}
