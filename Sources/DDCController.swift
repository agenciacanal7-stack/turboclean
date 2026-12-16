import Foundation
import IOKit

// MARK: - Controle de Brilho e Contraste via DDC/CI (Apple Silicon M1+)

/// Controla brilho (0x10) e contraste (0x12) de monitores externos via DDC/CI (IOAVService),
/// carregado dinamicamente para compilar universalmente (arm64 + x86_64) sem riscos.
enum DDCController {
    private typealias CreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias ReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias WriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeRawPointer, UInt32) -> IOReturn

    private static let iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let createWithService: CreateWithServiceFn? = {
        guard let h = iokitHandle, let sym = dlsym(h, "IOAVServiceCreateWithService") else { return nil }
        return unsafeBitCast(sym, to: CreateWithServiceFn.self)
    }()
    private static let readI2C: ReadI2CFn? = {
        guard let h = iokitHandle, let sym = dlsym(h, "IOAVServiceReadI2C") else { return nil }
        return unsafeBitCast(sym, to: ReadI2CFn.self)
    }()
    private static let writeI2C: WriteI2CFn? = {
        guard let h = iokitHandle, let sym = dlsym(h, "IOAVServiceWriteI2C") else { return nil }
        return unsafeBitCast(sym, to: WriteI2CFn.self)
    }()

    static let vcpBrightness: UInt8 = 0x10
    static let vcpContrast: UInt8 = 0x12

    private static func externalServices() -> [CFTypeRef] {
        guard let create = createWithService else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var services: [CFTypeRef] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            if let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
               loc != "External" {
                continue
            }
            if let av = create(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                services.append(av)
            }
        }
        return services
    }

    static func readVCP(_ code: UInt8) -> UInt16? {
        guard let write = writeI2C, let read = readI2C else { return nil }
        for av in externalServices() {
            var req: [UInt8] = [0x82, 0x01, code, 0]
            req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]
            let wr = req.withUnsafeBytes { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnError }
                return write(av, 0x37, 0x51, base, UInt32(req.count))
            }
            guard wr == KERN_SUCCESS else { continue }
            usleep(45_000)
            var reply = [UInt8](repeating: 0, count: 12)
            let rr = reply.withUnsafeMutableBytes { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnError }
                return read(av, 0x37, 0x51, base, 11)
            }
            if rr == KERN_SUCCESS, reply[2] == 0x02 {
                return (UInt16(reply[8]) << 8) | UInt16(reply[9])
            }
        }
        return nil
    }

    static func writeVCP(_ code: UInt8, value: UInt16) {
        guard let write = writeI2C else { return }
        let hi = UInt8((value >> 8) & 0xFF)
        let lo = UInt8(value & 0xFF)
        var pkt: [UInt8] = [0x84, 0x03, code, hi, lo, 0]
        pkt[5] = 0x6E ^ 0x51 ^ pkt[0] ^ pkt[1] ^ pkt[2] ^ pkt[3] ^ pkt[4]

        for av in externalServices() {
            for _ in 0..<2 {
                _ = pkt.withUnsafeBytes { ptr -> IOReturn in
                    guard let base = ptr.baseAddress else { return kIOReturnError }
                    return write(av, 0x37, 0x51, base, UInt32(pkt.count))
                }
                usleep(20_000)
            }
        }
    }
}
