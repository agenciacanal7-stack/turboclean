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
        let key: String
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

    // Tudo que mexe nos monitores roda nesta fila serial: o "restaurar" SEMPRE espera o "escurecer" terminar.
    private static let queue = DispatchQueue(label: "turboclean.ddc", qos: .userInitiated)
    nonisolated(unsafe) private static var snapshot: DimSnapshot?
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cancelDim = false
    private static var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelDim }
    private static let persistKey = "TurboClean.ddc.pendingRestore"
    private static let defaultBrightness: UInt16 = 70
    private static let defaultContrast: UInt16 = 75

    private static func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func externalServices() -> [(key: String, av: CFTypeRef)] {
        var services: [(key: String, av: CFTypeRef)] = []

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
                        var buf = [CChar](repeating: 0, count: 512)
                        IORegistryEntryGetPath(entry, kIOServicePlane, &buf)
                        let key = String(cString: buf)
                        services.append((key.isEmpty ? "svc\(services.count)" : key, av))
                    }
                }
            }
        }

        // Fallback: caso nenhum DCPAVServiceProxy tenha sido retornado, tenta o IOAVService padrão.
        if services.isEmpty, let createDef = createDefault, let av = createDef(kCFAllocatorDefault)?.takeRetainedValue() {
            services.append(("default", av))
        }
        return services
    }

    private static func readVCP(_ code: UInt8, from av: CFTypeRef, tries: Int = 3) -> UInt16? {
        guard let write = writeI2C, let read = readI2C else { return nil }
        var req: [UInt8] = [0x82, 0x01, code, 0]
        req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]

        for _ in 0..<tries {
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

    private static func writeVCPOnce(_ code: UInt8, value: UInt16, to av: CFTypeRef) {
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

    /// Escreve e CONFERE lendo de volta; repete até 4 vezes. Monitores que não aceitam leitura recebem as escritas mesmo assim.
    private static func setVCP(_ code: UInt8, value: UInt16, to av: CFTypeRef, cancellable: Bool = false) {
        for _ in 0..<3 {
            if cancellable && isCancelled { return }
            writeVCPOnce(code, value: value, to: av)
            usleep(120_000)
            guard let back = readVCP(code, from: av, tries: 1) else { continue }
            if abs(Int(back) - Int(value)) <= 2 { return }
        }
    }

    // MARK: - Persistência (recuperação se o app fechar/travar durante o blackout)

    private static func persist(_ snap: DimSnapshot) {
        let dict: [String: Any] = [
            "ddc": snap.ddcStates.map { ["k": $0.key, "b": Int($0.brightness), "c": Int($0.contrast)] as [String: Any] },
            "native": snap.nativeStates.map { ["id": Int($0.displayID), "b": Double($0.brightness)] as [String: Any] },
        ]
        UserDefaults.standard.set(dict, forKey: persistKey)
        UserDefaults.standard.synchronize()
    }

    private static func loadPersisted() -> DimSnapshot? {
        guard let dict = UserDefaults.standard.dictionary(forKey: persistKey) else { return nil }
        let ddc = (dict["ddc"] as? [[String: Any]] ?? []).compactMap { d -> DisplayState? in
            guard let k = d["k"] as? String, let b = d["b"] as? Int, let c = d["c"] as? Int else { return nil }
            return DisplayState(key: k, brightness: UInt16(clamping: b), contrast: UInt16(clamping: c))
        }
        let native = (dict["native"] as? [[String: Any]] ?? []).compactMap { d -> NativeBrightnessState? in
            guard let id = d["id"] as? Int, let b = d["b"] as? Double else { return nil }
            return NativeBrightnessState(displayID: CGDirectDisplayID(id), brightness: Float(b))
        }
        return DimSnapshot(ddcStates: ddc, nativeStates: native)
    }

    private static func clearPersisted() {
        UserDefaults.standard.removeObject(forKey: persistKey)
        UserDefaults.standard.synchronize()
    }

    // MARK: - API pública

    /// Escurece TODOS os monitores (Gamma 0 + brilho nativo 0 + DDC brilho/contraste 0), em fila serial.
    static func dimAllDisplaysAsync() {
        lock.lock(); cancelDim = false; lock.unlock()
        queue.async { dimSync() }
    }

    /// Restaura todos os monitores depois que qualquer escurecimento pendente terminar.
    static func restoreAllDisplaysAsync() {
        // Tela volta NA HORA (gamma) e qualquer escurecimento em andamento é cancelado.
        lock.lock(); cancelDim = true; lock.unlock()
        CGDisplayRestoreColorSyncSettings()
        queue.async { restoreSync() }
    }

    /// Versão bloqueante (usada ao fechar o app).
    static func restoreAllDisplaysBlocking() {
        lock.lock(); cancelDim = true; lock.unlock()
        CGDisplayRestoreColorSyncSettings()
        queue.sync { restoreSync() }
    }

    /// Chamar ao abrir o app: se o blackout foi interrompido (crash), devolve o brilho dos monitores.
    static func recoverIfNeeded() {
        queue.async {
            if snapshot != nil || loadPersisted() != nil { restoreSync() }
        }
    }

    // MARK: - Implementação (sempre dentro da fila)

    private static func dimSync() {
        if isCancelled { return }
        // 1. Gamma 0 em todos os displays: tela preta imediata.
        let displayIDs = activeDisplayIDs()
        for id in displayIDs {
            CGSetDisplayTransferByFormula(id, 0, 0, 1, 0, 0, 1, 0, 0, 1)
        }

        let services = externalServices()

        // 2. Guarda os valores originais UMA vez (se já existe snapshot pendente, preserva o original).
        if snapshot == nil {
            if let persisted = loadPersisted() {
                snapshot = persisted
            } else {
                var native: [NativeBrightnessState] = []
                for id in displayIDs {
                    var current: Float = 0.7
                    var got = false
                    if let getDS = dsGetBrightness, getDS(id, &current) == 0 {
                        got = true
                    } else if let getCD = cdGetBrightness {
                        let val = Float(getCD(id))
                        if val > 0 { current = val; got = true }
                    }
                    if got && current > 0.01 { native.append(NativeBrightnessState(displayID: id, brightness: current)) }
                }
                var ddc: [DisplayState] = []
                for svc in services {
                    let b = readVCP(vcpBrightness, from: svc.av)
                    let c = readVCP(vcpContrast, from: svc.av)
                    ddc.append(DisplayState(
                        key: svc.key,
                        brightness: (b ?? 0) > 0 ? b! : defaultBrightness,
                        contrast: (c ?? 0) > 0 ? c! : defaultContrast
                    ))
                }
                let snap = DimSnapshot(ddcStates: ddc, nativeStates: native)
                snapshot = snap
                persist(snap)
            }
        }

        if isCancelled { return }
        // 3. Zera brilho nativo.
        for id in displayIDs {
            if let setDS = dsSetBrightness { _ = setDS(id, 0) }
            if let setCD = cdSetBrightness { setCD(id, 0) }
        }

        // 4. Zera DDC de TODOS os monitores ao mesmo tempo.
        DispatchQueue.concurrentPerform(iterations: services.count) { i in
            let av = services[i].av
            setVCP(vcpBrightness, value: 0, to: av, cancellable: true)
            setVCP(vcpContrast, value: 0, to: av, cancellable: true)
        }
    }

    private static func restoreSync() {
        let snap = snapshot ?? loadPersisted()

        func pass() {
            // Gamma original em todos os monitores.
            CGDisplayRestoreColorSyncSettings()

            // Brilho nativo.
            if let natives = snap?.nativeStates {
                for item in natives {
                    if let setDS = dsSetBrightness { _ = setDS(item.displayID, item.brightness) }
                    if let setCD = cdSetBrightness { setCD(item.displayID, Double(item.brightness)) }
                }
            }

            // Sem snapshot (escurecimento cancelado antes de ler): não mexe no DDC, para não sobrescrever seus valores.
            guard snap != nil else { return }
            let services = externalServices()
            DispatchQueue.concurrentPerform(iterations: services.count) { i in
                let svc = services[i]
                let state = snap?.ddcStates.first(where: { $0.key == svc.key })
                    ?? (snap?.ddcStates.count == services.count ? snap?.ddcStates[i] : nil)
                let b = state?.brightness ?? defaultBrightness
                let c = state?.contrast ?? defaultContrast
                setVCP(vcpBrightness, value: b, to: svc.av)
                setVCP(vcpContrast, value: c, to: svc.av)
            }
        }

        // Duas passadas (a segunda corrige monitor que "dormiu" ou ignorou o primeiro comando).
        pass()
        usleep(1_200_000)
        pass()

        snapshot = nil
        clearPersisted()
    }
}
