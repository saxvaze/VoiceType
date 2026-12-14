import AppKit
import AVFoundation
import SwiftUI

/// The first-launch window: microphone, Accessibility, and the English speech model.
@MainActor
final class SetupWindowController {
    private let engine: DictationEngine
    private var window: NSWindow?

    init(engine: DictationEngine) {
        self.engine = engine
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "VoiceType Setup"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SetupView(engine: engine) { [weak window] in
                window?.close()
            })
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SetupView: View {
    @ObservedObject var engine: DictationEngine
    let close: () -> Void

    @State private var micAuthorized = false
    @State private var micDenied = false
    @State private var accessibility = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Hold ⌘⇧Space and speak").font(.title2.bold())
                Text("When you let go, VoiceType types what you said into the field you're in. Speech is recognised on this Mac. Nothing is sent anywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            step(
                done: micAuthorized,
                title: "Microphone",
                detail: micDenied
                    ? "Access was turned off. Turn on VoiceType in System Settings › Privacy & Security › Microphone."
                    : "So VoiceType can hear you while you hold the shortcut.",
                button: micDenied ? "Open Settings" : "Allow"
            ) {
                if micDenied {
                    open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                } else {
                    Task { _ = await engine.requestMicrophone(); refresh() }
                }
            }

            step(
                done: accessibility,
                title: "Accessibility",
                detail: "So VoiceType can type into other apps. Turn on VoiceType in the list that opens.",
                button: "Open Settings"
            ) {
                let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
                open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            }

            step(
                done: engine.modelState == .installed,
                title: "English speech model",
                detail: modelDetail,
                button: engine.modelState == .downloading ? nil : "Download",
                busy: engine.modelState == .downloading || engine.modelState == .checking
            ) {
                Task { await engine.installModel() }
            }

            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(allDone ? "Done" : "Close", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear(perform: refresh)
        .onReceive(timer) { _ in refresh() }
    }

    private var allDone: Bool { micAuthorized && accessibility && engine.modelState == .installed }

    private var modelDetail: String {
        switch engine.modelState {
        case .checking: return "Checking…"
        case .notInstalled: return "A one-time download from Apple. After that, recognition works offline."
        case .downloading: return "Downloading…"
        case .installed: return "Installed. Recognition runs offline."
        case .failed(let message): return message
        }
    }

    private func refresh() {
        micAuthorized = engine.microphoneAuthorized
        micDenied = engine.microphoneDenied
        accessibility = TextInserter.hasAccessibility
        if engine.modelState != .installed { Task { await engine.refreshModelState() } }
    }

    private func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    @ViewBuilder
    private func step(
        done: Bool, title: String, detail: String, button: String?, busy: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(done ? .green : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !done {
                if busy {
                    ProgressView().controlSize(.small)
                } else if let button {
                    Button(button, action: action)
                }
            }
        }
    }
}
