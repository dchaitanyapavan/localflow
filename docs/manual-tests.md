# Manual tests

Things only a person can check: the real microphone, real apps and macOS permission prompts. About 20 minutes.
Current run: macOS 27.2.1. Repeat the permission steps on 27.3, which changes how this permission works.
Say something with a correction each time, for example: *"um, let's meet at seven, no, eight on Friday"*.

## T9 · Every app
The pill appears near the text cursor, and the clean sentence lands in the text.

| App | Pill near cursor | Text correct | Notes |
|---|---|---|---|
| TextEdit | | | |
| Notes | | | |
| Mail (new message) | | | |
| Safari (a text box on a page) | | | |
| Chrome (a text box on a page) | | | |
| VS Code | | | |
| Terminal | | | one line, nothing runs |
| Messages | | | don't send |
| A chat app (Slack, Discord, WhatsApp, Teams) | | | |
| Password field (any login page) | | – | pill says "Can't dictate here", nothing pasted |

## T10 · Clipboard
Copy the item, dictate into TextEdit, wait one second, paste with ⌘V. You should get the copied item back.

| Copied first | Came back |
|---|---|
| Some text | |
| An image (copy one in Preview) | |
| A file (copy one in Finder, paste in Finder) | |
| Some text, then two dictations back to back | |

## T11 · Edge cases

| Do this | Expected | OK |
|---|---|---|
| Tap the shortcut once, quickly | Nothing happens | |
| Tap twice, talk, tap once | Hands-free dictation is pasted | |
| Hold, talk, press Esc | "Cancelled", nothing pasted | |
| Hold, say nothing for 2 s, let go | "Didn't hear anything" | |
| Right ⌘ + C, Right ⌘ + V, ⌘-click a link | Work as always, no pill | |
| Dictate, then start again immediately | Both texts arrive, in order | |
| Talk for 3 minutes | All of it is pasted, with a short wait at the end | |
| Unplug a USB or Bluetooth microphone while talking | "Now using …", nothing lost before that | |
| Click on the desktop, then dictate | "Copied. Press ⌘V to paste" | |
| Put the Mac to sleep, wake it, dictate | Works | |
| Turn LocalFlow off under Privacy & Security, then on again | Copy mode, then normal again without a restart | |

## T12a · Install on a fresh Mac user (before publishing)
Checks that the one-line install works with nothing else installed, that running it again replaces the app, and that
uninstall leaves nothing behind. Everything stays on this Mac: the release and the models are served from your own account.

1. **Set up** (your account): `make serve-release` builds the release and starts two small servers. Leave it running.
   It prints the install and uninstall lines.
2. **Create a test user:** System Settings → Users & Groups → Add User, a Standard account (e.g. "LocalFlow Test").
   Switch to it with Fast User Switching (Control Centre → your name), so the servers keep running.
3. **Install:** in the test user's Terminal, paste the install line. Expect: download, "LocalFlow is installed in
   /Applications" (or ~/Applications for a standard user), and the setup window opens.
4. **Setup:** download the models (they come from your account at full speed), grant the microphone and control
   permissions (a standard user needs an admin name and password for the control one), dictate into the test box,
   turn on "Launch at login".
   - [ ] models download and check out · [ ] permissions are asked for and detected · [ ] dictation works
5. **Run the install line again.** Expect: the app quits and comes back, the models are *not* downloaded again,
   settings and history are kept, and permissions still work (same build).
   - [ ] replaced, kept everything
6. **Log out and back in** to the test user. - [ ] LocalFlow starts by itself
7. **Uninstall:** paste the uninstall line, answer `y`. Then check:
   - [ ] no LocalFlow in /Applications, ~/Applications or Login Items (System Settings → General → Login Items)
   - [ ] LocalFlow gone from Privacy & Security → Microphone and Accessibility
   - [ ] `ls ~/Library/Application\ Support | grep -i localflow` prints nothing; the files are in the Trash
8. **Clean up:** back in your own account, Ctrl-C the servers and delete the test user.

T12b (the same with the real GitHub and Hugging Face links) runs after the repo and model are public.
