import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = DictationEngine()
    private var hotKey: HotKey?
    private var gate = PressGate()
    private let deliveries = SerialJobQueue()
    private var menuBar: MenuBar!
    private var pill: PillPanel!
    private var setup: SetupWindowController!
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        pill = PillPanel(engine: engine)
        setup = SetupWindowController(engine: engine)
        menuBar = MenuBar(engine: engine, openSetup: { [weak self] in self?.setup.show() })

        hotKey = HotKey(
            onPress: { [weak self] in MainActor.assumeIsolated { self?.hotKeyPressed() } },
            onRelease: { [weak self] in MainActor.assumeIsolated { self?.hotKeyReleased() } }
        )
        menuBar.shortcutProblem = hotKey?.registrationError

        Task {
            await engine.refreshModelState()
            if !engine.isReady || !TextInserter.hasAccessibility { setup.show() }
        }
    }

    // Opening the app again from Finder or Launchpad shows the setup window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        setup.show()
        return false
    }

    private func hotKeyPressed() {
        guard !gate.isPressed else { return } // auto-repeat
        gate.press(at: Date())
        if engine.begin() {
            pill.showListening()
        } else if let error = engine.lastError {
            pill.flash(error)
        } else {
            // Don't open the setup window here: it would take focus away from the field.
            pill.flash("Finish setup first: click the mic in the menu bar")
        }
    }

    private func hotKeyReleased() {
        let longEnough = gate.release(at: Date())
        guard let finishing = engine.end(deliver: longEnough) else {
            if engine.activity == .idle { pill.hide() }
            return
        }
        // One delivery at a time, in order, so clipboard borrow/restore never overlaps.
        deliveries.enqueue { [weak self] in
            guard let self else { return }
            let text = await finishing.value
            if self.engine.activity == .idle { self.pill.hide() }
            guard let text else { return }
            // Never paste while a new hold is open: ⌘⇧ held down would turn ⌘V into another shortcut.
            while self.gate.isPressed {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if await TextInserter.insert(text) == .copiedOnly {
                self.pill.flash("Copied — allow Accessibility so VoiceType can type for you")
            }
            self.menuBar.lastTranscript = text
        }
    }
}
