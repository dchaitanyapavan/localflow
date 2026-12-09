# Lessons: what went wrong and what I learned

This page answers one question: where did the project go off the plan, and what did each surprise teach me? The items are in roughly the order they happened. Numbers come from the project log and notebooks [05](../notebooks/05_lora_finetune.ipynb), [07](../notebooks/07_evaluation.ipynb), [08](../notebooks/08_qlora.ipynb), [09](../notebooks/09_end_to_end.ipynb) and [10](../notebooks/10_swift_engine_benchmark.ipynb). The full scores are in [evaluation.md](evaluation.md).

## Training

### The first base model trained too slowly

I started with Qwen3.5-0.8B. Training ran at 0.08 steps a second, about 15 tokens a second, which is roughly 24 hours for 3 epochs. The loss was fine. The cause is in the MLX code for that model: it uses its fast kernel for the gated delta layers only when not training, and falls back to a Python loop over tokens otherwise. I switched to Qwen3-0.6B, which trains at about 0.3 steps a second. Lesson: check training speed on your framework before choosing a model, not only the model's score.

### Metal ran out of memory on step 1

The first run, with batch size 8, failed on its first step with a Metal out-of-memory error. Qwen3.5's vocabulary is about 248,000 tokens, so the logits (the scores for every possible next token) are huge. I moved to batch 4 with gradient checkpointing, which recomputes some values instead of storing them. Qwen3-0.6B later trained at batch 8 with checkpointing, peaking at 4.33 GB. Lesson: on 16 GB, the vocabulary size matters as much as the parameter count.

### The training tool changed its output

mlx-lm 0.32.2 changed its console output, and its progress display split lines of text, so parsing the log broke. I wrote a small wrapper (`scripts/train_lora.py`) that records metrics through a callback as JSON lines. Lesson: never parse another tool's console text if it offers a hook.

### The best model came from epoch 1

Validation loss fell from 1.615 to 0.128 by step 1,000, then rose to 0.171 at the end of 3 epochs (3,480 steps). Later epochs overfit. The runner kept the best checkpoint, so nothing was lost, but the later epochs did not help.

### The Mac went to sleep

The overnight QLoRA runs lost about 8 hours when the Mac slept. The run summary now records active training time (about 264 minutes for the 4-bit run) as well as wall-clock time. Lesson: keep a long run awake and log both.

### A bad metric made Whisper look worse

My Whisper score was 3.31% WER until I found a quote-mark normalisation bug in the scoring code. Fixed, it was 2.73%. Lesson: check the scorer on easy cases first. Separately, an audit of the teacher's data found about 1.5% of pairs where the "clean" text had lost most of the content, so notebook 03 now drops pairs whose clean text is under 35% of the raw word count.

## Quantisation and loops

### 4-bit looked fine on text and failed on voice

On typed text, 4-bit cost 1.5 points of CER over 8-bit (14.1 against 12.6). On voice, it fell into repetition loops ("? ? ? ?") on 5 of 200 clips, which pushed CER to 28.9. The 8-bit model looped once in 200. QLoRA 4-bit recovered on text but was still no better on voice. Lesson: test the shipped format on the real input, not only on the benchmark that is easy to run.

### The loop detector cried wolf

My first rule called anything a loop if the same 1 to 4 tokens repeated 4 times. That misfired on valid text such as `8.8.8.8`, long hex values like `0x0000...` and `0000011`. The final rule needs a pattern of up to 24 tokens, repeated at least 4 times, covering at least 20 tokens. It gave no false alarms on 1,000 reference answers.

A related surprise: an always-on repetition penalty made things worse. This task mostly copies its input, and the penalty punishes copying. At a penalty of 1.1 on the text test set, 179 outputs got better and 340 got worse. The app uses no penalty and retries once at 1.1 after a loop, which rescued 1 of 3 loops. The evidence is thin, but the retry never touches a normal output.

### Long dictations fell apart

Cleaned in one piece, 230 to 680-word dictations scored CER 43.3, and the model dropped up to three quarters of the text. Splitting at 100 words brought it to 14.3. I had planned 150 words.

## Speech recognition

### Whisper's 30-second window

Whisper always processes a 30-second window. One pass takes about 1.5 seconds on this Mac, however short the speech. That alone breaks the 0.6 second target, however fast the cleanup is. WhisperKit measured a median wait of 2.29 s on 20 clips. I built the streaming engine first, Nemotron, and kept Whisper as the comparison. Lesson: read how a model batches its input before building around it.

### Nemotron dropped first words and misheard "no wait"

Without silence before the speech, Nemotron often lost the first word: it was right on 144 of the clips with no padding and 188 with 0.3 s of silence before and after. And it heard "no wait" as "no weight", which defeats the correction the cleanup model is meant to apply. A small repair rule, which stands down when the nearby words suggest real weight, lowered CER from 16.2 to 15.2 in the full pipeline.

### The faster decoder is not bit-identical

Copying guesses from the input and checking them in one pass is faster but does not give the same tokens: 88 to 90% of outputs matched plain decoding in Swift. Plain Swift against Python also matched only 90.2%. In the cases I examined, the model's top two choices were almost tied, often exactly, and a single 16-bit rounding step (0.125) decided it. Lesson: for a model, "identical" is the wrong test. I judged the decoder on quality, and the median cleanup time fell from 0.46 to 0.20 s with no loss.

## The app

### The memory reading counted the Neural Engine twice

Inside the app, macOS already includes the Neural Engine's memory in the app's footprint. In the command-line tool it does not. My app measurement added them and so counted that memory twice. After the fix the app measured 1.57 GB. Lesson: when two tools report "memory", find out what each one counts.

### A release build overwrote my daily copy

macOS ties permissions to the app's code signature. A release build into the same folder replaced my everyday copy, and its permissions stopped working. Release builds now go to a separate folder, and local builds use a stable self-signed certificate so permissions survive a rebuild. The installer resets permissions only when the build changed.
