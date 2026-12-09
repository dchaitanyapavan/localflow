# LocalFlow, the longer story

The [README](../README.md) says what LocalFlow does and how well. These pages say how it was made, what was measured, and
what went wrong along the way. Each one links to the notebooks and source files it describes.

**The model**

| Page | Answers |
|---|---|
| [Data](data.md) | Where the training data came from, what it covers, and how it was cleaned and split |
| [Training](training.md) | Why Qwen3-0.6B, the LoRA and QLoRA runs on a 16 GB laptop, and where training stopped helping |
| [Quantisation](quantisation.md) | 16-bit, 8-bit or 4-bit: what each costs in size, speed and quality, and why 8-bit ships |
| [Evaluation](evaluation.md) | How quality and speed were measured, what the numbers mean, and how far to trust them |

**The app**

| Page | Answers |
|---|---|
| [Engine](engine.md) | The Swift package: streaming speech, the faster decoder, guardrails, and checks against Python |
| [App](app.md) | How the menu-bar app records, shows live text, pastes, and stays out of password fields |
| [Troubleshooting](troubleshooting.md) | What to do when the shortcut, paste or model download doesn't work |

**Looking back**

| Page | Answers |
|---|---|
| [Lessons](lessons.md) | What surprised me, what broke, and what I'd do differently |
| [Build plan](build-plan.md) | The original plan, every decision, and the day-by-day log of the build |

The training data itself is not published; [Data](data.md) describes how it was made.
