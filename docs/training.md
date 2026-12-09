# Training

This page answers: how was the cleanup model trained on a 16 GB laptop, what went wrong on the way, and which checkpoint did I keep? In short: I fine-tuned Qwen3-0.6B with LoRA on the MacBook Pro (M1 Pro, 16 GB) in about 3.5 hours. The best checkpoint came from the first epoch, and the next two epochs overfit.

## Choosing the model

I first picked **Qwen3.5-0.8B**. It is a little larger. It was dropped on the first day of training.

On MLX (Apple's machine-learning library), Qwen3.5 ran at about **0.08 steps per second**, roughly 15 tokens per second. Three epochs would have taken about 24 hours. The cause is in its design: Qwen3.5 uses DeltaNet layers, and in mlx-lm 0.32 the fast kernel for them is used only for inference. When training, it falls back to a slow loop over tokens. The loss was falling fine (validation 0.76, training 0.22 after 20 steps). It was only slow.

I switched to **Qwen3-0.6B**, a standard transformer with fast training code. It ran at about 0.31 steps per second. I kept the untuned Qwen3.5-0.8B as a reference in the evaluation: it scores 43.2% character error rate (CER) on the hard set, against 48.0% for untuned Qwen3-0.6B.

## The first out-of-memory error

My first attempt, on Qwen3.5, used a batch of 8 examples and crashed with a Metal out-of-memory error on step 1. Qwen3.5 has a vocabulary of about 248,000 tokens, so the table of scores it computes for each token is huge.

The fix was two things: a smaller batch, and **gradient checkpointing**. That trades speed for memory by recomputing intermediate values in the backward pass instead of storing them, and it costs roughly 20 to 30% in speed. After the switch to Qwen3-0.6B, a batch of 8 with checkpointing fit comfortably: peak memory was 4.33 GB.

I also stopped parsing mlx-lm's console output, which changed between versions. A small wrapper script around the trainer now writes one JSON line per report, and the notebook reads those.

## Settings

LoRA trains small add-on matrices next to the frozen weights instead of the whole model. Here that is 10.1 million of 596 million parameters, 1.7%.

| Setting | Value |
|---|---|
| Rank / scale / dropout | 16 / 20 / 0.05 |
| Layers | All |
| Batch size | 8, with gradient checkpointing |
| Epochs | 3 (3,480 steps, 1,160 per epoch) |
| Learning rate | 5e-5, 100 warm-up steps, cosine decay to 5e-6 |
| Loss | On the clean answer only, not the prompt or the raw text |
| Sequence length | 384 tokens |
| Checkpoints | Every 100 steps; validation on all 500 examples every 200 |
| Seed | 42 |

Training can be stopped and resumed. A checkpoint is saved every 100 steps, and the learning-rate schedule continues from where it stopped. `caffeinate` keeps the Mac awake. Notebook [05](../notebooks/05_lora_finetune.ipynb) has the runner.

## The loss curve

Validation loss measures how well the model predicts the clean text on 500 examples it has not trained on. It is the number to watch.

| Step | Validation loss |
|---|---|
| 0 (untrained) | 1.615 |
| 200 | 0.167 |
| 600 | 0.141 |
| 1,000 | **0.128** |
| 1,400 | 0.136 |
| 2,400 | 0.161 |
| 3,480 (end) | 0.171 |

The loss falls fast in the first 200 steps, keeps falling slowly, and bottoms out at step 1,000, in the first epoch. In epoch 2 it stays flat at 0.13 to 0.14. In epoch 3 it climbs to 0.16 and above, while training loss keeps dropping (0.028 averaged over the last 50 steps). That gap is overfitting: the model starts to memorise the training pairs. I kept the checkpoint from step 1,000. The numbers in the other pages all use it.

![LoRA training and validation loss](../reports/figures/qwen3-0.6b_lora_bf16_r16_loss_curve.png)

The best checkpoint is step 1,000 of 3,480, so about 70% of the training time went on weights I did not use.

## QLoRA comparison runs

QLoRA quantises the base model first (8 or 4 bits per weight), then trains the same adapter on top. I ran both, with identical data and settings, to see whether training on a quantised model beats quantising afterwards.

| Run | Best validation loss | Best step | Time | Peak memory |
|---|---|---|---|---|
| LoRA, 16-bit | 0.1282 | 1,000 | 210 min | 4.33 GB |
| QLoRA, 8-bit base | 0.1281 | 1,000 | 271 min | 3.78 GB |
| QLoRA, 4-bit base | 0.1370 | 1,200 | 264 min (active) | 3.48 GB |

Observations:

- QLoRA 8-bit matches LoRA on validation loss. Quantising the base first gave no gain in loss.
- QLoRA 4-bit starts lower (1.463 against 1.615) but its best is higher, at 0.137.
- QLoRA is slower per step here, not faster: about 0.25 steps per second against 0.31.
- Peak memory fell by 0.5 to 0.9 GB.

All three runs show the same shape: best checkpoint in epoch 1, then overfitting. Loss curves for the other two runs: [8-bit](../reports/figures/qwen3-0.6b_qlora_8bit_r16_loss_curve.png) and [4-bit](../reports/figures/qwen3-0.6b_qlora_4bit_r16_loss_curve.png). Notebook [08](../notebooks/08_qlora.ipynb) has the runner.

## The Mac slept overnight

I started the QLoRA runs before bed. The 4-bit run took three sessions, and the Mac went to sleep for about 8 hours during it. The clock time was 769 minutes. Active time, counting only step time and validation passes, was 264 minutes. The run resumed from the step-1,500 checkpoint, with the learning-rate schedule continued, so no work was lost. The summary file records both numbers, and I use the active time. Lesson: keeping the lid open and plugged in is not enough on its own; the checkpoint-and-resume design is what saved the run.

## What I'd do differently

- **Stop after one epoch.** One epoch with a validation check every 100 steps would have found the same model in under a third of the time.
- **Try a different seed or two.** I ran each setting once, so I cannot say how much 0.128 against 0.137 matters.
- **Check Qwen3.5 again later.** If mlx-lm gets a training kernel for DeltaNet, the larger model is worth a second try.
