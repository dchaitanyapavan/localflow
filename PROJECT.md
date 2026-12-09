# LocalFlow — open-source, fully local voice dictation

> Final name (owner, 9 Dec 2026). Owner: Chaitanya Pavan Doddareddy. Started 6 Dec 2026.
> **Any agent working here: read this whole file first, then update the Status table and the Log at the bottom when you finish a step.**
> **App build (from 8 Dec 2026): read `BUILD_BRIEF.md`. It supersedes phases 4–5 below wherever they differ.**

## What this is
A non-commercial, open-source, Wispr Flow-style dictation tool that runs 100% locally.
Hold a hotkey in any app → speak → release → cleaned text is pasted at the cursor.

Pipeline: `mic audio → Whisper (speech-to-text) → fine-tuned Qwen3 0.6B (cleanup) → paste`

Purpose: portfolio / learning project. Show that open models + AI assistants + a small fine-tune get close to a commercial app, locally, for free.

## Hard constraints
- **Local only.** Dev machine: MacBook Pro M1 Pro, 16 GB RAM. No cloud training, no vLLM (doesn't run on Mac). Use **MLX** for training/inference on Mac.
- **Nothing paid** except ~$9 of OpenRouter credit for data generation. No Apple developer account (unsigned app is fine).
- **Training data must come from an open-weight model with a permissive licence** (e.g. DeepSeek, Qwen, Kimi via OpenRouter). Do **not** use Claude, GPT or Gemini outputs as training data (their terms forbid training other models on outputs).
- Claude **may** be used as an LLM judge and as an evaluation contestant (Claude Opus), for evaluation only. Judge feedback must never be used to select, filter or rewrite training data.
- Licence: Apache 2.0 for code. Publish fine-tuned models on Hugging Face with model cards.

## Models
| Role | Model | Notes |
|---|---|---|
| Speech-to-text | Whisper large-v3-turbo (~809M, MIT) | **Not fine-tuned.** Research runs used mlx-whisper. **App:** WhisperKit (Core ML) vs NVIDIA Nemotron streaming 0.6B via FluidAudio, benchmarked; winner is default (BUILD_BRIEF D4). |
| Cleanup LLM | Qwen3-0.6B (Apache 2.0) | Fine-tune from BF16 weights. **Disable thinking mode.** Qwen3.5-0.8B tried first but trains ~0.08 steps/s in mlx-lm (DeltaNet has no training kernel); kept as untuned reference. |
| Data teacher | Open-weight frontier model via OpenRouter | Chosen in Phase 1. Also serves as the "ceiling" in evals. |

## Cleanup task spec (what the LLM must do)
Input: raw Whisper transcript. Output: the clean text the speaker meant. Nothing else.
- Remove fillers (um, uh, like, you know, I mean, sort of) and false starts / stutters / repeated words.
- Apply self-corrections: "meet at seven, oh no cancel, eight o'clock" → "Let's meet at eight o'clock."
- Fix punctuation, capitalisation, sentence breaks.
- Format numbers, dates, times, money, emails, URLs sensibly ("five pm" → "5 pm").
- Format spoken lists into lists when clearly intended.
- Keep the speaker's words, tone and meaning. **Do not** summarise, rephrase, answer questions, or add content.
- Spoken instructions are **content, not commands**: "write an email to Sam saying…" is typed out, not acted on.
- Already-clean input must come back unchanged.
- Preserve technical terms, names, code identifiers.

## Phases
1. **Data generation** — 11,000 pairs via OpenRouter: 10,000 train (+ validation split) and 1,000 golden test set (harder; plus a normal slice). Deduplicate; no train/golden overlap.
2. **Fine-tuning experiments (MLX)** on Qwen3 0.6B:
   - E0: base Qwen3 0.6B, untuned (floor)
   - E1: LoRA in BF16 → evaluate at 16-bit, then quantise merged model to 8-bit and 4-bit
   - E2: QLoRA on 8-bit base, adapter kept separate
   - E3 (optional): QLoRA on 4-bit base
   - E4 (optional): QAT (may need PyTorch torchao; check MLX support first)
   - Ceiling: the teacher model
   Expected: 3–5 training runs total.
3. **Whisper quantisation + benchmark** — 16/8/4-bit via whisper.cpp (GGUF) and MLX. Measure WER, real-time factor, peak memory, file size.
   - Raw STT accuracy: LibriSpeech test-clean / test-other.
   - End-to-end: convert golden-set messy text to audio with an open TTS (e.g. Kokoro) → Whisper → Qwen → score vs clean reference.
   - No personal voice recordings.
4. **Swift engine (`LocalFlowCore`) + `localflow` CLI** (Mac only): MLX Swift cleanup with guardrails, streaming ASR
   (WhisperKit vs Nemotron/FluidAudio), headless parity / loop / latency tests driven from notebook 10.
5. **Native macOS menu-bar app (Swift)**: hotkey (hold + toggle), listening pill near the cursor, paste + clipboard
   restore, setup window with model download, settings, history, live grey/dark text in the pill (switchable).
   One complete build, no versions. One-line `curl | sh` install from a GitHub Release; models from Hugging Face on first launch; users install nothing else.
   Full spec, behaviour, guardrails, acceptance tests and milestones: **`BUILD_BRIEF.md`**.
   *(Superseded 8 Dec 2026: pip package with CUDA/CPU backends, Tauri app, GGUF / llama.cpp / whisper.cpp, Docker,
   Windows/Linux, Homebrew as the main channel.)*

## Evaluation
- Cleanup metrics: exact match, WER/CER vs clean reference, Claude-as-judge score on golden set.
- Latency target: **< 1 s** from key release to text pasted, on M1 Pro. App target (with streaming): **median ≤ 0.6 s, p95 ≤ 1.0 s** (stretch ≤ 0.3 s).
- Report per variant: quality, latency, memory, size. Charts go in the README.

## Environment
One command builds everything (uv, Python 3.12 .venv, packages, ffmpeg, Jupyter kernel, checks):
```
bash setup.sh
source .venv/bin/activate
jupyter lab          # kernel: "localflow (Python 3.12)"
```
Python 3.12, not the system 3.15 (MLX support). Code lives **inside the notebooks**, with comments; only shared bits are in `scripts/`
(`prompts.py` = the cleanup system prompt used everywhere, `metrics.py` = exact match / WER / CER / memory helpers, `check_env.py`).
All data is JSONL. Raw pairs: `{id, category, domain, context, difficulty, raw, clean, model}`. Training: MLX chat format `{"messages": [...]}`.

## Notebooks (run in order)
| Notebook | What it does |
|---|---|
| 01_data_generation | Teacher prompts, 13 task categories x 12 subject domains (CS ~30%), 24-sample test run, then guarded full run (10,200) and hard golden run (800) |
| 02_speech_to_text | Whisper large-v3-turbo (mlx-whisper, fp16) on LibriSpeech test-clean: WER, RTF, memory, size; reusable `benchmark()` for quantised versions |
| 03_data_processing | Filters, exact + MinHash dedupe, golden leakage removal, split 9,500 / 500 / golden 1,000, MLX chat files, token-length check |
| 04_base_model | Qwen3.5-0.8B BF16 untuned baseline (thinking off): exact/WER/CER, latency, tokens/s, peak memory |
| 05_lora_finetune | LoRA r16 BF16 via mlx_lm.lora: resumable checkpoints every 100 steps, caffeinate, progress/ETA, live loss plot, summary + best adapter |
| 06_fuse_quantize | Fuse adapters_best → BF16 model, quantise to 8-bit and 4-bit (affine, group 64), sizes chart, sanity outputs |
| 08_qlora | QLoRA overnight: quantise base to 8-bit and 4-bit, train LoRA r16 on each (same hyperparameters as 05), resumable; adapters kept separate |
| 07_evaluation | Golden set (1,000) through base, LoRA BF16/8/4-bit, QLoRA 8/4-bit, Qwen3.5-0.8B base, DeepSeek V4 Pro, Claude Opus. Three layers: CER/WER/exact; task checks (scripts/task_metrics.py: fillers removed, content kept, invented, leaked corrections, untouched, format); Claude-as-judge blind 'usable as-is' on 200 (claude CLI = free) + human blind A/B (30) |
| 09_end_to_end | 200 golden dictations spoken by macOS voices (6 accents) → Whisper turbo → each cleanup model; final-text quality + latency breakdown vs 1 s target |

## Directory layout
```
data/raw/         teacher model outputs, unprocessed (JSONL)
data/processed/   train.jsonl, valid.jsonl (MLX chat format)
data/golden/      golden.jsonl (never trained on)
scripts/          shared helpers (prompts, metrics, env check)
archive/          superseded files
training/         MLX LoRA/QLoRA configs and run scripts
eval/             evaluation scripts + results
notebooks/        Jupyter notebooks: data inspection, training curves, eval charts
runs/             one folder per training run: config, logs, metrics
models/           local weights, adapters, quantised models (gitignored)
engine/           Swift package: LocalFlowCore library + `localflow` CLI
app/              native macOS menu-bar app (Swift)
```

## Status
| Phase | Status |
|---|---|
| 0. Project setup | done |
| 1. Data generation | done: 10,183 train + 800 hard golden (DeepSeek V4 Pro, $2.22) |
| 2. Fine-tuning experiments | done: LoRA BF16, fused 8/4-bit, QLoRA 8/4-bit (Qwen3-0.6B) |
| 3. Whisper benchmark + evaluation | done: nb 02, 04, 07, 09, human A/B (Opus 19, ours 9, same 2) |
| Shipping model | **qwen3-0.6b-cleanup-8bit** (LoRA → 8-bit, 0.63 GB) |
| App design | done 8 Dec 2026: decisions in BUILD_BRIEF.md §5 |
| 4. Swift engine + CLI | **done** (M1–M3). Nemotron 560 ms is the speech engine. Notebook 10 parts 1–3 |
| 5. Mac app + installer | **M4, M5 done** (T5, T7, T8 pass on the real app). **M6 done** (T12a passed, owner). **M7 done**: GitHub repo and the three Hugging Face models public, release attached, T12b passed (public install) |
| 6. README, HF model cards, publish | done: README, docs pages, model cards; everything public on 9 Dec 2026 |

## Decisions log
- 2026-12-06: Fresh project; earlier `nemo-dictate` / Nemotron prototype is not reused.
- 2026-12-06: Qwen3 0.6B chosen (no small Qwen4 released yet; only Qwen4-35B-A3B open).
- 2026-12-06: Whisper large-v3-turbo, no fine-tuning.
- 2026-12-06: Fine-tune in BF16 then quantise (main path); QLoRA/QAT as comparisons.
- 2026-12-06: Data from open-weight model via OpenRouter ($9 budget).
- 2026-12-08: Shipping cleanup model: LoRA → fused → 8-bit (`qwen3-0.6b-cleanup-8bit`) + engine guardrails.
- 2026-12-08: App is **Mac only** (Apple Silicon); portfolio goal. No Windows/Linux, Tauri, GGUF, Docker, pip package.
- 2026-12-08: **Native Swift menu-bar app**; cleanup via **MLX Swift** (same MLX 8-bit model, parity test required).
- 2026-12-08: ASR: **WhisperKit** (built first) vs **Nemotron streaming via FluidAudio**, benchmarked; winner default.
- 2026-12-08: v1 shows a listening pill near the cursor with background streaming; live text is a later toggle. (Superseded the same day: live text is part of the build.)
- 2026-12-08: Core Swift library + CLI first, then the app. One-line `curl | sh` install; models from HF on first launch.
- 2026-12-08: No paid Apple account: ad-hoc signed releases, self-signed dev certificate. UX reference: Wispr Flow (patterns only).
- 2026-12-08: Scope: **one complete build** for daily use + portfolio/CV, not a versioned product (no roadmap, no update channel, no Homebrew). Live text in the pill is part of the build (switchable). Xcode 27.2 + Metal Toolchain installed.
- 2026-12-08: Build plan approved. Nemotron streaming is built first (Whisper always encodes 30 s, about 1 s per pass, which breaks the 0.6 s target); WhisperKit is the comparison. Faster cleanup decoding (prompt-prefix cache + prompt lookup), judged on quality rather than identical output. Hold Right ⌘, double-tap for hands-free. macOS 15 minimum. Nothing pushed or published before the owner says so.
- 2026-12-08: Cleanup engine settings (nb 10): fast decoder (prefix cache + 7-token prompt lookup); no always-on repetition penalty, one retry at 1.1 after a loop; long dictations split at 100 words, not 150; extra guardrail: over 40% of output words never said → paste the dictated text.
- 2026-12-09: Name stays **LocalFlow** (owner). Hugging Face account: `dchaitanyapavan`. Publishing goes **private first**: the GitHub repo and the Hugging Face model are created private, the owner reviews the README, GIF and model page as they really render, and only then are they made public. The one-line install and T12b run after the switch to public (a private release can't be downloaded without signing in).
- 2026-12-09: **Data stays private** (owner): the training, validation and test sets, the data-generation notebook (01) and files listing test examples (`reports/e2e_examples.csv`, `reports/eval_examples_worst_4bit.csv`) are never published. The README and model cards still say where the data came from (DeepSeek V4 Pro via OpenRouter, $2.22, 13 kinds of mess, 12 subjects). A few examples inside notebooks and the README are fine. Those two CSVs are in the local git history, so it must be rewritten before the first push.

## Log
- 2026-12-06: Project created.
- 2026-12-06: Added requirements.txt, .env.example, notebooks/, runs/. Python logic in .py, analysis in notebooks, data in JSONL.
- 2026-12-07: Python env is a project .venv (conda not on PATH; system Python 3.15). Step 1 written: scripts/prompts.py, scripts/generate.py, notebooks/01_data_generation.ipynb. Teacher default deepseek/deepseek-v4-pro.
- 2026-12-07: setup.sh (uv + Python 3.12). Notebooks 01-04 built with code in cells. Teacher deepseek/deepseek-v4-pro with reasoning disabled. Added symbols_math and code_dictation categories and 12 subject domains for variety. Old scripts/generate.py moved to archive/.
- 2026-12-07: Prompt v3 (keep hedges, no markdown, number style, symbols keep surrounding prose, bracket rules), batch 10, provider sort=price. Full train run: 10,183 pairs, $1.84, 36 min, 0 failed batches. Audit: ~1.5% of pairs over-deleted (clean reduced to just a formula/command); notebook 03 now filters clean <35% of raw words.
- 2026-12-07: Golden hard set: two runs of 800 (both batch 20, $0.18 + $0.19) pooled to 1,600, filtered (1,497 pass) and stratified to 800 by category share, round-robin across subjects. Originals in archive/. Next: notebook 03.
- 2026-12-07: Base model switched to Qwen3.5-0.8B (scripts/config.py). Plan: one LoRA BF16 run → 4 variants (base, LoRA BF16, 8-bit, 4-bit) + DeepSeek V4 Pro and Claude references. QLoRA decided after results. Evidence goes to reports/ (figures, data_summary.json, training_runs.jsonl) and runs/<run>/ (config, metrics, logs, summary).
- 2026-12-07: First LoRA attempt (batch 8) hit Metal out-of-memory on step 1 (Qwen3.5 vocab ~248k makes logits large). Now batch 4 + gradient checkpointing, eval every 200 / save every 100. mlx-lm 0.32.2 changed its console output, so training runs via scripts/train_lora.py (TrainingCallback → JSON lines) instead of parsing text. Failed run moved to archive/.
- 2026-12-07: Qwen3.5-0.8B LoRA ran at 0.08 it/s, ~15 tok/s (≈24 h for 3 epochs): mlx-lm qwen3_5.py uses gated_delta kernel only when not training, per-token Python loop otherwise. Loss was dropping fine (val 0.76 → train 0.22 @20). Switched back to Qwen3-0.6B, batch 8 + grad checkpointing. Runner now reads metrics from a file written by scripts/train_lora.py (mlx-lm's rich UI split stdout lines).
- 2026-12-07: Built notebooks 06 (fuse + quantise) and 07 (evaluation) and scripts/cleanup_infer.py (shared MLX inference with timing). Training of qwen3-0.6b LoRA in progress (~0.3 it/s, 3,480 steps).
- 2026-12-07: Built notebook 08 (QLoRA 8-bit then 4-bit, ~6-7 h, for overnight) and added both QLoRA runs to notebook 07 (quantised base + adapters_best).
- 2026-12-07: Notebook 07 extended (Opus contestant, task checks, blind Claude judge via claude CLI, human A/B widget). Notebook 09 built (end-to-end voice test with macOS say voices). Next session order: 02 → 04 → 07 (local, then API_TO_RUN, judge, A/B) → 09.
- 2026-12-08: QLoRA done. 8-bit best val 0.1281 (= BF16 LoRA 0.1282), 271 min, 3.78 GB. 4-bit best val 0.137 @1200, ~264 min active (Mac slept ~8 h overnight; summary has active_train_time_min), 3.48 GB. Next: 02 → 04 → 07 → 09.
- 2026-12-08: Whisper turbo FP16 on LibriSpeech test-clean (100 clips): WER 2.73% (3.31% before fixing quote-mark normalisation in metrics.py), 8.9x real time, median 0.77 s/clip, 2.48 GB. Added live dictation view requirement (grey provisional → dark committed → swap to cleaned text on release).
- 2026-12-08: Notebooks 07 and 09 done. Voice end-to-end (200 clips, 6 voices, median 15 s): LoRA 8-bit CER 14.8 vs Whisper-only 34.5, cleanup 0.40 s, total 1.29 s median. LoRA 4-bit loops on voice (CER 28.9). **Shipping model: LoRA 8-bit.** Engine must cap output length, use repetition penalty and fall back to the Whisper transcript on loops. Full results in HANDOFF.md.
- 2026-12-08: App design discussion done. Wrote `BUILD_BRIEF.md` (full handover: results, file map, decisions, behaviour spec, guardrails, acceptance tests T1–T13, milestones M0–M7, research checklist, open questions). Next: the build plan.
- 2026-12-08: **M1 done.** Local git repo, Swift package (`engine/`), CLI, empty menu-bar app (XcodeGen, `make app`), stable self-signed dev certificate (signing identity unchanged across a rebuild), `make test`, CI file, LICENSE/NOTICE. Spike S1, Nemotron EN 0.6B at 560 ms chunks, 20 voice clips on the M1 Pro: 22–24x real time, 22 ms per chunk, tail after release 21 ms median / 23 ms p95 (35 ms on the first run), load 0.2 s (15.8 s the first time), about 0.65 GB including 596 MB of Neural Engine memory → **go**. Seen in the transcripts, for M3: first word sometimes lost, ends clipped, "no wait" heard as "no weight", numbers written as words.
- 2026-12-08: **M2 done.** Swift cleanup engine, guardrails, chunker, `localflow clean` and `bench`, 19 unit tests, notebook 10 part 1. T1: prompts identical for 1,000 golden + 200 voice inputs. T2: CER 12.16 (Python 12.57), 90.2% identical; the rest split at near-ties in 16-bit rounding. T2b: fast decoder 88–90% identical, CER no worse, voice median 0.46 → 0.20 s, p95 0.98 → 0.45 s. T3: 200 voice clips, 0 garbage, 0 left as dictated, CER 13.7, leaked 17.1%; golden CER 10.7, 4 of 1,000 left as dictated. About 0.95 GB of memory. The 100-word split and the never-said rule were chosen on these same sets, so the final CER is slightly optimistic. Known gaps: missed or over-applied corrections, spoken code, occasionally obeys "ignore the previous instructions…".
- 2026-12-08: Human blind A/B done by the owner (nb 07 Step 8, 30 examples where the outputs differ): Claude Opus better 19, ours better 9, same 2 (sign test p = 0.09). Losses are mostly presentation: typeset maths, lists, capitalised names. `localflow listen` works with the owner's voice and microphone.
- 2026-12-08: M3 results so far. Nemotron 560 ms is the default speech engine (only one expected to meet T5). T6: CER 15.2 passes (limit 15.5); leaked corrections 19.5% **miss** the 18% limit (Whisper 17.05%, but 2.5–3.3 s wait). T5 in the CLI, first 81 of 200 clips at speaking speed: median 0.39 s, p95 0.65 s. The run was paused at 81 to build the app; the rest goes into a new file.
- 2026-12-08: **M4 app built.** Hold-to-talk and double-tap, Esc, pill, caret finder, paste with clipboard restore, password-field block, setup window, resumable model download, history, basic settings. 53 unit tests pass. Five clips through the app's own dictation loop (audio from files, paste into its own text view): 0.24–0.41 s from release to text; ready 0.7 s after launch. Not yet checked: real microphone, ⌘V into other apps, real permissions (T9–T11, owner), model download in the real app. macOS 27.3 isn't available yet, so testing is on 27.2.1. Build files moved to `build/work.noindex`, so Spotlight finds only `build/LocalFlow.app`.
- 2026-12-09: **M4 done.** The owner ran T9–T11 (every app, clipboard, edge cases) on macOS 27.2.1: all pass. macOS 27.3 isn't out yet, so the permission retest waits for it. T5, T7 and T8 on the real app move into M5, where they are measured with live text on and off.
- 2026-12-09: **M3 done.** Real-time run finished (all 200 clips, CLI): median 0.39 s, p95 0.66 s, max 0.90 s; CER 15.2, leaked corrections 19.5% (misses 18%, accepted: Whisper is 17.4% but waits 2.3 s median); 1.60 GB. WhisperKit on 20 clips: median 2.29 s, p95 3.34 s. Notebook 10 part 2 → `reports/swift_engine_summary_m3.json`.
- 2026-12-09: **M5 done.** Live text in the pill (grey while it may change, then settled, then the cleaned text for 0.6 s), icon B (owner's choice) in the Dock and menu bar, full settings, start/stop sounds, launch at login, paste-last shortcut, idle unload, Reduce Motion, VoiceOver labels; 58 unit tests pass. App test, 200 clips × live text on/off (`eval/results/swift/app_realtime__both.jsonl`): **T5** on: median 0.40 s, p95 0.74 s; off: 0.41 s, 0.72 s; live text costs 0.1 ms (median of 199 pairs). Slowest (1.0–1.35 s) are 44–77-word dictations where cleanup takes ~1 s. **T7** 1.57 GB including the Neural Engine. **T8** ready after 0.62 s median, 1.22 s worst (10 launches). One run of 400 timed out (no paste) and is missing. Found and fixed: the memory reading counted the Neural Engine twice inside the app (macOS includes it in the app's footprint, not in the CLI's); `ProcessMemory.total` now counts it once. Notebook 10 part 3 → `reports/swift_app_summary_m5.json`.
- 2026-12-09: **M6 built.** `tools/build_app.sh --release` now builds into `build/work.noindex/release` (it used to overwrite the daily copy, whose permissions would then stop working) and zips to `build/LocalFlow.zip` + SHA-256. `install.sh`: Apple Silicon and macOS 15 check, download, checksum, signature check, quit, replace in /Applications or ~/Applications, put the old app back on any error, reset permissions only when the build changed, open. `uninstall.sh`: asks, removes the login item (new `--remove-login-item` launch argument) and permissions, moves the app, models, settings, history and caches to the Trash. `release.yml`: by hand only, uploads to the single release (tag `localflow`), replacing the files. Tested here against a local server, in scratch folders: fresh install, update over an old copy, damaged checksum, server down, failed copy (old app put back), uninstall with y / n / no keyboard. Not testable here without touching the owner's own setup: the permission reset, the login item, a real /Applications install → T12a in a fresh macOS user.
- 2026-12-09: **M6 done.** The owner ran T12a in a fresh standard macOS user against `make serve-release`: install, setup, re-install, login item, uninstall: all pass. The Mac felt sluggish with the second user logged in.
- 2026-12-09: **M7 docs pages written.** Eight pages under `docs/` (data, training, quantisation, evaluation, engine, app, troubleshooting, lessons) plus an index, each checked against the code and the result files; GitHub social preview `docs/media/social.png` (`tools/draw_social.swift`). Data stays private (owner, 9 Dec): notebook 01, the train/valid/test sets and the two CSVs that list test examples are gitignored and only described; notebooks 02 and 07 are now tracked with local paths removed. Still to do in M7: the demo GIF (owner records), remove the two CSVs from the git history before the first push, pin the model commit in `models.json`, then private repos on the owner's go-ahead.
- 2026-12-09: Owner's own Mac cleaned up: old copies, LocalFlowBench, their settings, permission entries and login item removed (to the Trash); one LocalFlow installed in /Applications with `install.sh` from a local server. Model-download test in the owner's account (uninstall, reinstall, download both models from the local stand-in server): all 25 files arrived and match their SHA-256. `modelServer` setting removed afterwards, so downloads go to Hugging Face.
- 2026-12-09: **No demo GIF** (owner's choice): the README opens with a still picture of a real run (`tools/draw_hero.swift`, light and dark; the sentence spoken by a macOS voice through the app's speech and cleanup models). `docs/demo-recording.md` removed. Git history rewritten to drop `reports/e2e_examples.csv` and `reports/eval_examples_worst_4bit.csv` from every commit (old history kept in `.git/backup-before-history-clean.bundle`, never pushed). **Private GitHub repo** `dchaitanyapavan/localflow` created and `main` pushed (owner's go-ahead); Actions are off while private (macOS minutes) and go back on when public. Hugging Face uploads are staged in `build/work.noindex/hf` (adapter config without local paths) and wait for the owner's `hf auth login`.
- 2026-12-09: **Private Hugging Face repos** (owner's login): `dchaitanyapavan/localflow-cleanup-qwen3-0.6b-8bit`, `-bf16`, `-lora`, each with its card and `cleanup_prompt.v1.txt`; the adapter config has no local paths. `models.json` pins the 8-bit model at commit `6c318f9` (every file downloaded back and checked). Charts and the README picture are now one white-background image each: GitHub picks light/dark pairs from the computer's setting, so dark charts showed on a white page. README says LocalFlow is Mac-only for now. At the owner's request the repository no longer shows Claude: the co-author lines were removed from every commit, and the three working notes for the assistant (`CLAUDE.md`, `HANDOFF.md`, `BUILD_BRIEF.md`) were taken out of the history and are gitignored (still on this Mac). Release rebuilt with the pinned model and attached to the private GitHub release.
- 2026-12-09: **M7 done. Public.** GitHub repo `dchaitanyapavan/localflow` and the three Hugging Face models made public (GitHub Actions left off until CI is checked). **T12b passed** (owner): app and models removed, then installed with the public one-line `install.sh`; the installed app is byte-identical to the published release (build `29565b9`) and all 25 model files came from Hugging Face (Nemotron at `0651794`, cleanup 8-bit at `6c318f9`) and match their SHA-256. The owner now uses it daily. Still open: upload `docs/media/social.png` as the social preview (web only), check CI before turning Actions on.
