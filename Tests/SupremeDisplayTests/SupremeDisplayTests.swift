import CoreGraphics
import Foundation
import Testing
@testable import SupremeDisplay

/// Modes as macOS reports them for a 2560×1080 ultrawide (trimmed from a real listing).
private let ultrawide: [ModeInfo] = [
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 100, ioModeID: 97, isUsable: true),
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 100, ioModeID: 98, isUsable: true),
    ModeInfo(width: 2048, height: 864, pixelWidth: 4096, pixelHeight: 1728, refreshRate: 75, ioModeID: 99, isUsable: true),
    ModeInfo(width: 2560, height: 1080, pixelWidth: 2560, pixelHeight: 1080, refreshRate: 100, ioModeID: 61, isUsable: true),
    ModeInfo(width: 2560, height: 1080, pixelWidth: 2560, pixelHeight: 1080, refreshRate: 60, ioModeID: 62, isUsable: true),
    ModeInfo(width: 1280, height: 540, pixelWidth: 2560, pixelHeight: 1080, refreshRate: 100, ioModeID: 40, isUsable: true),
    ModeInfo(width: 1280, height: 540, pixelWidth: 1280, pixelHeight: 540, refreshRate: 100, ioModeID: 41, isUsable: true),
    ModeInfo(width: 3840, height: 2160, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 30, ioModeID: 5, isUsable: false),
]

private let sharp100 = ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 100)

// MARK: - Mode matching

@Test func picksHiDPIAtRequestedRefresh() {
    let best = ModeMatcher.best(for: sharp100, in: ultrawide)
    #expect(best?.width == 2048)
    #expect(best?.isHiDPI == true)
    #expect(best?.refreshRate == 100)
}

@Test func picksRequestedLowerRefresh() {
    var target = sharp100
    target.refreshRate = 75
    #expect(ModeMatcher.best(for: target, in: ultrawide)?.ioModeID == 99)
}

@Test func unusableModesAreIgnored() {
    let target = ModeTarget(width: 3840, height: 2160, hiDPI: false, refreshRate: 30)
    #expect(ModeMatcher.best(for: target, in: ultrawide) == nil)
    #expect(!ModeMatcher.sizes(in: ultrawide).contains { $0.width == 3840 })
}

@Test func duplicateModeCountsAsSatisfied() {
    // ID 98 duplicates 97; switching between them would only flicker.
    #expect(ModeMatcher.satisfies(ultrawide[1], target: sharp100, in: ultrawide))
    #expect(!ModeMatcher.satisfies(ultrawide[2], target: sharp100, in: ultrawide))
    #expect(!ModeMatcher.satisfies(ultrawide[3], target: sharp100, in: ultrawide))
}

@Test func hiDPIDistinguishedFromLowRes() {
    let target = ModeTarget(width: 1280, height: 540, hiDPI: true, refreshRate: 100)
    #expect(ModeMatcher.best(for: target, in: ultrawide)?.ioModeID == 40)
}

@Test func nearestRefreshWhenExactMissing() {
    var target = sharp100
    target.refreshRate = 60
    #expect(ModeMatcher.best(for: target, in: ultrawide)?.refreshRate == 75)
}

@Test func missingSizeReturnsNil() {
    #expect(ModeMatcher.best(for: ModeTarget(width: 1280, height: 832, hiDPI: true, refreshRate: 60), in: ultrawide) == nil)
}

@Test func sizesAreDistinctAndLargestFirst() {
    let sizes = ModeMatcher.sizes(in: ultrawide)
    #expect(sizes.map(\.sizeLabel) == ["2560 × 1080", "2048 × 864", "1280 × 540", "1280 × 540"])
    #expect(sizes.filter { $0.width == 1280 }.map(\.isHiDPI).sorted { !$0 && $1 } == [false, true])
    #expect(ModeMatcher.sizes(in: ultrawide, hiDPIOnly: true).allSatisfy { $0.isHiDPI })
}

@Test func refreshRatesHighestFirst() {
    #expect(ModeMatcher.refreshRates(for: sharp100, in: ultrawide) == [100, 75])
}

@Test func fastestPicksTopRefresh() {
    let size = ultrawide[4]  // 2560×1080 @60
    #expect(ModeMatcher.fastest(size, in: ultrawide).refreshRate == 100)
}

@Test func targetFromModeRoundsRefresh() {
    var mode = ultrawide[0]
    mode.refreshRate = 59.94
    #expect(ModeTarget(mode).refreshRate == 60)
}

// MARK: - Command line

@Test func parsesModeSpecs() {
    #expect(CLI.parseMode("2048x864@100", hiDPI: true) == ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 100))
    #expect(CLI.parseMode("1920X1080", hiDPI: false)?.refreshRate == 0)
    #expect(CLI.parseMode("wide", hiDPI: true) == nil)
    #expect(CLI.parseMode("0x10", hiDPI: true) == nil)
}

// MARK: - DDC

@Test func ddcSetPacketChecksum() {
    // Brightness 50: 84 03 10 00 32, checksum = 6E^51^84^03^10^00^32
    let body: [UInt8] = [0x84, 0x03, 0x10, 0x00, 0x32]
    let checksum = body.reduce(UInt8(0x6E ^ 0x51), ^)
    #expect(DDCPacket.set(VCP.brightness.rawValue, value: 50) == body + [checksum])
}

@Test func ddcGetPacket() {
    let body: [UInt8] = [0x82, 0x01, 0x60]
    #expect(DDCPacket.get(VCP.inputSource.rawValue) == body + [body.reduce(UInt8(0x6E ^ 0x51), ^)])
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
    let wrongCode: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x12, 0, 0, 0x64, 0, 0x46, 0, 0]
    #expect(DDCPacket.parseReply(wrongCode, code: 0x10) == nil)
}

@Test func edidIdentityMatchesCoreGraphicsNumbers() {
    // An LG EDID header: vendor 1E6D, product 5BF7 (little-endian), serial 24379.
    var edid = [UInt8](repeating: 0, count: 128)
    edid[8] = 0x1E; edid[9] = 0x6D
    edid[10] = 0xF7; edid[11] = 0x5B
    edid[12] = 0x3B; edid[13] = 0x5F; edid[14] = 0; edid[15] = 0
    #expect(DDCPacket.identity(fromEDID: edid) == DisplayKey(vendor: 0x1E6D, model: 0x5BF7, serial: 24379))
    #expect(DDCPacket.identity(fromEDID: [0, 1, 2]) == nil)
}

@Test func inputSourceIgnoresHighByte() {
    #expect(InputSource(reported: 0x0111) == .hdmi1)
    #expect(InputSource(reported: 0x0F) == .displayPort1)
    #expect(InputSource(reported: 0x99) == nil)
}

// MARK: - Brightness

@Test func brightnessKeysStepOnAGrid() {
    #expect(BrightnessMath.stepped(0.5, up: true, maximum: 1) == 0.5625)
    #expect(BrightnessMath.stepped(0.5, up: false, maximum: 1) == 0.4375)
    // Off-grid values snap first, so a press always lands on the grid.
    #expect(BrightnessMath.stepped(0.51, up: true, maximum: 1) == 0.5625)
}

@Test func brightnessKeysStopAtTheEnds() {
    #expect(BrightnessMath.stepped(0, up: false, maximum: 1) == 0)
    #expect(BrightnessMath.stepped(1, up: true, maximum: 1) == 1)
    // With HDR headroom the keys keep going past 100 %.
    #expect(BrightnessMath.stepped(1, up: true, maximum: 2) == 1.0625)
    #expect(BrightnessMath.stepped(2, up: true, maximum: 2) == 2)
}

@Test func brightnessSplitsBetweenHardwareAndGamma() {
    func split(_ level: Double, _ hardware: Bool) -> [Double] {
        let s = BrightnessMath.split(level, hasHardware: hardware)
        return [s.hardware, s.gain]
    }
    #expect(split(0.4, true) == [0.4, 1])
    #expect(split(1.5, true) == [1, 1.5])
    #expect(split(0.4, false) == [1, 0.4])
    #expect(split(0, false) == [1, 0])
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

@Test func dimToBlackIsAllZero() {
    #expect(SoftwareBrightness.table(for: 0).allSatisfy { $0 == 0 })
    #expect(abs(Double(SoftwareBrightness.table(for: 0.5)[255]) - pow(0.5, 1 / 2.2)) < 0.0001)
}

// MARK: - Brightness keys

@Test func decodesBrightnessKeys() {
    // data1 = keyCode << 16 | keyState << 8; state 0x0A = down, 0x0B = up.
    let upPress = BrightnessKeyDecoder.decode(subtype: 8, data1: 2 << 16 | 0x0A << 8)
    #expect(upPress?.up == true && upPress?.down == true)
    let downRelease = BrightnessKeyDecoder.decode(subtype: 8, data1: 3 << 16 | 0x0B << 8)
    #expect(downRelease?.up == false && downRelease?.down == false)
    #expect(BrightnessKeyDecoder.decode(subtype: 8, data1: 16 << 16 | 0x0A << 8) == nil)  // play/pause
    #expect(BrightnessKeyDecoder.decode(subtype: 7, data1: 2 << 16 | 0x0A << 8) == nil)
    #expect(BrightnessKeyDecoder.decode(keyCode: 144) == true)
    #expect(BrightnessKeyDecoder.decode(keyCode: 145) == false)
    #expect(BrightnessKeyDecoder.decode(keyCode: 0) == nil)
}

// MARK: - Settings

@MainActor
private func freshSettings(legacy: [String: Any]? = nil) -> Settings {
    let suite = "SupremeDisplayTests.\(UUID().uuidString)"
    let legacySuite = "SupremeDisplayTests.legacy.\(UUID().uuidString)"
    if let legacy, let old = UserDefaults(suiteName: legacySuite) {
        legacy.forEach { old.set($1, forKey: $0) }
    }
    return Settings(defaults: UserDefaults(suiteName: suite)!, legacySuite: legacySuite)
}

@MainActor @Test func configsAreStoredPerDisplay() {
    let settings = freshSettings()
    let lg = DisplayKey(vendor: 0x1E6D, model: 0x5BF7, serial: 1)
    let other = DisplayKey(vendor: 0x10AC, model: 0x4321, serial: 9)
    var config = DisplayConfig()
    config.lock = true
    config.mode = sharp100
    settings.setConfig(config, for: lg)
    #expect(settings.config(for: lg) == config)
    #expect(settings.config(for: other) == nil)
    // A replacement unit of the same model gets the same settings.
    #expect(settings.config(for: DisplayKey(vendor: 0x1E6D, model: 0x5BF7, serial: 2))?.mode == sharp100)
}

@Test func configDecodesOlderPartialJSON() throws {
    let json = Data(#"{"lock": true}"#.utf8)
    let config = try JSONDecoder().decode(DisplayConfig.self, from: json)
    #expect(config.lock)
    #expect(config.brightness == 1)
    #expect(config.presets.isEmpty)
    #expect(config.mode == nil)
}

@MainActor @Test func importsTheLGOnlyBuildOnce() {
    let settings = freshSettings(legacy: ["picturePreset": "hdrFullColour", "lockEnabled": true, "softwareBrightness": 1.4])
    let config = settings.legacyConfig(currentMode: ultrawide[0])
    #expect(config?.lock == true)
    #expect(config?.mode == ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 75))
    #expect(config?.hdr == true)
    #expect(config?.brightness == 1.4)
    #expect(settings.legacyConfig(currentMode: ultrawide[0]) == nil)  // only once
}

@MainActor @Test func noLegacySettingsMeansNoImport() {
    #expect(freshSettings().legacyConfig(currentMode: nil) == nil)
}

@Test func presetSummaryReadsNaturally() {
    let preset = Preset(name: "Movies", mode: sharp100, hdr: true, brightness: 1.25)
    #expect(preset.summary == "2048 × 864 HiDPI · 100 Hz · HDR on · 125%")
}

@Test func placeholderDisplayIsNotAMonitor() {
    // Seen when the LG was unplugged with the MacBook screen off: vendor 'unkn', model 'virt'.
    #expect(Displays.isPlaceholder(vendor: 0x756E_6B6E, model: 0x7669_7274))
    #expect(!Displays.isPlaceholder(vendor: 0x1E6D, model: 0x5BF7))  // LG
    #expect(!Displays.isPlaceholder(vendor: 0x610, model: 0xA050))   // Apple built-in
}
