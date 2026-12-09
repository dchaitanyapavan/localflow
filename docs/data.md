# The training data

This page answers: where did the 9,279 training examples come from, what is in them, and what did I do to them before training? The data is synthetic. A larger open-weight model wrote messy dictations and their clean versions, I filtered the result, and I held out a hard test set the model never saw. The datasets and the generation code are not published. Everything else about how they were made is here.

## The idea

LocalFlow's cleanup model takes a raw speech transcript ("um so lets meet at seven no wait eight") and returns what the speaker meant ("Let's meet at eight."). To teach a small model that, I needed thousands of pairs of messy text and clean text. Nobody has a free set of those, so I made one.

One rule shaped the choice of teacher: the training data must come from an open-weight model with a permissive licence. I did not use outputs from Claude, GPT or Gemini as training data, because their terms forbid training other models on them. Claude is used only to judge and compete in the evaluation, never to make or pick training data.

## The teacher

The teacher was **DeepSeek V4 Pro**, called through OpenRouter with reasoning switched off. The whole project spent a little over $2 on it.

| Run | Pairs | Cost |
|---|---|---|
| Training pool | 10,183 | $1.84 (36 minutes, 0 failed batches) |
| Hard test set, run 1 | 800 | $0.18 |
| Hard test set, run 2 | 800 | $0.19 |
| All data generation, including trial runs | | **$2.22** |

## Thirteen kinds of mess, twelve subjects

Every pair is tagged with a kind of mess (what the speaker did) and a subject (what they talked about). Crossing the two gives variety.

| Kind of mess | Training pairs |
|---|---|
| self_correction | 1,290 |
| fillers | 954 |
| numbers_dates | 913 |
| technical | 890 |
| symbols_math | 781 |
| lists | 716 |
| false_starts | 697 |
| already_clean | 657 |
| emails_urls_names | 545 |
| code_dictation | 472 |
| spoken_commands | 469 |
| no_punctuation | 462 |
| mixed | 433 |

`already_clean` is there so the model learns to leave good text alone. `spoken_commands` teaches that "write an email to Sam saying…" is text to type, not an instruction to follow.

The twelve subjects are computer science, everyday life, mathematics, business and finance, English language, work and office, physics, biology and medicine, chemistry, arts, media and sport, education and study, and history and society. Computer science is the largest by far: 3,608 of the 9,279 training pairs, about 39%.

![Training pairs by kind of mess and by subject](../reports/figures/data_mix.png)

## Prompt versions

I tested the teacher prompt on a 24-sample run first. The version used for the full run was v3. Its main rules:

- Keep hedges ("I think", "kind of") when they carry meaning.
- No markdown in the output.
- A consistent number style.
- In symbols and maths, keep the prose around the formula.
- Rules for brackets.

I also added two categories (`symbols_math`, `code_dictation`) and the twelve subjects after the first plan, to get more variety. The training run used batches of 10 pairs per request and routed to the cheapest OpenRouter provider. The hard test set used batches of 20.

## Filtering

After generation I audited the pool. About 1.5% of pairs were over-deleted: the clean text had been cut down to just a formula or a command. I added a rule for that, and several others. Each rule removes pairs that would teach the model something wrong.

| Rule | Pairs removed |
|---|---|
| Clean text drops too much (under 35% of the raw words) | 153 |
| JSON or markdown left over | 22 |
| Unchanged, but should have changed | 13 |
| Raw text has line breaks or bullets | 10 |
| Clean text adds content | 2 |
| `already_clean` pair was changed | 2 |
| Empty, or over 200 words | 0 |

That leaves 9,981 from 10,183.

## Dedupe and leakage

- **Exact duplicates:** same raw text after lower-casing and stripping punctuation.
- **Near duplicates:** MinHash with locality-sensitive hashing (a fast way to find almost-identical texts) on three-word sequences, flagging pairs with Jaccard similarity of 0.8 or more. This catches "same sentence, one word changed".
- **Leakage:** anything in the training pool that was a near-duplicate of a test example would be removed.

Dedupe took the pool from 9,981 to 9,979. The leakage check found nothing to remove.

## The split

| Set | Size | Used for |
|---|---|---|
| Train | 9,279 | Training |
| Validation | 500 | Loss during training, choosing the checkpoint |
| Golden test | 1,000 | Final evaluation only, never trained on |

The golden set is 800 hard and 200 normal examples. The hard 800 come from a separate generation: two runs of 800 were pooled to 1,600, 1,497 passed the filters, and I picked 800 by each category's share, going round the subjects in turn. The normal 200 were held back from the training pool, spread across categories.

Token lengths: the average training example is 222 tokens, 99% are under 349, and the longest is 491. I set the training sequence length to 384.

![Token length of the training examples](../reports/figures/token_lengths.png)

## Format

Each example is a chat: the cleanup instruction as the system message, the raw transcript as the user turn, the clean text as the reply. The instruction is the same in training, evaluation and the app, so the model sees at inference exactly what it saw in training. Notebook [03](../notebooks/03_data_processing.ipynb) has the filtering, dedupe and split code and counts.

## What I'd do differently

- **The test answers come from the same teacher.** A model trained on DeepSeek's style looks better when scored against DeepSeek's answers. The numbers in the README carry that bias.
- **Real speech is missing.** The messy text is written by a model, not transcribed from people. The speech-model errors seen in the voice test (a lost first word, "no wait" heard as "no weight") are not in the training data.
- **More data for the weak categories.** Code dictation, lists and symbols are where the model is weakest. More examples there is the obvious next step.
