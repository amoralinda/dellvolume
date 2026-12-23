import Foundation
import IOKit

// API privada da Apple (Apple Silicon): canal I2C do monitor. Pode mudar em atualizações do macOS.
@_silgen_name("IOAVServiceCreateWithService")
private func IOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOAVServiceCopyEDID")
private func IOAVServiceCopyEDID(_ service: CFTypeRef, _ edid: UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
@_silgen_name("IOAVServiceReadI2C")
private func IOAVServiceReadI2C(_ service: CFTypeRef, _ chip: UInt32, _ offset: UInt32, _ buf: UnsafeMutableRawPointer, _ size: UInt32) -> IOReturn
@_silgen_name("IOAVServiceWriteI2C")
private func IOAVServiceWriteI2C(_ service: CFTypeRef, _ chip: UInt32, _ offset: UInt32, _ buf: UnsafeMutableRawPointer, _ size: UInt32) -> IOReturn

enum VCP: UInt8 {
    case brightness = 0x10, volume = 0x62, sharpness = 0x87
    // Códigos próprios da Dell, identificados por teste.
    case audioProfile = 0x69, spatialAudio = 0x94, hdrMode = 0xF0
}

/// Fala DDC/CI somente com o Dell S3225QC. Usar sempre a partir de uma única fila.
final class DellDDC {
    static let shared = DellDDC()
    /// Volume e brilho dividem o mesmo canal, então passam pela mesma fila.
    static let queue = DispatchQueue(label: "dellvolume.ddc", qos: .userInteractive)
    // Fabricante DEL (0x10AC) + produto 0xD1B5, como aparecem nos bytes 8...11 do EDID.
    private static let edidID: [UInt8] = [0x10, 0xAC, 0xB5, 0xD1]
    private var service: CFTypeRef?

    private func connect() -> CFTypeRef? {
        if let service { return service }
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        while case let entry = IOIteratorNext(it), entry != 0 {
            defer { IOObjectRelease(entry) }
            let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String
            guard loc == "External", let s = IOAVServiceCreateWithService(nil, entry)?.takeRetainedValue() else { continue }
            var ref: Unmanaged<CFData>?
            guard IOAVServiceCopyEDID(s, &ref) == KERN_SUCCESS, let data = ref?.takeRetainedValue() as Data?,
                  data.count >= 12, Array(data[8..<12]) == Self.edidID else { continue }
            service = s
            return s
        }
        return nil
    }

    /// Repete em caso de falha e reabre o serviço, que fica inválido após repouso ou reconexão.
    private func retrying<T>(_ body: (CFTypeRef) -> T?) -> T? {
        for _ in 0..<4 {
            if let s = connect(), let r = body(s) { return r }
            service = nil
            usleep(60_000)
        }
        return nil
    }

    func read(_ code: VCP) -> (current: Int, max: Int)? {
        retrying { s in
            var req: [UInt8] = [0x82, 0x01, code.rawValue]
            req.append(req.reduce(0x6E ^ 0x51, ^))
            guard IOAVServiceWriteI2C(s, 0x37, 0x51, &req, 4) == KERN_SUCCESS else { return nil }
            usleep(50_000)
            var r = [UInt8](repeating: 0, count: 11)
            guard IOAVServiceReadI2C(s, 0x37, 0x51, &r, 11) == KERN_SUCCESS,
                  r[..<10].reduce(0x50, ^) == r[10], r[2] == 0x02, r[3] == 0, r[4] == code.rawValue else { return nil }
            return (Int(r[8]) << 8 | Int(r[9]), Int(r[6]) << 8 | Int(r[7]))
        }
    }

    func write(_ code: VCP, _ value: Int) -> Bool {
        retrying { s in
            var req: [UInt8] = [0x84, 0x03, code.rawValue, UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
            req.append(req.reduce(0x6E ^ 0x51, ^))
            guard IOAVServiceWriteI2C(s, 0x37, 0x51, &req, 6) == KERN_SUCCESS else { return nil }
            usleep(50_000)
            return true
        } ?? false
    }
}
