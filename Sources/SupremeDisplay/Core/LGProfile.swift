import Foundation

/// Everything SupremeDisplay knows about the one monitor it is tuned for.
///
/// Measured on this Mac (MacBook Air M4, macOS 26.7):
/// - LG ULTRAWIDE, EDID vendor 0x1E6D model 0x5BF7 serial 24379, 2560×1080 panel,
///   56–100 Hz, ~245 nit "HDR10".
/// - Connected through a USB-C hub's HDMI port: DisplayPort alt mode with only
///   2 lanes at HBR2 (5.4 Gbps), then a DP→HDMI converter. DDC/CI does not get
///   through the converter.
/// - At 100 Hz (300 MHz pixel clock) that link carries RGB 8-bit SDR, but HDR
///   only as YCbCr 4:2:2 (limited range), which blurs coloured text edges.
///   At 75 Hz (236 MHz) it carries RGB 10-bit, including HDR.
/// - macOS generates "looks like 2048×864" HiDPI (4096×1728 backing) at
///   100/75/60/50 Hz but flags it hidden, so the public mode API never lists
///   it. SupremeDisplay reads and sets modes through the CGS mode list.
/// - 4096 px is the widest framebuffer this display pipe takes, so this is the
///   sharpest rendering available at this UI size.
enum LGProfile {
    static let name = "LG ULTRAWIDE"
    static let key = DisplayKey(vendor: 0x1E6D, model: 0x5BF7, serial: 24379)

    /// 2048×864 HiDPI at the panel's maximum refresh.
    static let mode100 = ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 100)

    /// Same size at the highest refresh where this link still carries HDR as
    /// full RGB 4:4:4 instead of chroma-subsampled YCbCr 4:2:2.
    static let mode75 = ModeTarget(width: 2048, height: 864, hiDPI: true, refreshRate: 75)
}

/// The picture presets the app offers for the LG. All keep the same UI size.
enum PicturePreset: String, Codable, CaseIterable, Sendable, Identifiable {
    /// HDR off at 100 Hz: full-range RGB 4:4:4, the sharpest text over this
    /// link. The default.
    case sharp
    /// HDR on at 100 Hz (what BetterDisplay ran). Over the hub, colour detail
    /// travels as YCbCr 4:2:2, which softens coloured text edges.
    case hdr
    /// HDR on at 75 Hz: HDR with full RGB 10-bit colour detail.
    case hdrFullColour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hdr: "HDR"
        case .hdrFullColour: "HDR, full colour"
        case .sharp: "Sharp text"
        }
    }

    var detail: String {
        switch self {
        case .hdr: "100 Hz · HDR on · 4:2:2 colour"
        case .hdrFullColour: "75 Hz · HDR on · full RGB 10-bit"
        case .sharp: "100 Hz · HDR off · full RGB 4:4:4"
        }
    }

    var symbol: String {
        switch self {
        case .hdr: "sun.max"
        case .hdrFullColour: "sparkles.tv"
        case .sharp: "textformat.size"
        }
    }

    var mode: ModeTarget {
        switch self {
        case .hdr, .sharp: LGProfile.mode100
        case .hdrFullColour: LGProfile.mode75
        }
    }

    var hdr: Bool { self != .sharp }
}
