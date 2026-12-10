import AppKit
import SwiftUI

/// The small brightness overlay shown on a display when its level changes
/// from the keyboard, like macOS's own.
@MainActor
final class BrightnessHUD {
    static let shared = BrightnessHUD()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(name: String, level: Double, maxLevel: Double, on id: CGDirectDisplayID) {
        guard let screen = Displays.screen(for: id) else { return }
        let size = NSSize(width: 220, height: 92)
        let panel = self.panel ?? makePanel(size: size)
        self.panel = panel
        panel.contentView = NSHostingView(rootView: HUDView(name: name, level: level, maxLevel: maxLevel))
        let frame = screen.visibleFrame
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + frame.height * 0.14, width: size.width, height: size.height),
                       display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled, let panel else { return }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 0 }
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private func makePanel(size: NSSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }
}

private struct HUDView: View {
    let name: String
    let level: Double
    let maxLevel: Double

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: level > 1 ? "sun.max.trianglebadge.exclamationmark" : level <= 0.001 ? "moon.fill" : "sun.max.fill")
                    .font(.system(size: 20, weight: .medium))
                Text("\(Int((level * 100).rounded()))%")
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
            }
            ProgressView(value: min(level, max(maxLevel, 1)), total: max(maxLevel, 1))
                .progressViewStyle(.linear)
                .tint(level > 1 ? .orange : .primary)
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(width: 220, height: 92)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
