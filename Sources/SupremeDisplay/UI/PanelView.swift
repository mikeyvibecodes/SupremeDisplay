import SwiftUI

struct PanelView: View {
    @Bindable var controller: DisplayController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if controller.displayID == nil {
                disconnected
            } else {
                presetPicker
                Divider()
                brightness
                Divider()
                details
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 330)
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LGProfile.name).font(.headline)
                Text(controller.current.map { "Looks like \($0.summary)" } ?? "—")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            StatusPill(status: controller.status)
        }
    }

    private var disconnected: some View {
        Text("Connect the LG and SupremeDisplay will apply \(controller.preset.title.lowercased()) automatically.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(PicturePreset.allCases) { preset in
                PresetRow(preset: preset, selected: controller.preset == preset) {
                    controller.setPreset(preset)
                }
            }
            Toggle(isOn: Binding(get: { controller.lockEnabled }, set: { controller.setLock($0) })) {
                Text("Keep it locked").font(.callout)
                Text("Re-applies after sleep, reconnects and macOS changes")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private var brightness: some View {
        switch controller.hardware {
        case .probing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking monitor controls…").font(.callout).foregroundStyle(.secondary)
            }
        case let .ddc(brightness, contrast, volume, muted):
            VStack(alignment: .leading, spacing: 8) {
                LabeledSlider(symbol: "sun.max", value: brightness) { controller.setDDC(.brightness, $0) }
                if let contrast {
                    LabeledSlider(symbol: "circle.lefthalf.filled", value: contrast) { controller.setDDC(.contrast, $0) }
                }
                if let volume {
                    HStack {
                        LabeledSlider(symbol: muted == true ? "speaker.slash" : "speaker.wave.2", value: volume) {
                            controller.setDDC(.volume, $0)
                        }
                        if let muted {
                            Button(muted ? "Unmute" : "Mute") { controller.setDDC(.mute, muted ? 0 : 1) }
                                .controlSize(.small)
                        }
                    }
                }
                Text("Hardware controls (DDC)").font(.caption).foregroundStyle(.secondary)
            }
        case .softwareOnly:
            VStack(alignment: .leading, spacing: 6) {
                LabeledSlider(symbol: "sun.max", value: controller.effectiveBrightness,
                              range: SoftwareBrightness.minimum...max(controller.maxBrightness, 1)) {
                    controller.setSoftwareBrightness($0)
                }
                Text(controller.maxBrightness > 1.01
                    ? "Above 100% brightens into the LG's HDR headroom (up to \(Int((controller.maxBrightness * 100).rounded()))%). Software control: your hub blocks the LG's own brightness."
                    : "Turn on an HDR preset to go above 100%. Software control: your hub blocks the LG's own brightness.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let current = controller.current {
                DetailRow(label: "Rendering", value: "\(current.backingLabel) → 2560 × 1080 panel")
            }
            DetailRow(label: "HDR", value: controller.hdrSupported ? (controller.hdrEnabled ? "On" : "Off") : "Not supported")
            if let link = controller.link {
                DetailRow(label: "Link", value: link.summary)
            }
            if let builtIn = controller.builtInSummary {
                DetailRow(label: "MacBook", value: "\(builtIn) (untouched)")
            }
            Toggle(isOn: Binding(get: { controller.fontSmoothingOff }, set: { controller.setFontSmoothingOff($0) })) {
                Text("Crisp text rendering").font(.callout)
                Text("Font smoothing off; apps pick it up after relaunch")
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(.top, 4)
        }
    }

    private var footer: some View {
        HStack {
            Toggle("Open at login", isOn: Binding(get: { controller.launchAtLogin }, set: { controller.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)
                .controlSize(.small)
            Spacer()
            Button("Re-apply") { controller.reapply() }
                .controlSize(.small)
                .disabled(controller.displayID == nil)
            Button("Quit") { NSApp.terminate(nil) }
                .controlSize(.small)
        }
    }
}

// MARK: - Components

private struct PresetRow: View {
    let preset: PicturePreset
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: preset.symbol)
                    .frame(width: 20)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.title).font(.callout.weight(.medium))
                    Text(preset.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
            )
        }
        .buttonStyle(.plain)
    }
}

private struct StatusPill: View {
    let status: DisplayController.Status

    var body: some View {
        Text(status.label)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }

    private var color: Color {
        switch status {
        case .locked: .green
        case .applying: .blue
        case .paused, .disconnected: .secondary
        case .unavailable, .failed: .orange
        }
    }
}

private struct LabeledSlider: View {
    let symbol: String
    let value: Double
    var range: ClosedRange<Double> = 0...1
    let onChange: (Double) -> Void
    @State private var local: Double?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
            Slider(value: Binding(get: { local ?? value }, set: { local = $0; onChange($0) }), in: range)
                .controlSize(.small)
            Text("\(Int(((local ?? value) * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
        .onChange(of: value) { local = nil }
    }
}

private struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }
}
