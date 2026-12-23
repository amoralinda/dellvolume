import AppKit

/// O que está em uso no monitor neste momento.
struct DisplayInfo: Equatable {
    /// Especificações no site da Dell, no idioma do app. Fora do S3225QC, abre a busca pelo modelo.
    static func page(for m: Monitor) -> URL? {
        let pt = Bundle.main.preferredLocalizations.first?.hasPrefix("pt") == true
        guard m.product == Monitor.referenceProduct else {
            let model = m.model.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            return URL(string: "https://www.dell.com/\(pt ? "pt-br" : "en-us")/search/\(model)")
        }
        return URL(string: pt ? "https://www.dell.com/pt-br/shop/monitor-dell-32-plus-4k-qd-oled-s3225qc/apd/210-brvv/monitores-e-acess%C3%B3rios"
                              : "https://www.dell.com/en-us/shop/dell-32-plus-4k-qd-oled-monitor-s3225qc/apd/210-brvv/monitors-monitor-accessories")
    }

    /// Pixels no painel, tamanho aparente da interface, taxa e HDR (`nil` = o macOS não informou).
    var width: Int, height: Int, uiWidth: Int, uiHeight: Int, hertz: Double, hdr: Bool?

    private static let isHDR: (@convention(c) (UInt32) -> Bool)? = {
        let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        return dlsym(h, "SLSDisplayIsHDRModeEnabled").map { unsafeBitCast($0, to: (@convention(c) (UInt32) -> Bool).self) }
    }()

    static func read(_ id: CGDirectDisplayID) -> DisplayInfo? {
        guard let m = CGDisplayCopyDisplayMode(id) else { return nil }
        // Em modos ampliados o macOS desenha mais pixels do que o painel tem e reduz; o que chega à tela é a resolução nativa.
        let nativeFlag: UInt32 = 0x0200_0000
        let all = CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode] ?? []
        let native = all.filter { $0.ioFlags & nativeFlag != 0 }.max { $0.pixelWidth < $1.pixelWidth }
        let scaled = native.map { m.pixelWidth > $0.pixelWidth } ?? false
        return DisplayInfo(width: scaled ? native!.pixelWidth : m.pixelWidth, height: scaled ? native!.pixelHeight : m.pixelHeight,
                           uiWidth: m.width, uiHeight: m.height, hertz: m.refreshRate, hdr: isHDR?(id))
    }

    var resolution: String { "\(width) × \(height)" }
    var ui: String { "\(uiWidth) × \(uiHeight)" }
    var rate: String { hertz > 0 ? "\(hertz.formatted(.number.precision(.fractionLength(0...2)))) Hz" : "–" }
}
