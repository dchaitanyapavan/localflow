<p align="center">
  <img src="docs/media/icon.png" width="112" alt="LocalFlow icon: sound bars turning into lines of text">
</p>

<h1 align="center">LocalFlow</h1>

<p align="center">
  <b>Talk, and clean text appears where you're typing. Everything runs on your Mac.</b><br>
  A dictation app for Apple Silicon with a small cleanup model I fine-tuned on a laptop.<br>
  Every experiment, the notebooks and the Swift app are in this repository.
</p>

<p align="center">
  <a href="https://github.com/dchaitanyapavan/localflow/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/dchaitanyapavan/localflow?label=release&color=257de0"></a>
  <img alt="macOS 15+ on Apple Silicon" src="https://img.shields.io/badge/macOS%2015%2B-Apple%20Silicon-191919?logo=apple">
  <a href="LICENSE"><img alt="Licence: Apache 2.0" src="https://img.shields.io/badge/licence-Apache%202.0-666666"></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/hero-dark.png">
    <img src="docs/media/hero-light.png" width="800" alt="While you talk, a pill shows the words as heard: 'Hi Sam. Um, can we move the review to Friday at uh seven no wait eight and could you bring the the Q three numbers'. When you let go, this is pasted: 'Hi Sam. Can we move the review to Friday at 8 and could you bring the Q3 numbers?'">
  </picture>
  <br><sub>A real run: the sentence was spoken by a macOS voice and went through LocalFlow's own speech and cleanup models.</sub>
</p>

You hold a key and talk the way you actually talk: "um", restarts, "no wait, I mean Thursday". Words show up in a small pill
while you speak. When you let go, a 0.6-billion-parameter model removes the filler, applies your corrections, writes numbers
and symbols properly, and pastes the result into whatever app you're in, **about 0.4 seconds after you stop talking**.
No account, no cloud, no audio saved to disk.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/dchaitanyapavan/localflow/main/install.sh | sh
```

Needs a Mac with **Apple Silicon** (M1 or later), **macOS 15** or later, and about **1.5 GB** of disk space. The download is
15 MB; on first launch it downloads its two models (1.3 GB) from Hugging Face and checks them. That's the only time it uses
the network. Running the line again updates the app and keeps your settings.
[Uninstall](uninstall.sh) the same way with `uninstall.sh`.

> The app is signed ad hoc, not notarised (no paid Apple developer account), so the installer clears the download flag for
> you. If you'd rather not run a script from the internet, [build it from source](#build-it-yourself).

## Use it

1. **Hold Right ⌘ and talk.** Let go and the text is pasted where your cursor is.
2. **Double-tap Right ⌘** for hands-free; tap it once more to finish. **Esc** cancels.
3. Change the key, the microphone, live text, sounds and history from the menu-bar icon.

It works in any app that accepts typing: Mail, Notes, Slack, browsers, VS Code, Terminal (newlines become spaces there, so a
dictated list can't run commands). In a password field it refuses to listen. Your clipboard is put back after the paste.

## What the cleanup does

Real outputs from the test set: synthetic voices reading messy dictations, recognised live by the app's speech model, then cleaned.

| What was heard | What gets pasted |
|---|---|
| The landlord wants to increase the rent by five percent. Sorry, I misread the email. It's actually seven percent starting from the first of April | The landlord wants to increase the rent by 7% starting from 1 April. |
| So the pricing model is basically x squared plus two x equals zero um I mean sorry x squared plus two x equals forty five and we need greater than or equal to you know five percent margin | The pricing model is x^2 + 2x = 45 and we need >= 5% margin. |
| She mentioned that time I fell in the lake when I was twelve or thirteen, I mean eleven and everyone laughed, you know | She mentioned that time I fell in the lake when I was 11 and everyone laughed. |
| ❌ The Roman Empire fell in four hundred seventy six AD. No wait, it was the western part that fell then | The Roman Empire fell in 476 AD. No wait, it was the western part that fell then. |

The last one is a miss: a correction that rewrites the sentence rather than replacing a word slipped through. That happens
on about **1 in 5** dictations with a correction in them. [More on what it gets wrong](#what-it-gets-wrong).

## Results

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="reports/figures/readme/hero-dark.png">
  <img src="reports/figures/readme/hero-light.png" alt="Bar charts. Errors: speech recognition only 34.5%, with cleanup at the end 14.8%, LocalFlow app 15.1%. Wait after you stop talking: 0.89 s, 1.29 s and 0.40 s.">
</picture>

200 dictations (median 15 seconds) spoken by six macOS voices. Speech recognition alone leaves every "um" and every
spoken correction in, so a third of the characters are wrong compared with what you meant to write. Cleaning it afterwards
more than halves that, but done in one go after you stop it adds a second and a half of waiting. The app streams speech
recognition while you talk, so when you let go only the last half second of audio and the cleanup are left.

| | Target | Measured in the app |
|---|---|---|
| Release → text pasted, median | ≤ 0.6 s | **0.40 s** |
| Release → text pasted, 95% of dictations | ≤ 1.0 s | **0.74 s** |
| Extra time for showing live text | ≤ 20 ms | 0.1 ms |
| Memory, Neural Engine included | ≤ 2.0 GB | **1.57 GB** |
| Ready after launch | ≤ 5 s | 0.6 s |

Measured on a 2021 MacBook Pro (M1 Pro, 16 GB), macOS 27.2, by playing the 200 recordings into the real app and timing the
moment the paste is read. [Notebook 10](notebooks/10_swift_engine_benchmark.ipynb) has the method and every number.

<details>
<summary><b>Latency curve, live text on and off</b></summary>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="reports/figures/readme/latency-dark.png">
  <img src="reports/figures/readme/latency-light.png" alt="Cumulative curves of release-to-text time for live text on and off; they overlap, 50% by 0.4 s and 95% by 0.74 s.">
</picture>
</details>

## How it works

```mermaid
flowchart LR
    mic["Microphone<br/>16 kHz"] --> asr["Nemotron 0.6B<br/>streaming speech recognition<br/>(Neural Engine)"]
    asr -- "words, every 0.56 s" --> pill["Pill near the cursor<br/>live text"]
    asr -- "on key-up:<br/>last chunk" --> clean["Qwen3-0.6B, fine-tuned<br/>8-bit, MLX on the GPU<br/>+ guardrails"]
    clean --> paste["Paste with ⌘V<br/>clipboard restored"]
```

| Part | Why this one |
|---|---|
| **NVIDIA Nemotron Speech 0.6B** via [FluidAudio](https://github.com/FluidInference/FluidAudio), 560 ms chunks | Streams. Whisper always processes a 30-second window, about 1.5 s per pass on an M1, so it can't finish in 0.6 s. About as accurate on real human speech: 2.8% WER on LibriSpeech, Whisper 2.7%. |
| **Qwen3-0.6B + LoRA, 8-bit** via [MLX Swift](https://github.com/ml-explore/mlx-swift) | Small enough to answer in 0.2 s for a typical sentence. 8-bit is as accurate as 16-bit at half the size; 4-bit got stuck in loops on voice. |
| **Faster decoding** | The output mostly copies the input, so the decoder guesses the next 7 tokens from it and checks them in one pass, and the fixed instructions are computed once. p95 cleanup time 0.98 → 0.45 s with no loss in quality. |
| **Guardrails** | Small models sometimes loop or invent. Every output is checked (length, repetition, words never said); anything suspicious falls back to the raw transcript. 0 garbage outputs on 200 voice clips. |
| **Native Swift menu-bar app** | Low memory, instant start, and the macOS APIs a dictation app needs: event taps, accessibility, the pasteboard. |

## How it was built

This started as a question: can a laptop-trained 0.6B model do the cleanup that dictation apps usually send to a cloud
LLM? Each step is a notebook you can read or rerun.

1. **Data** ([03](notebooks/03_data_processing.ipynb)): an open-weight teacher model (DeepSeek V4 Pro, through OpenRouter)
   wrote 10,183 messy → clean pairs across 13 kinds of mess (fillers, false starts, self-corrections, numbers, symbols,
   code, lists…) and 12 subjects, for **$2.22**. Filtered and deduplicated to 9,279 training pairs and a 1,000-example hard
   test set. The datasets and the generation code are not published.
2. **Speech baseline** ([02](notebooks/02_speech_to_text.ipynb)): Whisper large-v3 turbo, 2.7% WER on LibriSpeech.
3. **Base model** ([04](notebooks/04_base_model.ipynb)): Qwen3-0.6B without training gets 48% CER and rewrites things.
   Qwen3.5-0.8B was tried first, but trains at 0.08 steps/s on MLX, about a day per run.
4. **Fine-tuning** ([05](notebooks/05_lora_finetune.ipynb), [08](notebooks/08_qlora.ipynb)): LoRA in 16-bit, then QLoRA in
   8- and 4-bit for comparison, on the 16 GB laptop. Validation loss 1.62 → 0.13; the best checkpoint is from epoch 1,
   later epochs overfit.
5. **Quantisation** ([06](notebooks/06_fuse_quantize.ipynb)): fuse, then 8-bit and 4-bit.
6. **Evaluation** ([07](notebooks/07_evaluation.ipynb), [09](notebooks/09_end_to_end.ipynb)): character error rate,
   task checks (fillers removed, corrections applied, nothing invented), a Claude judge, my own blind A/B, and the whole
   pipeline on 200 spoken clips.
7. **Swift engine and app** ([10](notebooks/10_swift_engine_benchmark.ipynb)): the same model in MLX Swift, checked
   token-for-token against Python, then streaming speech, then the app.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="reports/figures/readme/variants-dark.png">
  <img src="reports/figures/readme/variants-light.png" alt="Character error rate on 1,000 hard examples: base 48.0%, LoRA 16-bit 12.2%, LoRA 8-bit (shipped) 12.6%, LoRA 4-bit 14.1%, QLoRA 8-bit 11.7%, QLoRA 4-bit 11.2%, Claude Opus 9.5%.">
</picture>

QLoRA scores slightly better on this text set, but on voice the two are level (CER 14.5 vs 14.8, with slightly more
corrections left in), and QLoRA's unfused adapter is slower, so the fused LoRA 8-bit model ships. The longer story, with the dead ends, is in [docs/](docs/).

## What it gets wrong

- **Corrections that restructure the sentence.** Spoken corrections like "no wait, it was the western part" are left in on
  about 20% of voice dictations that contain one (14% on typed text, where Claude Opus leaves 7%). Simple swaps
  ("Tuesday, sorry, Wednesday") work well.
- **Presentation.** Claude Opus writes lists, typeset maths and capitalised names better. In my blind A/B of 30 examples where
  the two differ, Opus won 19, LocalFlow 9, 2 the same (one judge, p = 0.09).
- **Maths and symbols, lists and code** are its weakest categories on the text set, and the gap to Claude Opus is widest on
  maths and technical terms. Spoken code is hard for the speech model too.
- **Not tested on many real voices.** The 200 test clips are macOS voices. LibriSpeech shows the speech model is fine on
  real people, and I use it daily, but accents and noisy rooms haven't been measured.
- **English only.**

<details>
<summary><b>Caveats about the numbers</b></summary>

- The reference answers come from the same teacher model as the training data, so CER favours a model trained on it.
- The Claude judge is also a contestant. Its "usable as is" scores (LocalFlow 62.5%, Opus 97.5%) are likely inflated for Opus.
- 8-bit is lossless on voice, but on maths and symbols CER rises from 19.7 to 24.4.
- Only 31% of inputs that were already clean come back untouched (Opus 24%), so it does sometimes fix what wasn't broken.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="reports/figures/readme/human_ab-dark.png">
  <img src="reports/figures/readme/human_ab-light.png" alt="Blind A/B over 30 pairs: Claude Opus better 19, same 2, LocalFlow better 9.">
</picture>
</details>

## Privacy

- Audio stays in memory and is dropped after each dictation. It is never written to disk.
- The network is used once, to download the models from Hugging Face. No telemetry, no update checks, no account.
- The keyboard tap only watches for your shortcut; it never records what you type. In password fields it stays off.
- History (on by default, 200 items or 7 days, switch in Settings) is stored only on your Mac, readable only by you.

## Build it yourself

Needs Xcode 27 with the Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`).

```sh
git clone https://github.com/dchaitanyapavan/localflow && cd localflow
make app      # builds build/LocalFlow.app
make test     # unit tests, plus a check that the Swift prompt matches the Python one
```

The training and test data are not published, so the notebooks show the method and results rather than a one-click rerun.
To train your own: `./setup.sh` (Python 3.12 via uv), put chat-format pairs in `data/processed/train.jsonl` and
`valid.jsonl`, and follow notebooks 05 and 06. Training needs an Apple Silicon Mac with 16 GB.

## Repository

| Folder | What's in it |
|---|---|
| `app/` | The menu-bar app (SwiftUI, generated with XcodeGen) |
| `engine/` | Swift package: cleanup engine, speech, pipeline, and the `localflow` command-line tool |
| `notebooks/` | The model work and benchmarks, 01–11 |
| `scripts/` | Python shared by the notebooks: prompt, training, inference, metrics |
| `reports/` | Summary numbers and figures |
| `docs/` | The longer write-up |
| `tools/` | Build, signing, icon and test-server scripts |

**Models on Hugging Face:** [cleanup model, 8-bit](https://huggingface.co/dchaitanyapavan/localflow-cleanup-qwen3-0.6b-8bit)
(the one the app uses), [16-bit](https://huggingface.co/dchaitanyapavan/localflow-cleanup-qwen3-0.6b-bf16) and the
[LoRA adapter](https://huggingface.co/dchaitanyapavan/localflow-cleanup-qwen3-0.6b-lora).

## Licence and thanks

Code: [Apache 2.0](LICENSE). The models have their own licences, listed in [NOTICE](NOTICE).

Built on [Qwen3](https://github.com/QwenLM/Qwen3) (Alibaba Cloud), [NVIDIA Nemotron Speech](https://huggingface.co/nvidia)
through [FluidAudio](https://github.com/FluidInference/FluidAudio), [MLX and MLX Swift](https://github.com/ml-explore),
[WhisperKit](https://github.com/argmaxinc/WhisperKit) and OpenAI Whisper for comparison, and
[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts). Training data written by DeepSeek V4 Pro.

Inspired by dictation apps like Wispr Flow; not affiliated with any of them.
