import CDisplayPrivate
import Foundation
import IOKit

/// MCCS VCP codes SupremeDisplay uses.
enum VCP: UInt8, Sendable, CaseIterable {
    case brightness = 0x10
    case contrast = 0x12
    case inputSource = 0x60
    case volume = 0x62
    case mute = 0x8D
}

/// DDC/CI packet encoding (VESA DDC/CI 1.1), kept pure so it is unit-tested.
enum DDCPacket {
    static let destination: UInt8 = 0x6E  // display, write address
    static let source: UInt8 = 0x51  // host

    static func checksum(_ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(destination ^ source, ^)
    }

    /// "Set VCP feature": length|0x80, opcode 0x03, code, value hi, value lo, checksum.
    static func set(_ code: UInt8, value: UInt16) -> [UInt8] {
        let body: [UInt8] = [0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)]
        return body + [checksum(body)]
    }

    /// "Get VCP feature": length|0x80, opcode 0x01, code, checksum.
    static func get(_ code: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, code]
        return body + [checksum(body)]
    }

    /// Parses a "Get VCP feature reply" (as read back from I2C, starting with
    /// the source address byte). Returns nil for no reply or an unsupported code.
    static func parseReply(_ b: [UInt8], code: UInt8) -> (current: UInt16, maximum: UInt16)? {
        guard b.count >= 11, b[2] == 0x02, b[3] == 0x00, b[4] == code else { return nil }
        let maximum = UInt16(b[6]) << 8 | UInt16(b[7])
        let current = UInt16(b[8]) << 8 | UInt16(b[9])
        return maximum > 0 ? (current, maximum) : nil
    }

    /// Vendor, product and serial from an EDID block (bytes 8–15).
    static func identity(fromEDID edid: [UInt8]) -> DisplayKey? {
        guard edid.count >= 16 else { return nil }
        let vendor = UInt32(edid[8]) << 8 | UInt32(edid[9])
        let model = UInt32(edid[10]) | UInt32(edid[11]) << 8
        let serial = UInt32(edid[12]) | UInt32(edid[13]) << 8 | UInt32(edid[14]) << 16 | UInt32(edid[15]) << 24
        return DisplayKey(vendor: vendor, model: model, serial: serial)
    }
}

/// DDC/CI over the Apple Silicon display pipe. All I/O runs on one serial
/// queue: the bus is slow (~50 ms per read) and must not be interleaved.
final class DDCChannel: @unchecked Sendable {
    private let service: IOAVService
    private let queue: DispatchQueue
    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51

    private init(service: IOAVService, label: String) {
        self.service = service
        queue = DispatchQueue(label: "SupremeDisplay.ddc.\(label)", qos: .userInitiated)
    }

    /// The AV service for the external display `key`: exact EDID match first,
    /// then same make and model, then the only external one when EDIDs can't be read.
    static func forDisplay(_ key: DisplayKey) -> DDCChannel? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var sameModel: IOAVService?
        var unknown: [IOAVService] = []
        var externals = 0
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let service = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) else { continue }
            externals += 1
            if let edid = SDAVServiceCopyEDID(service) as Data?, let found = DDCPacket.identity(fromEDID: [UInt8](edid)) {
                if found == key { return DDCChannel(service: service, label: key.storageKey) }
                if found.sameModel(as: key), sameModel == nil { sameModel = service }
            } else {
                unknown.append(service)
            }
        }
        if let sameModel { return DDCChannel(service: sameModel, label: key.storageKey) }
        // Without EDIDs we can only be sure when there's a single external display.
        if externals == 1, let only = unknown.first { return DDCChannel(service: only, label: key.storageKey) }
        return nil
    }

    func read(_ code: VCP) async -> (current: UInt16, maximum: UInt16)? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readSync(code.rawValue)) }
        }
    }

    func write(_ code: VCP, _ value: UInt16) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.writeSync(code.rawValue, value)) }
        }
    }

    private func readSync(_ code: UInt8) -> (current: UInt16, maximum: UInt16)? {
        let request = DDCPacket.get(code)
        for _ in 0..<3 {
            guard IOAVServiceWriteI2C(service, Self.chipAddress, Self.dataAddress, request, UInt32(request.count)) == kIOReturnSuccess else {
                continue
            }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 12)
            if IOAVServiceReadI2C(service, Self.chipAddress, Self.dataAddress, &reply, UInt32(reply.count)) == kIOReturnSuccess,
               let value = DDCPacket.parseReply(reply, code: code)
            {
                return value
            }
            usleep(20_000)
        }
        return nil
    }

    private func writeSync(_ code: UInt8, _ value: UInt16) -> Bool {
        let packet = DDCPacket.set(code, value: value)
        var ok = false
        // Writes are sent twice: some monitors drop the first after idle.
        for _ in 0..<2 {
            ok = IOAVServiceWriteI2C(service, Self.chipAddress, Self.dataAddress, packet, UInt32(packet.count)) == kIOReturnSuccess || ok
            usleep(10_000)
        }
        return ok
    }
}
