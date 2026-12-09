# The app

This page explains how the LocalFlow menu-bar app behaves and why: what the shortcut does, how the app watches the keyboard without recording it, how the pill and live text work, how the text is pasted and the clipboard given back, what the app refuses to do, which permissions it needs, how it is signed, installed and benchmarked. The code is in [`app/`](../app/). See [engine.md](engine.md) for the engine and [troubleshooting.md](troubleshooting.md) for fixes.

## A dictation from the shortcut's point of view

[`SessionMachine`](../engine/Sources/LocalFlowCore/SessionMachine.swift) decides, as pure logic: events go in with their time, and effects (*record*, *finish*, *discard*) come out. [`DictationController`](../app/Sources/Session/DictationController.swift) carries them out.

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Hold: shortcut down
    Hold --> Processing: release after 0.3 s or more
    Hold --> Tapped: release before 0.3 s
    Tapped --> HandsFree: second press within 0.4 s
    Tapped --> Idle: 0.4 s pass
    HandsFree --> Processing: press again
    Hold --> Idle: other key, click or Esc
    Processing --> Idle: pasted or Esc
```

| You do | What happens |
|---|---|
| Hold the key for 0.3 s or more, then let go | The recording is finished and turned into text |
| Tap twice within 0.4 s | Hands-free. Tap once more to finish |
| Tap once and wait | Nothing. The recording is dropped quietly |
| Press another key while holding, or click or scroll in the first second | It was an ordinary shortcut such as ⌘C or a ⌘-click. The recording is dropped quietly |
| Press Esc | "Cancelled". Works until the paste is sent, including while the text is still being made |
| Reach the time limit | A "30 seconds left" notice, then it finishes and pastes |

The time limit is 5 minutes by default and can be 2, 5, 10 or 20. Settings can change what a short tap does: hands-free on one tap, or nothing. Esc is taken from other apps only while there is something to cancel.

## Two event taps

An **event tap** is a macOS hook that lets an app see keyboard and mouse events. [`HotkeyTap`](../app/Sources/Hotkey/HotkeyTap.swift) uses two, on their own thread.

1. The first sees only modifier changes, enough to notice Right ⌘, Right ⌥ or Fn. It is always on.
2. The second sees key presses, clicks and scrolls. It is **switched off** except while the shortcut is held or a dictation can be cancelled.

So the app is not watching your keys the rest of the time. Even then it reports only "Esc" or "some other key", never which key. It swallows Esc only when Esc will cancel something, and ignores the ⌘V it sends itself. After sleep, or if macOS switches a tap off, the app re-enables it and handles a missed key release.

The default hold key is Right ⌘, which types nothing. Right ⌥ and Fn are options. With Fn, set *Press 🌐 key to* in System Settings → Keyboard to "Do Nothing".

## The pill and live text

The pill is a small capsule that never takes focus, ignores clicks and shows over full-screen apps. It shows a waveform while listening, a spinner while finishing, or a short notice.

With **live text** on (the default), the pill widens to show up to three lines of the newest words, redrawn at most ten times a second:

1. **Grey**: provisional words, which may still change.
2. **Dark**: settled words.
3. **Cleaned**: after you let go, the final text appears for about 0.6 s as it is pasted. The paste never waits for it.

Live text cost 0.1 ms at the median. Nothing is typed into your app until the final paste.

### Finding the cursor

[`Focus`](../app/Sources/Paste/Focus.swift) asks the accessibility interface where the text cursor is, so the pill can sit below it (or above, near the bottom of the screen). It tries, in order:

1. The selected text marker range (web pages).
2. The bounds of the selected range.
3. The end of the previous character, because many apps report nothing for an empty selection.
4. The text field's frame, if under 80 points tall.
5. Otherwise the mouse position.

Each question has a 0.1 s limit, and the lookup gives up after about 150 ms. It runs off the main thread, so recording never waits. The same lookup tells whether the field is a password field, a text field or a terminal, and what character is left of the cursor. Electron apps describe their text fields only when asked, so the app asks them as they come to the front (a Settings switch turns this off).

## Pasting

[`ClipboardSwap`](../engine/Sources/LocalFlowCore/ClipboardSwap.swift) lends the clipboard to one paste and then gives it back.

1. It saves every item and type on the clipboard, but only if macOS allows reading it without asking.
2. It puts a **lazy** item on the clipboard: not the text, only a promise to provide it, marked transient so clipboard managers skip it.
3. The app sends ⌘V, using the V key of your current layout.
4. When the other app asks for the text, the promise is kept and the time is noted. That tells us the paste arrived.
5. The old clipboard goes back 0.25 s after the first read, and never sooner than 0.5 s after the paste, since some apps read twice. It is not restored if you copied something meanwhile.
6. If nothing reads the text within 1 s, the paste failed. The text stays on the clipboard as ordinary text and the pill says "Copied. Press ⌘V to paste".

**It never triggers a clipboard prompt.** If macOS would ask before the clipboard is read, the app does not read it. The paste still works, but your previous clipboard is lost. The app tells you once.

[`PasteText`](../engine/Sources/LocalFlowCore/PasteText.swift) removes control characters and adds a leading space if the character before the cursor needs one. In known terminals (Terminal, iTerm2, Ghostty, kitty, Alacritty, Warp, WezTerm, Hyper, VS Code's terminal) line breaks become spaces, so a dictated list cannot run commands.

It copies instead of pasting when the permission is missing, *Copy instead of pasting* is on, or the focus is clearly not text (a button, the Finder desktop). If unsure, it pastes.

## Password protection

- If macOS **secure input** is on, the shortcut does nothing and the pill says "Can't dictate here: password entry is on".
- A check beside the microphone looks for a password field. If it finds one, the recording is thrown away.
- It runs again before pasting, so a password spoken by mistake never reaches the clipboard or history.

## Permissions

| Permission | Why | Without it |
|---|---|---|
| Microphone | To record while you hold the key | No dictation |
| Control (below) | To notice the shortcut and send ⌘V | Copy mode: a normal key combination (Control-Option-D by default) starts and stops, and you press ⌘V |

The control permission is named differently by macOS version, and the setup window uses the right name:

| macOS | Name in System Settings |
|---|---|
| 15 to 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override |

On 27.3 no prompt appears: press **+** in System Settings, add LocalFlow and choose full access. "Choose Apps" is partial access, and the shortcut and paste then fail silently. The app detects this and says so. It rechecks every 3 seconds (every second while setup is open) and stops its taps when the permission goes.

## Models, history and settings

One setup page lists the steps (models, microphone, control permission, shortcut, a text box to try it), in any order while the models download. Downloads can be paused, resume, and are checked against SHA-256 ([engine.md](engine.md#modelstore)). Loading can take a minute the first time. Later launches are ready in 0.6 s, and a warm-up run at load keeps the first dictation fast.

Files live in `~/Library/Application Support/LocalFlow`: models in `Models`, history in `history.json`. The history keeps 200 dictations or 7 days, each with cleaned and as-heard text, readable only by you. It can be turned off, searched and cleared. With it off, the last dictation stays in memory for *Paste Last Dictation*.

Settings cover the shortcut, live text, cleanup on or off, sounds, microphone, longest dictation, speech engine (Nemotron, or the slower Whisper), freeing memory when idle, launch at login and copy mode.

## Signing

macOS ties permission grants to a build's code signature, so signing decides whether grants survive.

- **Daily builds** (`make app`) are signed with a stable self-signed certificate that [`tools/make_dev_cert.sh`](../tools/make_dev_cert.sh) creates once in its own keychain. Grants survive rebuilds. No Apple account is needed.
- **Release builds** (`make release`) are signed ad hoc, since there is no paid developer account, and built in a separate folder so they never replace the daily copy. Each release has a different signature, so grants must be given again. The app is not notarised, so the installer clears the download flag.

## Install and uninstall

[`install.sh`](../install.sh) needs Apple Silicon and macOS 15. It downloads the zip and checksum from the latest release, verifies both the SHA-256 and the signature, and installs into `/Applications` (or `~/Applications` if that is not writable or already holds the app). Run again, it quits the old app, replaces it and puts the old one back on any error. Models, settings and history are kept. A build with a different signature resets the microphone and control permissions, and macOS asks again.

[`uninstall.sh`](../uninstall.sh) asks first, removes the login item and permissions, and moves the app, its files, caches and preferences to the Trash.

## The benchmark build

`tools/build_app.sh --bench` builds a copy with the `BENCH` flag, its own bundle identifier and its own settings, so it never touches your permissions. [`Bench.swift`](../app/Sources/Session/Bench.swift) plays audio files into the app as if from the microphone. It presses the shortcut, releases it 50 ms after the last word and times release to the moment a text view reads the paste. It uses its own clipboard and window, and runs each clip with live text on and off. Method and numbers: [notebook 10](../notebooks/10_swift_engine_benchmark.ipynb), part 3.
