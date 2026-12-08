"""Shared metrics and small helpers used by the eval notebooks."""
import re
import string

import jiwer

_PUNCT = re.compile(rf"[{re.escape(string.punctuation.replace(chr(39), ''))}]")


def normalise_words(text: str) -> str:
    """Lowercase, drop punctuation (keep apostrophes), collapse spaces. For word-level comparisons."""
    text = text.lower().replace("-", " ")
    text = _PUNCT.sub(" ", text)
    return " ".join(w.strip("'") for w in text.split() if w.strip("'"))   # quotes like 'Will,' → will


def exact_match(ref: str, hyp: str) -> bool:
    return ref.strip() == hyp.strip()


def wer(ref: str, hyp: str) -> float:
    """Word error rate on normalised words (ignores case and punctuation)."""
    r, h = normalise_words(ref), normalise_words(hyp)
    if not r:
        return 0.0 if not h else 1.0
    return jiwer.wer(r, h if h else "<empty>")


def cer(ref: str, hyp: str) -> float:
    """Character error rate on the exact strings (case, punctuation and symbols all count)."""
    if not ref:
        return 0.0 if not hyp else 1.0
    return jiwer.cer(ref.strip(), hyp.strip() if hyp.strip() else " ")


def score(ref: str, hyp: str) -> dict:
    return {"exact": exact_match(ref, hyp), "wer": wer(ref, hyp), "cer": cer(ref, hyp)}


def reset_peak_memory():
    import mlx.core as mx
    for fn in ("reset_peak_memory",):
        if hasattr(mx, fn):
            return getattr(mx, fn)()
        if hasattr(mx, "metal") and hasattr(mx.metal, fn):
            return getattr(mx.metal, fn)()


def peak_memory_gb() -> float:
    import mlx.core as mx
    if hasattr(mx, "get_peak_memory"):
        return mx.get_peak_memory() / 1e9
    return mx.metal.get_peak_memory() / 1e9
