# Quantisation

This page answers: how did the trained model go from 1.19 GB to 0.63 GB, what did that cost in quality, and why does the app ship the fused 8-bit model rather than the QLoRA one? In short: I merged the LoRA adapter into the model, then rounded the weights to 8 bits. That halves the size and loses nothing I can measure. At 4 bits it loses quality on text and starts to loop on voice.

## Fuse, then quantise

**Fusing** folds the LoRA adapter into the base weights, so the result is one ordinary model with no adapter. Each adapted layer becomes `W' = W + scale × B × A`. It is the same maths done once in advance, so quality does not change. It took 4 seconds.

**Quantising** stores each weight with fewer bits. I used MLX's affine, group-wise method:

- Weights are split into groups of 64 along each row.
- Each group stores a 16-bit scale and a 16-bit bias.
- Each weight is stored as a small integer, so `w ≈ scale × q + bias`.

The scale and bias add 32 bits per 64 weights, half a bit per weight. So "8-bit" costs **8.5 bits per weight** and "4-bit" costs **4.5**. MLX reported 8.501 and 4.501. Embeddings and linear layers are quantised; the normalisation layers are not. Each quantisation took about a second. Notebook [06](../notebooks/06_fuse_quantize.ipynb) has the steps.

I used this order on purpose: train in 16-bit, fuse, then quantise. The other order, QLoRA, is covered below.

## Sizes

| Variant | Bits per weight | Size | Of the 16-bit size |
|---|---|---|---|
| Fused, 16-bit (BF16) | 16 | 1.192 GB | 100% |
| **8-bit** | 8.5 | **0.633 GB** | 53% |
| 4-bit | 4.5 | 0.335 GB | 28% |

The model has 596 million parameters.

![Size of each variant](../reports/figures/model_sizes.png)

## What it cost in quality: text

Scored on the 1,000 golden examples (800 hard, 200 normal). CER is character error rate: lower is better.

| Variant | CER % | Corrections left in % | Judge: usable as is % | Median cleanup | Peak memory |
|---|---|---|---|---|---|
| LoRA 16-bit | 12.2 | 14 | 63.0 | 0.53 s | 1.74 GB |
| **LoRA 8-bit** | 12.6 | 14 | 62.5 | 0.38 s | 1.08 GB |
| LoRA 4-bit | 14.1 | 17 | 49.5 | 0.32 s | 0.80 GB |

8-bit is within 0.4 CER points of 16-bit and is faster and smaller. 4-bit is faster again but about 2 points worse on CER, and a Claude judge calls 13 points fewer outputs usable as they are. The judge is also a contestant in this evaluation, so treat its scores as a rough guide.

One place 8-bit does slip: on maths and symbols, CER rises from 19.7 to 24.4.

## What it cost in quality: voice

The harder test is the full pipeline on 200 dictations spoken by six macOS voices, recognised by Whisper, then cleaned.

| Pipeline | CER % | Corrections left in % | Median cleanup |
|---|---|---|---|
| Speech recognition only | 34.5 | 63 | none |
| LoRA 16-bit | 14.9 | 17 | 0.54 s |
| **LoRA 8-bit** | **14.8** | 17 | 0.40 s |
| LoRA 4-bit | **28.9** | 20 | 0.34 s |

On voice, 8-bit is the same as 16-bit. 4-bit has about twice the error of 8-bit.

The reason is **repetition loops**. Voice transcripts are messier than text, with no punctuation and recognition mistakes. On 5 of the 200 clips the 4-bit model fell into a loop and kept printing the same thing ("? ? ? ?…"). The 8-bit model did this on 1 of 200. A looping output is worse than no cleanup, which is why the app caps output length and falls back to the raw transcript. Even on short text the 4-bit model drifts: on one sanity input it turned "um so lets meet at seven oh no cancel that eight o'clock" into "So let's meet at 8 o'clock." while 8-bit gave "Let's meet at 8:00."

## Why fused LoRA 8-bit ships, not QLoRA

QLoRA (see [training](training.md)) trains the adapter on an already-quantised base. It looked good on text, and its 4-bit model recovers most of the loss.

| Variant | Text CER % | Voice CER % | Voice corrections left in % | Voice median cleanup | Size |
|---|---|---|---|---|---|
| LoRA 8-bit (fused) | 12.6 | 14.8 | 17 | 0.40 s | 0.633 GB |
| QLoRA 8-bit | 11.7 | 14.5 | 18 | 0.62 s | 0.674 GB |
| LoRA 4-bit (fused) | 14.1 | 28.9 | 20 | 0.34 s | 0.335 GB |
| QLoRA 4-bit | 11.2 | 15.2 | 20 | 0.60 s | 0.376 GB |

QLoRA is slightly better on text. On voice the two 8-bit models are 0.3 CER points apart, which I treat as a tie. QLoRA 4-bit does not show the collapse in voice CER that fused 4-bit does.

The deciding factor is speed. The QLoRA adapter stays separate from the base, so every token pays for the extra adapter maths: cleanup takes 0.60 to 0.62 s, against 0.40 s for the fused model. Total median wait for a dictation was 1.51 s against 1.29 s. The fused model is also a plain model folder with no adapter to load. Two things I did not test: merging a QLoRA adapter into its base, which would remove the speed gap, and any QAT (quantisation-aware training) run. Neither looked likely to beat a tie on quality.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../reports/figures/readme/variants-dark.png">
  <img src="../reports/figures/readme/variants-light.png" alt="Character error rate on 1,000 hard examples, with model size, for every variant and Claude Opus.">
</picture>

## What I'd do differently

- **Mixed precision.** Keeping sensitive layers (the embeddings and last layer) at 8-bit and the rest at 4-bit might give a 4-bit-sized model without the loops. I did not try it.
- **Test merging QLoRA.** If the merged QLoRA 8-bit model matches the fused one on speed and keeps its small text lead, it would be the better ship. I stopped because voice quality was already tied.
- **Loops are a decoding problem too.** The app's guardrails handle them for 8-bit. They are the reason I would not ship 4-bit even with guardrails: it still gets 2 points worse on text.
