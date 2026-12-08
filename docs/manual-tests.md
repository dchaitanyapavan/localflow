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
