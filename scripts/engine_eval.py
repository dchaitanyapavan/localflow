"""Score Swift engine runs (eval/results/swift/*.jsonl). Used by notebook 10."""
import json
import statistics as st
from pathlib import Path

from metrics import cer
from task_metrics import task_scores

ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/results/swift"


def load_jsonl(path) -> dict:
    """JSONL file → {id: row}, in file order."""
    return {r["id"]: r for r in map(json.loads, open(path, encoding="utf-8"))}


def is_runaway(output: str, raw: str) -> bool:
    """Far longer than the input: the same length rule as the app's guardrail."""
    return len(output) > 1.6 * len(raw) + 20


def summarise(outputs: dict, refs: dict, raws: dict, baseline: dict | None = None) -> dict:
    """outputs, refs and raws map id → text. `baseline` (id → text) adds an identical-output rate."""
    ids = list(outputs)
    cers = {i: cer(refs[i]["clean"], outputs[i]) for i in ids}
    tasks = [task_scores(raws[i], refs[i]["clean"], outputs[i], refs[i].get("category", "")) for i in ids]
    leaked = [t["leaked"] for t in tasks if t["leaked"] is not None]
    normal = [i for i in ids if not is_runaway(outputs[i], raws[i])]
    row = {"n": len(ids), "cer": 100 * st.mean(cers.values()), "runaways": len(ids) - len(normal),
           "cer_no_runaways": 100 * st.mean(cers[i] for i in normal),
           "leaked": 100 * st.mean(leaked) if leaked else None}
    if baseline:
        both = [i for i in ids if i in baseline]
        row["identical"] = 100 * st.mean(outputs[i] == baseline[i] for i in both)
    return row


def latency(rows: dict) -> dict:
    t = sorted(r["latency_s"] for r in rows.values())
    return {"median_s": st.median(t), "p95_s": t[int(0.95 * len(t))]}
