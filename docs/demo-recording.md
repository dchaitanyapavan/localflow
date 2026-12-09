# Recording the demo GIF

The GIF at the top of the README is the first thing people see. It should show, in about 14 seconds and with the real
timing, the one thing that makes LocalFlow different: messy speech goes in, words appear live, and clean text lands the
moment you let go, with no internet.

Output: `docs/media/demo.gif` (800 px wide, under 5 MB, loops) and `docs/media/demo.mp4` (with sound, linked below the GIF).

## Storyboard (≈ 14 s)

| Time | On screen | You say / do |
|---|---|---|
| 0.0–1.5 s | A new email in Mail, light mode. To: a colleague, Subject: "Friday". Cursor blinking in the body. Menu bar visible with the LocalFlow icon. | Nothing. |
| 1.5–2.0 s | You press and hold **Right ⌘**. The pill appears under the cursor with the waveform. | Hold the key. |
| 2.0–8.0 s | Words appear in the pill as you speak, grey first, then settled. | "Hi Sam, um, can we move the review to Friday at, uh, seven, no wait, eight? And could you bring the, the Q3 numbers." |
| 8.0–8.5 s | You let go. The pill shows the cleaned sentence for a moment; the text lands in the email. | Release. |
| 8.5–10.5 s | Hold on the result so it can be read: "Hi Sam, can we move the review to Friday at 8? And could you bring the Q3 numbers?" | Nothing. |
| 10.5–11.5 s | Turn Wi-Fi off from Control Centre (the Wi-Fi icon goes empty). | Click. |
| 11.5–14.0 s | Second, short dictation on a new line: it still works. | "Thanks, talk soon." |

What the cleanup should visibly do: remove "um", "uh" and the doubled "the", apply "seven, no wait, eight", write "8" and
"Q3", fix the question marks. If a take comes out wrong, keep the take honest and re-record rather than editing the text.

## Setup

1. **Screen:** a clean desktop, Do Not Disturb on, Dock hidden, only Mail open. Mail window about 1100 × 700 pt, centred.
   Use light mode (it compresses better), large enough text: Mail → Settings → Fonts & Colors → 16 pt.
2. **LocalFlow:** live text on, sounds on (they're in the MP4), history doesn't matter. Dictate two or three throwaway
   sentences first so everything is warm.
3. **Microphone:** a quiet room, the built-in mic or a headset. Speak at normal speed.

## Recording

1. Press **⌘⇧5**, choose "Record Selected Portion", select the Mail window plus the menu bar's right side.
   Options → Microphone: your mic (for the MP4). Record.
2. Do 3–5 takes in one recording; pick the best one afterwards.
3. Stop with the stop button in the menu bar. The file lands on the Desktop.

## Turning it into a GIF

Tell Claude where the recording is and which take to use (start and end time). Claude will trim it, make the MP4 (H.264,
with sound) and the GIF (ffmpeg with a generated palette, 15 fps, 800 px wide), check it's under 5 MB, and put both in
`docs/media/`. Nothing is uploaded anywhere.

If you prefer to do it yourself:

```sh
ffmpeg -ss <start> -to <end> -i take.mov -vf "fps=15,scale=800:-1:flags=lanczos,palettegen=stats_mode=diff" palette.png
ffmpeg -ss <start> -to <end> -i take.mov -i palette.png -lavfi "fps=15,scale=800:-1:flags=lanczos[x];[x][1:v]paletteuse=dither=bayer:bayer_scale=5" -loop 0 docs/media/demo.gif
```
