# VoiceType Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A macOS menu-bar app: hold ⌘⇧Space to dictate English on-device; on release the text is pasted into the focused field.

**Architecture:** AppKit menu-bar app (`LSUIElement`). Carbon `RegisterEventHotKey` delivers press/release; `DictationEngine` streams mic audio into `SpeechAnalyzer`; `TextInserter` pastes via pasteboard + synthetic ⌘V and restores the clipboard. Pure logic (hold gating, transcript assembly, pasteboard snapshot) lives in small testable types.

**Tech Stack:** Swift 6 toolchain (language mode 5), AppKit + SwiftUI, Speech (`SpeechAnalyzer`), AVFoundation, Carbon HIToolbox, ServiceManagement, XcodeGen, `hdiutil`.

**Spec:** `docs/superpowers/specs/2026-12-14-voicetype-design.md`

## Global Constraints
- macOS deployment target 26.0; locale `en-US` only.
- No third-party packages; no network use.
- Bundle id `dev.voicekeyboard.voicetype`; team `M864YA3799`, Automatic signing (stable signature so Accessibility permission survives rebuilds).
- Not sandboxed (posting CGEvents into other apps needs it); hardened runtime with `com.apple.security.device.audio-input`.
- Hotkey ⌘⇧Space; minimum hold 0.3 s; wait for modifiers up ≤ 1.0 s before pasting.

## Review Focus
- Release before the speech model is ready → no crash, nothing inserted, pill disappears.
- Very short tap (< 0.3 s) → nothing inserted (PressGate test).
- Clipboard held an image/rich text → restored exactly after paste (TextInserter snapshot test with multiple types).
- Accessibility not granted → no silent failure: transcript copied to clipboard and status says so.
- Pressing again while the previous utterance is still finalizing → previous one is delivered or cancelled, never double-pasted (engine uses a generation counter).

---

### Task 1: Project scaffold + pure logic with tests

**Files:** Create `project.yml`, `VoiceType/Info.plist`, `VoiceType/VoiceType.entitlements`, `VoiceType/Logic/PressGate.swift`, `VoiceType/Logic/TranscriptAssembler.swift`, `VoiceType/Logic/PasteboardSnapshot.swift`, `Tests/LogicTests.swift`.

**Interfaces (produces):**
- `struct PressGate { init(minimumHold: TimeInterval = 0.3); mutating func press(at: Date); mutating func release(at: Date) -> Bool }` — `release` true only if a press is open and held ≥ minimum.
- `struct TranscriptAssembler { mutating func add(_ text: String, isFinal: Bool); var text: String }` — finalized + current volatile, trimmed.
- `struct PasteboardSnapshot { static func capture(_ pb: NSPasteboard) -> PasteboardSnapshot; func restore(to pb: NSPasteboard) }` — all items, all types, as Data.

- [ ] Tests: `testShortTapRejected` (0.2 s → false), `testHoldAccepted` (0.5 s → true), `testReleaseWithoutPress` (false); `testVolatileReplacedThenFinalized` ("hel" volatile, "hello " final, "wor" volatile → "hello wor"); `testSnapshotRestoresMultipleTypes` (named pasteboard with string + RTF → write other string → restore → both types equal).
- [ ] Run `xcodegen generate && xcodebuild test -scheme VoiceType -destination 'platform=macOS'` → fails, then implement → passes.

### Task 2: Hotkey, dictation engine, inserter
**Files:** `VoiceType/Core/HotKey.swift`, `VoiceType/Core/DictationEngine.swift`, `VoiceType/Core/TextInserter.swift`.
- `final class HotKey { init(keyCode: UInt32 = kVK_Space, modifiers: UInt32 = cmdKey|shiftKey, onPress: @escaping () -> Void, onRelease: @escaping () -> Void) }` (Carbon `kEventHotKeyPressed/Released`, ignores auto-repeat presses).
- `@MainActor final class DictationEngine: ObservableObject { @Published state: State (.needsSetup(String), .ready, .listening, .finishing, .failed(String)); @Published partial: String; func prepare() async; func begin(); func end(deliver: Bool) async -> String? }` — adapted from VoiceKeyboard `DictationService` (AudioGate, SpeechTranscriber/DictationTranscriber fallback, `modelRetention: .processLifetime`); engine started at `begin`, stopped after `end`.
- `enum TextInserter { static var hasAccessibility: Bool; static func insert(_ text: String) async -> Bool }` — snapshot, write, wait modifiers up (`CGEventSource.flagsState`), post ⌘V (`kVK_ANSI_V`), wait 0.25 s, restore. Without Accessibility: leave text on clipboard, return false.
- [ ] Build succeeds.

### Task 3: UI — menu bar, pill, setup window, launch at login
**Files:** `VoiceType/App/main.swift`, `AppDelegate.swift`, `MenuBar.swift`, `PillPanel.swift`, `SetupWindow.swift`.
- Status item icon `mic` / `mic.fill` (red tint while listening); menu: status text, Launch at Login (`SMAppService.mainApp`), Setup…, Quit.
- Pill: non-activating borderless `NSPanel`, `.statusBar` level, bottom-centre of the screen with the mouse, shows `partial` or "Listening…".
- Setup window shown on first launch or when anything is missing: Microphone (request), Accessibility (`AXIsProcessTrustedWithOptions` prompt + open Settings), speech model (download progress). Rechecks every 1 s.
- [ ] Build + launch; menu-bar icon appears.

### Task 4: Packaging
**Files:** `scripts/make-dmg.sh`, `README.md`.
- Release build to `build/`, stage `VoiceType.app` + `Applications` symlink, `hdiutil create -format UDZO` → `dist/VoiceType.dmg`.
- [ ] Script produces DMG; mount it, copy to /Applications, launch.
