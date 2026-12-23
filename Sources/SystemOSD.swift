import AppKit

@objc private protocol OSDManagerAPI {
    func showImage(_ image: Int64, onDisplayID: UInt32, priority: UInt32, msecUntilFade: UInt32,
                   filledChiclets: UInt32, totalChiclets: UInt32, locked: Bool)
}

/// Indicador de volume do próprio macOS (framework privado OSD, desenhado pelo OSDUIHelper).
final class SystemOSD {
    private let manager: AnyObject?

    init() {
        Bundle(path: "/System/Library/PrivateFrameworks/OSD.framework")?.load()
        let cls = NSClassFromString("OSDManager") as AnyObject?
        let shared = NSSelectorFromString("sharedManager")
        let m = cls?.responds(to: shared) == true ? cls?.perform(shared)?.takeUnretainedValue() : nil
        manager = m?.responds(to: #selector(OSDManagerAPI.showImage(_:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:))) == true ? m : nil
    }

    /// `false` se o macOS não oferecer mais esse indicador.
    func show(_ c: HUDContent) -> Bool {
        guard let manager, let level = c.level else { return false }
        unsafeBitCast(manager, to: OSDManagerAPI.self)
            .showImage(c.classicImage, onDisplayID: CGMainDisplayID(), priority: 0x1F4, msecUntilFade: 1200,
                       filledChiclets: UInt32(level), totalChiclets: UInt32(DellVolume.levels), locked: false)
        return true
    }
}
