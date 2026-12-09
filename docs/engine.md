# The engine

This page explains the Swift package in [`engine/`](../engine/): what its modules do, how audio becomes clean text, how the cleanup model is run fast and kept from pasting garbage, how the Swift version was checked against the Python one, and where the time goes. It expands on [How it works](../README.md#how-it-works) in the README. The app that uses the engine is described in [app.md](app.md).

## Modules

| Module | What it holds | Depends on ML libraries? |
|---|---|---|
| [`LocalFlowCore`](../engine/Sources/LocalFlowCore/) | Pure logic: pipeline, guardrails, chunking, session state machine, model downloads, history | No, so it builds and tests quickly |
| [`LocalFlowCleanup`](../engine/Sources/LocalFlowCleanup/) | `CleanupEngine`: the Qwen3 model through MLX Swift | MLX |
| [`LocalFlowSpeech`](../engine/Sources/LocalFlowSpeech/) | Speech recognisers (Nemotron, WhisperKit, Apple's built-in), the microphone, audio files | FluidAudio, WhisperKit |
| [`localflow`](../engine/Sources/localflow/) | The command-line tool | All of the above |

All dependencies are pinned to exact versions in [`Package.swift`](../engine/Package.swift), because matching the Python output depends on it.

The `localflow` tool has five subcommands:

| Command | What it does |
|---|---|
| `clean` | Cleans text from the arguments or standard input and prints timing to stderr |
| `bench` | Runs the cleanup model over a JSONL file, one JSON line per item. `--mode prompt` writes only prompt token ids |
| `transcribe` | Turns audio files into text, as fast as possible |
| `run` | Audio files through the same pipeline as the app. `--realtime` feeds audio at speaking speed and "releases the key" 50 ms after the last word |
| `listen` | Dictates from the microphone. Return starts and stops |

Flags such as `--reference`, `--no-prefix-cache` and `--no-guardrails` turn each speed-up and check off, so notebook 10 could measure them one at a time.

## Speech: one protocol, three engines

Each recogniser implements [`SpeechRecognizer`](../engine/Sources/LocalFlowCore/Speech.swift): `prepare(modelDir:)`, `start()`, `feed(_:)` with 16 kHz mono samples, `committedWords()`, `finish()` and `cancel()`. It handles one utterance at a time and never uses the network.

`start()` returns a stream of events. Each carries the whole text so far, split into a **committed** part that will not change and a **provisional** part that might. The pill shows the first in dark text and the second in grey.

[`NemotronRecognizer`](../engine/Sources/LocalFlowSpeech/NemotronRecognizer.swift) is the default. It runs on the Neural Engine and never revises a token, so everything before the newest 560 ms chunk is committed. Two fixes sit around it:

- **Silence padding.** It adds 0.3 s of silence before and after each utterance. Without it the first word is often dropped (notebook 10, step 9).
- **"no weight" becomes "no wait".** [`SpeechFixes`](../engine/Sources/LocalFlowCore/SpeechFixes.swift) repairs this common mishearing of a spoken correction. It leaves alone phrases like "no weight loss".

## The pipeline

[`DictationPipeline`](../engine/Sources/LocalFlowCore/DictationPipeline.swift) joins a recogniser to a cleaner (anything that implements `TextCleaner`).

```mermaid
flowchart LR
    A["feed(samples)"] --> R[Recogniser]
    R -- "once per second of audio" --> W["committed words"]
    W -- "over 100 words" --> C1["clean piece 1"]
    K["finish()"] --> R
    R --> T["final words"]
    T --> C2["clean the rest"]
    C1 --> J["join"]
    C2 --> J
    J --> O["text to paste"]
```

Once per second of audio, the pipeline looks at the committed words. If more than 100 are waiting, it cuts a piece and sends it to the cleaner straight away. A long dictation is therefore mostly cleaned while you are still talking. On `finish()` it cleans whatever is left, waits for all pieces and joins them.

If the cleaner throws, that piece is pasted as dictated (reason `failed`). A broken model never loses what you said. With cleanup switched off in the app, pieces pass through unchanged.

## The cleanup engine

[`CleanupEngine`](../engine/Sources/LocalFlowCleanup/CleanupEngine.swift) loads the fused 8-bit model from a local folder. It builds the prompt with the chat template (thinking off), decodes greedily and takes one request at a time.

### Prompt-prefix cache

The instructions are the same for every request: 132 tokens (notebook 10, step 2). At start-up the engine finds them by tokenising two different dummy inputs and keeping what the prompts share. It runs the model over that prefix once and keeps the state. Each request copies it and processes only its own text.

### Prompt-lookup decoding

Cleaned text is mostly the dictated text, so the engine guesses ahead by copying. [`PromptLookup`](../engine/Sources/LocalFlowCore/PromptLookup.swift) matches the last 3, 2 or 1 output tokens against the input and proposes the next **7 tokens** that follow there. One model pass checks the last token and all seven guesses together. The engine keeps the guesses the model agrees with, plus one more, and trims the cache for the rest.

It is not bit-identical to plain decoding. Checking eight tokens in one batch rounds slightly differently from checking one at a time, and the model runs in 16-bit. When two tokens are nearly tied, the other one can win. In the voice set 90.5% of outputs matched plain Swift exactly and the quality was the same: CER (character error rate) 14.99 against 15.01 (notebook 10, step 2). That is why the test for the fast decoder, T2b, asks for quality, not equality.

### Guardrails

A small model sometimes loops or invents text, so every output is checked ([`Guardrails`](../engine/Sources/LocalFlowCore/Guardrails.swift), [`LoopDetector`](../engine/Sources/LocalFlowCore/LoopDetector.swift)).

| Check | Rule | Reason name |
|---|---|---|
| Output cap | At most 1.5 × input tokens + 32 | `tooLong` |
| Loop | The same block of 1 to 24 tokens at least 4 times in a row, covering at least 20 tokens | `loop` |
| Time | 2.5 s per piece, retry included | `timeout` |
| Empty | Nothing came out | `empty` |
| Thinking | `<think>` left in the text | `thinking` |
| Length | More than 1.6 × input characters + 20 | `tooLong` |
| Lost content | Input of 12 or more words, output under a quarter of its characters | `lostContent` |
| Never said | Two or more new words, and over 40% of the output's words were never in the input | `invented` |

The 20-token minimum keeps real text such as `8.8.8.8` from tripping the loop rule. The "never said" rule ignores spaces in the input, so "v a t" still covers "VAT". It was added after the model answered "what is the capital of France" instead of cleaning it, and rejects 1 of 10,279 reference answers.

After a loop the engine retries once with a repetition penalty of 1.1. No penalty is used otherwise: an always-on penalty made more outputs worse than better at every strength tested, because the task is mostly copying. Any other failure, or a failed retry, pastes the dictated text for that piece.

### Long dictations

The model saw mostly 20 to 100 word dictations in training. [`Chunker`](../engine/Sources/LocalFlowCore/Chunker.swift) therefore cuts anything over **100 words** into pieces. It picks the last sentence end in the window of 40 to 100 words, otherwise the longest pause (over 0.15 s), otherwise the 100-word limit. On 20 dictations of 230 to 680 words, one piece gave CER 43.3 and lost up to three quarters of the text. Cutting at 100 words gave CER 14.3.

## Checked against Python

| Test | Question | Result |
|---|---|---|
| T1 | Same prompt, token for token? | Identical for all 1,000 text and 200 voice inputs |
| T2 | Plain Swift decoding close to Python? | Text CER 12.16 against 12.57. 90.2% identical outputs (pass mark 90%). Voice 89.0% identical, CER 15.01 against 14.82 |
| T2b | Fast decoding keeps quality? | 88.3% identical on text, 90.5% on voice. CER no worse: 11.69 against 12.16 on text, 14.99 against 15.01 on voice |
| T3 | Any garbage on voice with guardrails? | None. 0 of 200 left as dictated, CER 13.68 |

Where Swift and Python differ, the top two choices were almost tied: 42 of 97 cases were exact ties. Neither side was clearly closer to the reference. Details: [notebook 10](../notebooks/10_swift_engine_benchmark.ipynb) and [`reports/swift_engine_summary.json`](../reports/swift_engine_summary.json).

`make test` runs the unit tests in [`engine/Tests`](../engine/Tests/) and [`tools/check_prompt.py`](../tools/check_prompt.py), which fails if the bundled prompt differs by one byte from the Python one. The unit tests cover the pure logic in `LocalFlowCore`. T1 and T2 are run through `localflow bench` and the notebook, not through `swift test`.

## ModelStore

[`ModelStore`](../engine/Sources/LocalFlowCore/ModelStore.swift) is the only code that uses the network. [`models.json`](../engine/Sources/LocalFlowCore/Resources/models.json) lists each model's repository, a commit, and every file with its size and SHA-256.

- Files come from `…/resolve/<commit>/<file>` into a `.partial` file, and continue after a stop with an HTTP `Range` request.
- It asks for uncompressed data (a compressed answer cannot be continued) and keeps no cookies or disk cache.
- Up to four attempts, with a growing wait.
- The SHA-256 is checked before the file gets its final name, so a file that exists is a good file. A mismatch deletes the partial file and reports "arrived damaged".
- It checks free space first and keeps half a gigabyte spare.
- "Installed" means every file exists at its listed size. Hashes are checked at download, not at each launch.

## Latency budget

Targets and what the app measured on a 2021 MacBook Pro (M1 Pro, 16 GB), playing 200 recordings in at speaking speed:

| Step | Detail |
|---|---|
| Recording after release | Stops at the first 100 ms of quiet, at most 0.15 s |
| Speech tail | Last chunk and `finish()`. Under 0.1 s even on the slowest dictations |
| Cleanup | 0.20 s median and 0.45 s p95 for a whole voice dictation, measured in the CLI. Long ones are largely done before release |
| Release to text, median | Target 0.6 s, measured **0.40 s** |
| Release to text, p95 | Target 1.0 s, measured **0.74 s** |

The slowest dictations (1.0 to 1.35 s) are 44 to 77 words long, where cleanup alone takes about a second ([notebook 10](../notebooks/10_swift_engine_benchmark.ipynb), part 3).
