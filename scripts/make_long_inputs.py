"""Join cached voice transcripts into 20 long dictations (200-700 words) to test splitting and joining."""
import json
import random

from engine_eval import ROOT, RUNS, load_jsonl

refs = load_jsonl(ROOT / "data/golden/golden.jsonl")
clips = [r for r in load_jsonl(ROOT / "eval/results/e2e_whisper__whisper-large-v3-turbo.jsonl").values()
         if "\n" not in refs[r["id"]]["clean"]]
rng = random.Random(0)
with open(RUNS / "long_inputs.jsonl", "x", encoding="utf-8") as f:
    for n in range(20):
        target, part = 200 + 25 * n, []
        while sum(len(c["transcript"].split()) for c in part) < target:
            part.append(rng.choice([c for c in clips if c not in part]))
        f.write(json.dumps({"id": f"long-{n:02}", "parts": [c["id"] for c in part],
                            "raw": " ".join(c["transcript"].strip() for c in part),
                            "clean": " ".join(refs[c["id"]]["clean"].strip() for c in part)}) + "\n")
