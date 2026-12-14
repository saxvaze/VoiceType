import AppKit
import Combine
import ServiceManagement

/// The mic icon in the menu bar and its menu.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let engine: DictationEngine
    private let openSetup: () -> Void
    private var cancellable: AnyCancellable?

    var shortcutProblem: String?
    var lastTranscript: String?

    init(engine: DictationEngine, openSetup: @escaping () -> Void) {
        self.engine = engine
        self.openSetup = openSetup
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        updateIcon(.idle)
        cancellable = engine.$activity.sink { [weak self] in self?.updateIcon($0) }
    }

    private func updateIcon(_ activity: DictationEngine.Activity) {
        guard let button = item.button else { return }
        let listening = activity != .idle
        let image = NSImage(
            systemSymbolName: listening ? "mic.fill" : "mic",
            accessibilityDescription: listening ? "VoiceType is listening" : "VoiceType"
        )
        image?.isTemplate = !listening
        if listening {
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            button.image = image?.withSymbolConfiguration(config)
        } else {
            button.image = image
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = NSMenuItem(title: statusText(), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if let lastTranscript {
            let copy = NSMenuItem(title: "Copy Last Dictation", action: #selector(copyLast), keyEquivalent: "")
            copy.target = self
            copy.toolTip = lastTranscript
            menu.addItem(copy)
        }
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let setup = NSMenuItem(title: "Setup & Permissions…", action: #selector(showSetup), keyEquivalent: ",")
        setup.target = self
        menu.addItem(setup)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit VoiceType", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func statusText() -> String {
        if let shortcutProblem { return shortcutProblem }
        if !engine.isReady || !TextInserter.hasAccessibility { return "Setup needed" }
        switch engine.activity {
        case .listening: return "Listening…"
        case .finishing: return "Typing…"
        case .idle: return "Hold ⌘⇧Space to dictate"
        }
    }

    @objc private func copyLast() {
        guard let lastTranscript else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastTranscript, forType: .string)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn't change Launch at Login"
            NSApp.activate()
            alert.runModal()
        }
    }

    @objc private func showSetup() { openSetup() }
}
