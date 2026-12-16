import Foundation
import AppKit
import IOKit
import CoreGraphics

// MARK: - Controle "Força Total" de Brilho, Contraste e Gamma para Todos os Monitores

/// Escurece TODOS os monitores conectados combinando:
/// 1. DDC/CI via IOKit (`DCPAVServiceProxy` + `IOAVServiceCreate`) para monitores externos (HDMI, USB-C, DP).
/// 2. `DisplayServices` / `CoreDisplay` para monitores que respondem ao brilho nativo do macOS.
/// 3. Tabela de Gamma do CoreGraphics (`CGSetDisplayTransferByFormula` = 0) em todos os `CGDirectDisplayID` ativos.
enum DDCController {
    private typealias CreateDefaultFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias CreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias ReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias WriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeRawPointer, UInt32) -> IOReturn

    private typealias DSGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DSSetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CDGetBrightnessFn = @convention(c) (CGDirectDisplayID) -> Double
    private typealias CDSetBrightnessFn = @convention(c) (CGDirectDisplayID, Double) -> Void

    private static let iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let cdHandle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY)

    private static let createDefault: CreateDefaultFn? = {
        guard let h = iokitHandle, let sym = dlsym(h, "IOAVServiceCreate") else { return nil }
        return unsafeBitCast(sym, to: CreateDefaultFn.self)
    }()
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

    private static let dsGetBrightness: DSGetBrightnessFn? = {
        guard let h = dsHandle, let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DSGetBrightnessFn.self)
    }()
    private static let dsSetBrightness: DSSetBrightnessFn? = {
        guard let h = dsHandle, let sym = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DSSetBrightnessFn.self)
    }()
    private static let cdGetBrightness: CDGetBrightnessFn? = {
        guard let h = cdHandle, let sym = dlsym(h, "CoreDisplay_Display_GetUserBrightness") else { return nil }
        return unsafeBitCast(sym, to: CDGetBrightnessFn.self)
    }()
    private static let cdSetBrightness: CDSetBrightnessFn? = {
        guard let h = cdHandle, let sym = dlsym(h, "CoreDisplay_Display_SetUserBrightness") else { return nil }
        return unsafeBitCast(sym, to: CDSetBrightnessFn.self)
    }()

    static let vcpBrightness: UInt8 = 0x10
    static let vcpContrast: UInt8 = 0x12

    struct DisplayState {
        let index: Int
        let brightness: UInt16
        let contrast: UInt16
    }

    struct NativeBrightnessState {
        let displayID: CGDirectDisplayID
        let brightness: Float
    }

    struct DimSnapshot {
        let ddcStates: [DisplayState]
        let nativeStates: [NativeBrightnessState]
    }

    private static func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func externalServices() -> [CFTypeRef] {
        var services: [CFTypeRef] = []

        if let create = createWithService {
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                var entry = IOIteratorNext(iterator)
                while entry != 0 {
                    defer {
                        IOObjectRelease(entry)
                        entry = IOIteratorNext(iterator)
                    }
                    if let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                       loc == "Embedded" {
                        continue
                    }
                    if let av = create(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                        services.append(av)
                    }
                }
            }
        }

        // Fallback: caso nenhum DCPAVServiceProxy tenha sido retornado, tenta o IOAVService padrão.
        if services.isEmpty, let createDef = createDefault, let av = createDef(kCFAllocatorDefault)?.takeRetainedValue() {
            services.append(av)
        }

        return services
    }

    private static func readVCP(_ code: UInt8, from av: CFTypeRef) -> UInt16? {
        guard let write = writeI2C, let read = readI2C else { return nil }
        var req: [UInt8] = [0x82, 0x01, code, 0]
        req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]

        for _ in 0..<3 {
            let wr = req.withUnsafeBytes { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnError }
                return write(av, 0x37, 0x51, base, UInt32(req.count))
            }
            guard wr == KERN_SUCCESS else { usleep(35_000); continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 12)
            let rr = reply.withUnsafeMutableBytes { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnError }
                return read(av, 0x37, 0x51, base, 11)
            }
            if rr == KERN_SUCCESS, reply[2] == 0x02 {
                return (UInt16(reply[8]) << 8) | UInt16(reply[9])
            }
            usleep(30_000)
        }
        return nil
    }

    private static func writeVCP(_ code: UInt8, value: UInt16, to av: CFTypeRef) {
        guard let write = writeI2C else { return }
        let hi = UInt8((value >> 8) & 0xFF)
        let lo = UInt8(value & 0xFF)
        var pkt: [UInt8] = [0x84, 0x03, code, hi, lo, 0]
        pkt[5] = 0x6E ^ 0x51 ^ pkt[0] ^ pkt[1] ^ pkt[2] ^ pkt[3] ^ pkt[4]

        for _ in 0..<4 {
            _ = pkt.withUnsafeBytes { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnError }
                return write(av, 0x37, 0x51, base, UInt32(pkt.count))
            }
            usleep(30_000)
        }
    }

    /// Escurece TODOS os monitores conectados com força máxima (Gamma 0 + Native Brightness 0 + DDC Brilho/Contraste 0).
    static func dimAllDisplays() -> DimSnapshot {
        // 1. Gamma = 0 em TODOS os displays ativos (garante sinal 0% RGB imediatamente em todos os monitores).
        let displayIDs = activeDisplayIDs()
        for id in displayIDs {
            CGSetDisplayTransferByFormula(id, 0, 0, 1, 0, 0, 1, 0, 0, 1)
        }

        // 2. Brilho nativo do macOS (DisplayServices / CoreDisplay) = 0 para monitores compatíveis.
        var nativeStates: [NativeBrightnessState] = []
        for id in displayIDs {
            var current: Float = 0.7
            var got = false
            if let getDS = dsGetBrightness, getDS(id, &current) == 0 {
                got = true
            } else if let getCD = cdGetBrightness {
                let val = Float(getCD(id))
                if val > 0 { current = val; got = true }
            }
            if got {
                nativeStates.append(NativeBrightnessState(displayID: id, brightness: current))
                if let setDS = dsSetBrightness { _ = setDS(id, 0) }
                if let setCD = cdSetBrightness { setCD(id, 0) }
            }
        }

        // 3. DDC/CI: lê e zera Brilho (0x10) e Contraste (0x12) em TODOS os serviços externos.
        let services = externalServices()
        var ddcStates: [DisplayState] = []
        for (idx, av) in services.enumerated() {
            let b = readVCP(vcpBrightness, from: av) ?? 65
            let c = readVCP(vcpContrast, from: av) ?? 75
            ddcStates.append(DisplayState(index: idx, brightness: b, contrast: c))
            writeVCP(vcpBrightness, value: 0, to: av)
            writeVCP(vcpContrast, value: 0, to: av)
        }

        return DimSnapshot(ddcStates: ddcStates, nativeStates: nativeStates)
    }

    /// Restaura Gamma, brilho nativo e DDC/CI (Brilho + Contraste) originais de cada monitor.
    static func restoreAllDisplays(_ snapshot: DimSnapshot?) {
        // 1. Restaura Gamma original do sistema em todos os monitores.
        CGDisplayRestoreColorSyncSettings()

        // 2. Restaura brilho nativo se salvo.
        if let nativeStates = snapshot?.nativeStates {
            for item in nativeStates {
                if let setDS = dsSetBrightness { _ = setDS(item.displayID, item.brightness) }
                if let setCD = cdSetBrightness { setCD(item.displayID, Double(item.brightness)) }
            }
        }

        // 3. Restaura brilho e contraste via DDC/CI em todos os serviços externos.
        let services = externalServices()
        for (idx, av) in services.enumerated() {
            let state = snapshot?.ddcStates.first(where: { $0.index == idx })
            let b = state?.brightness ?? 65
            let c = state?.contrast ?? 75
            writeVCP(vcpBrightness, value: b, to: av)
            writeVCP(vcpContrast, value: c, to: av)
        }
    }
}
