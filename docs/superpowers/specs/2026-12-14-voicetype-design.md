# VoiceType — design (short)

## Intent
Hold ⌘⇧Space, speak English, release: the words are typed into whichever text field has focus, in any app. Makes writing faster when typing is a chore. Voice never leaves the Mac.

## Goals
- Global hold-to-talk on ⌘⇧Space (press = start, release = stop and insert).
- Fully on-device recognition with Apple's `SpeechAnalyzer` (macOS 26), English (en-US) only.
- Installs like a normal Mac app: a DMG with drag-to-Applications.

## Non-goals
- Other languages, custom shortcuts, cloud services, third-party libraries, notarization (needs a paid Apple Developer account).

## Anti-goals
- Audio or text sent off the machine.
- Typing stray characters into apps (taps under ~0.3 s insert nothing; nothing is typed while ⌘ is still held).
- Losing whatever the user had on the clipboard.

## Approaches
1. **SpeechAnalyzer + Carbon hotkey + paste (chosen).** `RegisterEventHotKey` gives press *and* release events for ⌘⇧Space without Input Monitoring permission; text inserted on release by putting it on the pasteboard, posting ⌘V via `CGEvent`, then restoring the previous pasteboard contents. Works in virtually every app; needs Accessibility permission.
2. Typing characters with `CGEvent` unicode key events: no clipboard touch, but slow for long text and unreliable in some apps (Electron, terminals). Rejected as primary.
3. Accessibility API `AXSelectedText` set: elegant but many apps (browsers, Electron) ignore it. Rejected.

Older `SFSpeechRecognizer` with `requiresOnDeviceRecognition` was the fallback option; not needed on macOS 26.

## Design
- **Menu-bar app** (`LSUIElement`), no Dock icon. Mic icon; filled/red while listening. Menu: status line, "Launch at login" (SMAppService), "Permissions…", Quit.
- **Floating pill** (non-activating `NSPanel`, bottom-centre of the screen with the mouse) shows the live transcript while listening; never steals focus.
- **First-launch window** walks through Microphone and Accessibility permission, and downloads the English speech model if missing.
- **Engine:** adapted from VoiceKeyboard's `DictationService` — AVAudioEngine tap → converter → `SpeechTranscriber` (fallback `DictationTranscriber`), model kept loaded for the process lifetime. Mic opened only while the key is held (orange mic indicator only then).
- **On release:** finalize the analyzer, wait for the ⌘/⇧ keys to be up (short poll, ≤1 s), then paste. Whitespace-trimmed; empty result inserts nothing.
- **Build:** Swift, XcodeGen project (`project.yml`), `scripts/make-dmg.sh` builds Release with ad-hoc/automatic signing and makes the DMG with `hdiutil` (Applications symlink).

## Left to the builder
Icon artwork, exact pill styling, minor timing constants.
