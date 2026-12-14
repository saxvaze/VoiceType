# VoiceType

Hold **⌘⇧Space**, speak English, let go. What you said is typed into the text field you're in, in any app.

Speech is recognised on your Mac with Apple's built-in on-device recognizer (`SpeechAnalyzer`, macOS 26). No audio or text leaves the computer, and the app uses no third-party code.

## Install

```bash
./scripts/make-dmg.sh
```

This builds `dist/VoiceType.dmg`. Open it and drag **VoiceType** onto **Applications**. Then start VoiceType from Applications. It lives in the menu bar (mic icon) and has no Dock icon.

On first launch a setup window asks for three things:

1. **Microphone**: so it can hear you while you hold the shortcut.
2. **Accessibility**: so it can type into other apps. Turn VoiceType on in the list that opens.
3. **English speech model**: a one-time download from Apple. After that, recognition works offline.

You can reopen the setup window any time from the menu-bar icon → *Setup & Permissions…*. Turn on *Launch at Login* in the same menu.

## Using it

- Click into a text field, hold ⌘⇧Space and talk. A small bubble near the bottom of the screen shows what it hears.
- Release to insert. Taps shorter than 0.3 s are ignored.
- Your clipboard is borrowed for a moment to paste, then restored.
- Without Accessibility permission the text is copied to the clipboard instead, so you can paste it yourself.
- *Copy Last Dictation* in the menu gets the last result back.

## Development

```bash
xcodegen generate
```

```bash
xcodebuild test -scheme VoiceType -destination 'platform=macOS' -derivedDataPath build/DerivedData
```

| Folder | What's there |
| --- | --- |
| `VoiceType/App/` | Menu bar, floating bubble, setup window, app wiring |
| `VoiceType/Core/` | Global hotkey (Carbon), dictation engine (AVAudioEngine + SpeechAnalyzer), text insertion |
| `VoiceType/Logic/` | Small testable pieces: hold gating, transcript assembly, clipboard snapshot |
| `scripts/` | `make-dmg.sh`, `make-icon.swift` |

The app is signed with your Apple Development certificate (team set in `project.yml`). That keeps macOS permissions in place across rebuilds. Rebuild and reinstall after changes: quit VoiceType, run `make-dmg.sh`, and drag the new app into Applications.

## Limits

- English only.
- To give the DMG to other people without a Gatekeeper warning, the app has to be signed with a Developer ID and notarized, which needs a paid Apple Developer account. On your own Mac it opens normally.
- Pasting uses ⌘V. A few apps that block pasting (some password fields, some remote-desktop windows) won't receive the text.
