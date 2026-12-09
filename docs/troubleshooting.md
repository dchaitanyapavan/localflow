# Troubleshooting

This page lists the problems you are most likely to hit with LocalFlow and what to do about each, from a missing menu-bar icon to a clipboard that was not restored. It also says where the files are, how to uninstall and how to report a bug. For how the app works, see [app.md](app.md).

## The menu-bar icon is not visible

- macOS hides menu-bar items that do not fit, for example behind the notch on a crowded menu bar. Quit a few other menu-bar apps.
- Open LocalFlow again from Applications or Spotlight. That shows the setup window.
- The icon changes with the state: a filled waveform circle while listening, dots while working, a download arrow if models are missing, a warning triangle if they failed, a crossed microphone without microphone access.

## The permissions are on, but the shortcut does nothing

1. **New build?** macOS ties permissions to the exact build, so after an update the entry can look on but not work. `install.sh` resets them for you. If you built the app yourself, remove LocalFlow from the list with −, add it again with +, and restart it.
2. **macOS 27.3 or later:** the permission is called *System & App Protection Override*. No prompt appears. Press **+**, add LocalFlow and choose full access. If you chose "Choose Apps", the shortcut and paste fail silently. The setup window warns when it sees this.
3. **Check the menu.** "Ready to copy: …, then ⌘V" means the control permission is missing. The app is in copy mode: use the key combination shown, then press ⌘V.
4. If you use Fn, set *Press 🌐 key to* to "Do Nothing" in System Settings → Keyboard. Otherwise macOS acts on the key too. Or pick Right ⌘ or Right ⌥ in Settings.
5. A very short tap does nothing by design. Hold for at least 0.3 s.

## "Can't dictate here: password entry is on"

LocalFlow refuses to listen in password fields and while macOS secure input is on. Click out of the field, or close the app holding secure input, and try again.

## Nothing is pasted

The pill says "Copied. Press ⌘V to paste", or nothing appears.

The text is on your clipboard, so press ⌘V. The app copies instead of pasting when:

- the control permission is missing (see above);
- **Copy instead of pasting** is on in Settings → Advanced;
- the focused thing is clearly not a text field, such as a button or the Finder desktop. Click into a text field first;
- the other app did not ask for the text within 1 second.

The menu and History can also copy your last dictation.

## My old clipboard did not come back

- On macOS 15.4 and later, macOS can ask before an app reads the clipboard. LocalFlow never triggers that question, so it cannot save what you had, and tells you once. Allow **Paste from Other Apps** for LocalFlow in System Settings → Privacy & Security (Settings → Advanced has a button).
- It is also left alone if you copied something new during the paste.

## The words are not cleaned

When a safety check fails (a loop, an overlong answer, invented words, a time limit), LocalFlow pastes what it heard instead of risking bad text. Settings → Advanced counts these as "partly left as heard". Open History and switch on **As heard** to compare, and check that **Clean up the text** is on. Corrections that rewrite a whole sentence are a known weakness ([What it gets wrong](../README.md#what-it-gets-wrong)).

## The models failed to download or verify

The setup window says the models are not ready, or "arrived damaged".

- Press **Try Again**. Downloads continue from where they stopped, and each file is checked before it is kept.
- "Not enough disk space": free some space. The app needs the download plus half a gigabyte spare.
- "The server answered …": the download server sent an error. Wait and try again.
- If it keeps failing, move the model to the Trash with the button in Settings → Models and download again.

## The first launch is slow

The first time, the app prepares the models, which can take a minute. Later launches measured 0.6 s. If you set "Free memory when idle", the models unload after that time and the next dictation loads them again, so it may start slowly.

## Memory use

The app measured 1.57 GB with both models loaded, Neural Engine included. To give memory back, set Settings → Models → **Free memory when idle** to 15 minutes or 1 hour.

## Bluetooth microphones

If your system input is Bluetooth, LocalFlow uses the built-in microphone, because Bluetooth ones start slowly and lower music quality. To use a headset, choose it under Settings → Dictation → **Microphone**. If a microphone is unplugged mid-dictation, the app switches to another and shows "Now using …". The setup window has a **Test** button with a level meter.

## Where files live

| What | Where |
|---|---|
| Models and history | `~/Library/Application Support/LocalFlow` |
| Settings | `~/Library/Preferences/io.github.dchaitanyapavan.localflow.plist` |
| The app | `/Applications` or `~/Applications` |

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/dchaitanyapavan/localflow/main/uninstall.sh | sh
```

It asks first, removes the login item and permissions, and moves the app, models, history, settings and caches to the Trash.

## Report a bug

Open an issue on the [GitHub repository](https://github.com/dchaitanyapavan/localflow/issues). Include your macOS version, the build line from **About LocalFlow**, and what you did, expected and saw.

History holds what you said, so check it before pasting any of it into a public issue.
