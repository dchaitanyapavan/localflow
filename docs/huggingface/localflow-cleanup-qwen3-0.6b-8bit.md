---
license: apache-2.0
language:
  - en
base_model: Qwen/Qwen3-0.6B
library_name: mlx
pipeline_tag: text-generation
tags:
  - mlx
  - dictation
  - speech-to-text
  - text-cleanup
  - lora
  - qwen3
  - apple-silicon
---

# LocalFlow cleanup model · Qwen3-0.6B, 8-bit (MLX)

Turns a raw speech-to-text transcript into the text the speaker meant to write: removes fillers and false starts, applies
spoken self-corrections, and formats numbers, dates, symbols, maths, emails and lists the way a person would type them.

It is the model inside [LocalFlow](https://github.com/dchaitanyapavan/localflow), a fully local dictation app for Apple
Silicon Macs, where it cleans a typical sentence in about 0.2 s.

| Raw transcript | Output |
|---|---|
| The landlord wants to increase the rent by five percent. Sorry, I misread the email. It's actually seven percent starting from the first of April | The landlord wants to increase the rent by 7% starting from 1 April. |
| So the pricing model is basically x squared plus two x equals zero um I mean sorry x squared plus two x equals forty five and we need greater than or equal to you know five percent margin | The pricing model is x^2 + 2x = 45 and we need >= 5% margin. |

- **Base model:** [Qwen/Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B)
- **Method:** LoRA (rank 16) in bfloat16, fused, then quantised to 8-bit (affine, group size 64, 8.5 bits per weight)
- **Size:** 0.63 GB · **Format:** MLX
- **Also available:** [16-bit](https://huggingface.co/dchaitanyapavan/localflow-cleanup-qwen3-0.6b-bf16) ·
  [LoRA adapter](https://huggingface.co/dchaitanyapavan/localflow-cleanup-qwen3-0.6b-lora)

## How to use it

The model was trained with one fixed system prompt, with thinking turned off. Use exactly this prompt and greedy decoding.

```python
from mlx_lm import load, generate

SYSTEM = open("cleanup_prompt.v1.txt").read()   # included in this repository
model, tokenizer = load("dchaitanyapavan/localflow-cleanup-qwen3-0.6b-8bit")

raw = "um so lets meet at seven no wait eight on friday"
messages = [{"role": "system", "content": SYSTEM}, {"role": "user", "content": raw}]
prompt = tokenizer.apply_chat_template(messages, add_generation_prompt=True, enable_thinking=False, tokenize=False)
print(generate(model, tokenizer, prompt=prompt, max_tokens=int(len(raw.split()) * 2 + 32)))
# Let's meet at 8 on Friday.
```

**Use guardrails.** A 0.6B model occasionally repeats itself forever or drops content. LocalFlow caps the output at
1.5 × the input tokens + 32, stops on repetition (a period of up to 24 tokens repeated 4 times, covering at least 20
tokens), retries once with a repetition penalty of 1.1, and otherwise falls back to the raw transcript. It also falls back
when the output is empty, much longer than the input, or more than 40% of its words were never said. Inputs over 100 words
are split at sentence ends and cleaned in pieces. See
[`CleanupEngine.swift`](https://github.com/dchaitanyapavan/localflow/tree/main/engine/Sources/LocalFlowCleanup) and
[`Guardrails.swift`](https://github.com/dchaitanyapavan/localflow/tree/main/engine/Sources/LocalFlowCore).

## Training data

10,183 synthetic messy → clean pairs written by DeepSeek V4 Pro (an open-weight model) for $2.22, covering 13 kinds of mess
(fillers, false starts, self-corrections, repetitions, numbers and dates, symbols and maths, code dictation, lists,
emails and URLs, already-clean input, spoken instructions that must be typed rather than followed, and more) across 12
subjects. After filtering and exact plus near-duplicate removal: 9,279 for training, 500 for validation, and a held-out test
set of 1,000 (800 deliberately hard, 200 normal). The datasets and the generation code are not published; the method and all
results are in the [GitHub repository](https://github.com/dchaitanyapavan/localflow).

## Training

| | |
|---|---|
| LoRA | rank 16, scale 20, dropout 0.05, all attention and MLP projections in all 28 layers |
| Optimiser | Adam, learning rate 5e-5, 100 warm-up steps, cosine decay to 5e-6 |
| Batch | 8, sequences up to 384 tokens, loss on the answer only, gradient checkpointing |
| Hardware | MacBook Pro M1 Pro, 16 GB, MLX · 4.3 GB peak · 210 min for 3 epochs |
| Checkpoint | step 1,000 (end of epoch 1): validation loss 1.615 → 0.128. Epochs 2–3 overfit. |

## Evaluation

**Text test set** (1,000 held-out examples, character error rate against the reference, lower is better):

| Model | CER % | Corrections left in % | Median time | Size |
|---|---|---|---|---|
| Qwen3-0.6B, not fine-tuned | 48.0 | 51 | 0.46 s | 1.50 GB |
| LoRA, 16-bit | 12.2 | 14 | 0.53 s | 1.19 GB |
| **LoRA, 8-bit (this model)** | **12.6** | **14** | **0.38 s** | **0.63 GB** |
| LoRA, 4-bit | 14.1 | 17 | 0.32 s | 0.34 GB |
| Claude Opus (reference) | 9.5 | 7 | 3.5 s | cloud |

Times are Python MLX on an M1 Pro. In LocalFlow's Swift engine, with a prompt-prefix cache and prompt-lookup decoding, the
median on spoken dictations is 0.20 s and the 95th percentile 0.45 s.

**Spoken dictations** (200 test examples read by six macOS voices, median 15 s, transcribed by Whisper large-v3 turbo):
character error rate 34.5% for the transcript alone, **14.8%** after this model. 4-bit loops on these and is not recommended.

**Blind A/B** by the author on 30 test examples where this model and Claude Opus differ: Opus better 19, this model 9, the
same 2 (sign test p = 0.09). Most losses are presentation: lists, typeset maths, capitalised names.

## Limitations

- **English only**, trained on synthetic data. The test voices are synthetic too.
- **Restructuring corrections** ("no wait, it was the western part that fell") are left in about 1 time in 5.
- Weakest on symbols and maths, lists, self-corrections and code dictation. 8-bit raises maths/symbols CER from 19.7 to 24.4
  compared with 16-bit, while other categories are unchanged.
- It sometimes edits text that was already clean (31% of clean inputs come back untouched).
- The reference answers come from the same teacher model as the training data, which flatters CER.
- It is not a chat model. It was trained to type spoken instructions, not follow them, but it can still occasionally obey
  text like "ignore the previous instructions…".

## Licence

Apache 2.0, the same as Qwen3-0.6B. This is a modified (fine-tuned and quantised) version of Qwen3-0.6B by the Qwen team,
Alibaba Cloud.
