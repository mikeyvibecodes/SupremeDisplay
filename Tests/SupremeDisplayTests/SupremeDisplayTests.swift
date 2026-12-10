import Foundation
import Testing
@testable import SupremeDisplay

/// Modes as macOS reports them for the LG (trimmed from a real listing).
private let lgModes: [ModeInfo] = [
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 100, ioModeID: 97, isUsable: true),
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 100, ioModeID: 98, isUsable: true),
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 75, ioModeID: 99, isUsable: true),
    ModeInfo(width: 2560, height: 1080, pixelWidth: 2560, pixelHeight: 1080, refreshRate: 100, ioModeID: 61, isUsable: true),
    ModeInfo(width: 1280, height: 540, pixelWidth: 2560, pixelHeight: 1080, refreshRate: 100, ioModeID: 40, isUsable: true),
    ModeInfo(width: 1280, height: 540, pixelWidth: 1280, pixelHeight: 540, refreshRate: 100, ioModeID: 41, isUsable: true),
]

@Test func picksHiDPIAtRequestedRefresh() {
    let best = ModeMatcher.best(for: LGProfile.mode100, in: lgModes)
    #expect(best?.width == 2048)
    #expect(best?.isHiDPI == true)
    #expect(best?.refreshRate == 100)
}

@Test func fullColourHDRPicks75Hz() {
    #expect(ModeMatcher.best(for: LGProfile.mode75, in: lgModes)?.refreshRate == 75)
}

@Test func unusableModesAreIgnored() {
    let modes = [ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 100, ioModeID: 1, isUsable: false)]
    #expect(ModeMatcher.best(for: LGProfile.mode100, in: modes) == nil)
}

@Test func bothPresetsKeepTheSameUISize() {
    #expect(LGProfile.mode75.width == LGProfile.mode100.width)
    #expect(LGProfile.mode75.height == LGProfile.mode100.height)
}

@Test func duplicateModeCountsAsSatisfied() {
    // ID 98 is a duplicate of 97; switching between them would only flicker.
    #expect(ModeMatcher.satisfies(lgModes[1], target: LGProfile.mode100, in: lgModes))
    #expect(!ModeMatcher.satisfies(lgModes[2], target: LGProfile.mode100, in: lgModes))
    #expect(!ModeMatcher.satisfies(lgModes[3], target: LGProfile.mode100, in: lgModes))
}

@Test func hiDPIDistinguishedFromLowRes() {
    let target = ModeTarget(width: 1280, height: 540, hiDPI: true, refreshRate: 100)
    #expect(ModeMatcher.best(for: target, in: lgModes)?.ioModeID == 40)
}

@Test func nearestRefreshWhenExactMissing() {
    let target = ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 60)
    #expect(ModeMatcher.best(for: target, in: lgModes)?.refreshRate == 75)
}

@Test func missingSizeReturnsNil() {
    let target = ModeTarget(width: 1280, height: 832, hiDPI: true, refreshRate: 60)
    #expect(ModeMatcher.best(for: target, in: lgModes) == nil)
}

@Test func ddcSetPacketChecksum() {
    // Brightness 50: 84 03 10 00 32, checksum = 6E^51^84^03^10^00^32
    let body: [UInt8] = [0x84, 0x03, 0x10, 0x00, 0x32]
    let checksum = body.reduce(UInt8(0x6E ^ 0x51), ^)
    #expect(DDCPacket.set(VCP.brightness.rawValue, value: 50) == body + [checksum])
}

@Test func ddcGetPacket() {
    let body: [UInt8] = [0x82, 0x01, 0x10]
    let checksum = body.reduce(UInt8(0x6E ^ 0x51), ^)
    #expect(DDCPacket.get(0x10) == body + [checksum])
}

@Test func ddcParsesReply() {
    let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x46, 0x00, 0x00]
    let value = DDCPacket.parseReply(reply, code: 0x10)
    #expect(value?.current == 70)
    #expect(value?.maximum == 100)
}

@Test func ddcRejectsEmptyOrUnsupportedReply() {
    #expect(DDCPacket.parseReply([UInt8](repeating: 0, count: 12), code: 0x10) == nil)
    let unsupported: [UInt8] = [0x6E, 0x88, 0x02, 0x01, 0x10, 0, 0, 0, 0, 0, 0, 0]
    #expect(DDCPacket.parseReply(unsupported, code: 0x10) == nil)
}

@Test func lgIdentityMatchesEDID() {
    #expect(LGProfile.key.vendor == 7789)
    #expect(LGProfile.key.model == 23543)
}

@Test func defaultPresetIsSharpSDR() {
    #expect(PicturePreset.allCases.first == .sharp)
    #expect(PicturePreset.sharp.mode.refreshRate == 100)
}

@Test func hdrPresetsKeepTheirRates() {
    #expect(PicturePreset.hdr.hdr)
    #expect(PicturePreset.hdr.mode.refreshRate == 100)
    #expect(PicturePreset.hdrFullColour.mode.refreshRate == 75)
    #expect(!PicturePreset.sharp.hdr)
}

@Test func brightnessTableIsIdentityAt100() {
    let table = SoftwareBrightness.table(for: 1)
    #expect(abs(table[255] - 1) < 0.0001)
    #expect(abs(table[128] - 128.0 / 255) < 0.0001)
}

@Test func brightnessBoostScalesInLinearLight() {
    // 2× linear light = 2^(1/2.2) ≈ 1.37 encoded, not 2.0 (which clips).
    let table = SoftwareBrightness.table(for: 2)
    #expect(abs(Double(table[255]) - pow(2, 1 / 2.2)) < 0.0001)
    #expect(table[0] == 0)
    #expect(zip(table, table.dropFirst()).allSatisfy { $0 < $1 })
}

@Test func brightnessDimsInLinearLight() {
    #expect(abs(Double(SoftwareBrightness.table(for: 0.5)[255]) - pow(0.5, 1 / 2.2)) < 0.0001)
}
