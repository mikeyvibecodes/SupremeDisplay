import SwiftUI

/// The menu-bar panel.
struct PanelView: View {
    let manager: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if manager.displays.count > 1 { DisplayTabs(manager: manager) }
            if let display = manager.selected {
                DisplayCard(display: display)
                BrightnessCard(display: display)
                if display.control == .ddc { MonitorCard(display: display) }
                PresetsCard(display: display)
            } else {
                Card { Text("No display found.").foregroundStyle(.secondary) }
            }
            if manager.hasBuiltIn { MacBookCard(manager: manager) }
            SettingsCard(manager: manager)
            footer
        }
        .padding(14)
        .frame(width: 360)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.image).renderingMode(.template)
            Text("SupremeDisplay").font(.headline)
            Spacer()
            if let display = manager.selected { StatusPill(status: display.status) }
        }
    }

    private var footer: some View {
        HStack {
            Toggle("Open at login", isOn: Binding(get: { manager.launchAtLogin }, set: { manager.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)
            Spacer()
            Button("Re-apply") { manager.selected?.reapply() }
                .disabled(manager.selected == nil)
            Button("Quit") { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

// MARK: - Display picker

private struct DisplayTabs: View {
    let manager: DisplayManager

    var body: some View {
        HStack(spacing: 6) {
            ForEach(manager.displays) { display in
                let selected = manager.selected?.id == display.id
                Button { manager.selectedID = display.id } label: {
                    HStack(spacing: 5) {
                        Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                        Text(display.name).lineLimit(1)
                    }
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
                    .foregroundStyle(selected ? Color.accentColor : .primary)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Resolution

private struct DisplayCard: View {
    let display: DisplayState

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(display.name).font(.title3.weight(.semibold)).lineLimit(1)
                        if let current = display.current, current.isHiDPI { Badge("Sharp", color: .green) }
                    }
                    Text(display.current.map { "Looks like \($0.sizeLabel) · \($0.refreshLabel)" } ?? "—")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Row(symbol: "rectangle.expand.vertical", title: "Size") { sizeMenu }
                if display.refreshRates.count > 1 {
                    Row(symbol: "speedometer", title: "Refresh") {
                        let rates = display.refreshRates
                        let binding = Binding(get: { display.current?.refreshRate.rounded() ?? 0 },
                                              set: { display.selectRefresh($0) })
                        if rates.count <= 4 {
                            Picker("", selection: binding) {
                                ForEach(rates, id: \.self) { Text("\(Int($0))").tag($0) }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 190)
                            Text("Hz").font(.callout).foregroundStyle(.secondary)
                        } else {
                            Picker("", selection: binding) {
                                ForEach(rates, id: \.self) { Text("\(Int($0)) Hz").tag($0) }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
                        }
                    }
                }
                if display.hdrSupported {
                    ToggleRow(symbol: "sun.max", title: "HDR", subtitle: nil,
                              isOn: Binding(get: { display.hdrEnabled }, set: { display.setHDR($0) }))
                }
                ToggleRow(symbol: "lock", title: "Keep it this way",
                          subtitle: "Puts it back after sleep, replugging and macOS changes",
                          isOn: Binding(get: { display.config.lock }, set: { display.setLock($0) }))
                if let action = display.lastAction {
                    Text(action).font(.caption2).foregroundStyle(.tertiary).lineLimit(2)
                }
            }
        }
    }

    private var sizeMenu: some View {
        let sizes = display.sizes
        let sharp = sizes.filter(\.isHiDPI)
        let standard = sizes.filter { !$0.isHiDPI }
        return Menu {
            if let def = display.defaultSize {
                Button {
                    display.selectSize(def)
                } label: {
                    Text("\(display.isAtDefaultSize ? "✓ " : "")Default for display · \(def.sizeLabel)")
                }
                Divider()
            }
            if !sharp.isEmpty {
                Section("Sharp (rendered at 2×)") {
                    ForEach(sharp) { size in sizeButton(size) }
                }
            }
            if !standard.isEmpty {
                Section("Standard") {
                    ForEach(standard) { size in sizeButton(size) }
                }
            }
        } label: {
            Text(display.current.map { "\(display.isAtDefaultSize ? "Default · " : "")\($0.sizeLabel)\($0.isHiDPI ? "  ✦" : "")" } ?? "Choose…")
                .monospacedDigit()
        }
        .menuStyle(.button)
        .fixedSize()
    }

    private func sizeButton(_ size: ModeInfo) -> some View {
        let isCurrent = display.current.map { ModeTarget($0).sameSize(as: size) } ?? false
        return Button {
            display.selectSize(size)
        } label: {
            Text("\(isCurrent ? "✓ " : "")\(size.sizeLabel)\(display.isDefault(size) ? "  (Default)" : "")")
        }
    }
}

// MARK: - Brightness

private struct BrightnessCard: View {
    let display: DisplayState

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                if display.control == .probing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Checking monitor controls…").font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    LevelSlider(symbol: display.level <= 0.001 ? "moon.fill" : "sun.max.fill",
                                value: display.level, range: 0...max(display.maxLevel, 1),
                                boostFrom: display.canBoost ? 1 : nil) { display.setLevel($0) }
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var caption: String {
        var parts = [display.control.label]
        if display.canBoost {
            parts.append(display.isBuiltin ? "Above 100% uses XDR headroom (experimental)" : "Above 100% uses HDR headroom")
        } else if display.hdrSupported, !display.hdrEnabled {
            parts.append("Turn on HDR to go above 100%")
        }
        if display.level <= 0.001 { parts.append("Dimmed to black. Press ⌃⌥⌘↑ to brighten") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Monitor (DDC)

private struct MonitorCard: View {
    let display: DisplayState

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Monitor controls")
                if let contrast = display.ddcValues.contrast {
                    LevelSlider(symbol: "circle.lefthalf.filled", value: contrast) { display.setContrast($0) }
                }
                if let volume = display.ddcValues.volume {
                    HStack(spacing: 6) {
                        LevelSlider(symbol: display.ddcValues.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                    value: volume) { display.setVolume($0) }
                        if let muted = display.ddcValues.muted {
                            Button(muted ? "Unmute" : "Mute") { display.setMuted(!muted) }.controlSize(.small)
                        }
                    }
                }
                Row(symbol: "cable.connector", title: "Input") {
                    Menu(display.ddcValues.input.flatMap(InputSource.init(reported:))?.title ?? "Choose…") {
                        ForEach(InputSource.allCases) { input in
                            Button(input.title) { display.setInput(input) }
                        }
                    }
                    .menuStyle(.button)
                    .fixedSize()
                }
            }
        }
    }
}

// MARK: - Presets

private struct PresetsCard: View {
    let display: DisplayState
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle("Presets")
                    Spacer()
                    if !naming {
                        Button { naming = true } label: { Label("Save current", systemImage: "plus") }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                    }
                }
                if naming {
                    HStack(spacing: 6) {
                        TextField("Name, e.g. Movies", text: $name)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .onSubmit(save)
                        Button("Save", action: save).controlSize(.small).keyboardShortcut(.defaultAction)
                        Button("Cancel") { naming = false; name = "" }.controlSize(.small)
                    }
                }
                if display.config.presets.isEmpty, !naming {
                    Text("Save the current size, HDR and brightness to switch back in one click.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(display.config.presets) { preset in
                    PresetRow(preset: preset, active: display.matches(preset),
                              apply: { display.applyPreset(preset) },
                              delete: { display.deletePreset(preset) })
                }
            }
        }
    }

    private func save() {
        display.savePreset(named: name)
        name = ""
        naming = false
    }
}

private struct PresetRow: View {
    let preset: Preset
    let active: Bool
    let apply: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: apply) {
                HStack(spacing: 8) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(preset.name).font(.callout.weight(.medium))
                        Text(preset.summary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if hovering {
                Button(action: delete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Delete preset")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(active ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.03)))
        .onHover { hovering = $0 }
        .contextMenu { Button("Delete", role: .destructive, action: delete) }
    }
}

// MARK: - MacBook screen

private struct MacBookCard: View {
    let manager: DisplayManager

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                ToggleRow(symbol: "laptopcomputer.slash", title: "Turn off MacBook screen",
                          subtitle: subtitle,
                          isOn: Binding(get: { manager.builtInOff }, set: { manager.setBuiltInOff($0) }))
                    .disabled(!manager.canTurnOffBuiltIn && !manager.builtInOff)
            }
        }
    }

    private var subtitle: String {
        if !BuiltInScreen.isAvailable { return "Not supported on this macOS" }
        if manager.externals.isEmpty { return "Connect a monitor first" }
        if manager.builtInIsOff { return "Off. Comes back when you unplug the monitor, quit, or press ⌃⌥⌘B" }
        return "Like unplugging it: windows move to your monitor. Shortcut ⌃⌥⌘B turns it off and on"
    }
}

// MARK: - Settings

private struct SettingsCard: View {
    let manager: DisplayManager

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                ToggleRow(symbol: "keyboard", title: "Brightness keys control monitors",
                          subtitle: "The keys change the screen under your mouse. Shortcuts ⌃⌥⌘↑ ↓ always work",
                          isOn: Binding(get: { manager.brightnessKeys }, set: { manager.setBrightnessKeys($0) }))
                if manager.brightnessKeys, !manager.keysAllowed {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Needs permission to read the keys").font(.caption)
                        Spacer()
                        Button("Allow…") { BrightnessKeys.askForPermission() }.controlSize(.small)
                    }
                }
                ToggleRow(symbol: "textformat", title: "Crisp text",
                          subtitle: "Thinner, sharper letters. Apps update when reopened",
                          isOn: Binding(get: { manager.fontSmoothingOff }, set: { manager.setFontSmoothingOff($0) }))
            }
        }
    }
}

// MARK: - Components

private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

private struct Badge: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

private struct Row<Trailing: View>: View {
    let symbol: String
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
            Text(title).font(.callout).fixedSize()
            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct ToggleRow: View {
    let symbol: String
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary).padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}

private struct StatusPill: View {
    let status: DisplayState.Status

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
        case .free: .secondary
        case .unavailable, .failed: .orange
        }
    }
}

/// A slider with a live percentage. Above `boostFrom` it's tinted orange, and
/// it snaps to exactly `boostFrom` (100 %) when dragged close to it.
private struct LevelSlider: View {
    let symbol: String
    let value: Double
    var range: ClosedRange<Double> = 0...1
    var boostFrom: Double?
    let onChange: (Double) -> Void
    @State private var local: Double?

    /// Colour follows the number shown, so "100%" is never orange.
    private func isBoost(_ v: Double) -> Bool {
        guard let boostFrom else { return false }
        return (v * 100).rounded() > (boostFrom * 100).rounded()
    }

    private func snapped(_ v: Double) -> Double {
        guard let boostFrom, abs(v - boostFrom) < 0.02 else { return v }
        return boostFrom
    }

    var body: some View {
        let shown = local ?? value
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
            Slider(value: Binding(get: { shown }, set: { let v = snapped($0); local = v; onChange(v) }), in: range)
                .controlSize(.small)
                .tint(isBoost(shown) ? .orange : .accentColor)
            Text("\(Int((shown * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(isBoost(shown) ? .orange : .secondary)
                .frame(width: 38, alignment: .trailing)
        }
        .onChange(of: value) { local = nil }
    }
}
