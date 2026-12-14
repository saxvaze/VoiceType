import AppKit
import SwiftUI

/// A small floating bubble near the bottom of the screen that shows what VoiceType hears.
/// It never takes focus, so the text field you're dictating into stays focused.
@MainActor
final class PillPanel {
    private let panel: NSPanel
    private let model = PillModel()
    private var hideTask: Task<Void, Never>?
    private var isFlashing = false

    init(engine: DictationEngine) {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: PillView(model: model, engine: engine))
    }

    func showListening() {
        hideTask?.cancel()
        isFlashing = false
        model.message = nil
        present()
    }

    /// Shows a short message for a couple of seconds.
    func flash(_ message: String) {
        hideTask?.cancel()
        isFlashing = true
        model.message = message
        present()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            isFlashing = false
            hide()
        }
    }

    /// Hides the bubble, unless a flash message is still on screen.
    func hide() {
        guard !isFlashing else { return }
        panel.orderOut(nil)
        model.message = nil
    }

    private func present() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 60))
        }
        panel.orderFrontRegardless()
    }
}

@MainActor
final class PillModel: ObservableObject {
    @Published var message: String?
}

private struct PillView: View {
    @ObservedObject var model: PillModel
    @ObservedObject var engine: DictationEngine

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.message == nil ? "mic.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(model.message == nil ? .red : .orange)
                .symbolEffect(.pulse, isActive: model.message == nil && engine.activity == .listening)
            Text(displayText)
                .lineLimit(2)
                .truncationMode(.head)
                .foregroundStyle(.primary)
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var displayText: String {
        if let message = model.message { return message }
        if engine.activity == .finishing { return engine.partial.isEmpty ? "…" : engine.partial }
        return engine.partial.isEmpty ? "Listening…" : engine.partial
    }
}
