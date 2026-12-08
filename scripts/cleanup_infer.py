"""Run the cleanup model with MLX. Shared by notebooks 05-07 and, later, the engine/app.

    from cleanup_infer import load_model, clean_text
    model, tok = load_model("models/qwen3-0.6b-cleanup-4bit")
    text, stats = clean_text(model, tok, "um so lets meet at seven no wait eight")
"""
import re
import time

from mlx_lm import load, stream_generate

from prompts import CLEANUP_SYSTEM_PROMPT

_THINK = re.compile(r"<think>.*?</think>", flags=re.S)


def load_model(path_or_repo: str, adapter_path: str | None = None):
    return load(path_or_repo, adapter_path=adapter_path) if adapter_path else load(path_or_repo)


def build_prompt(tokenizer, raw: str) -> str:
    msgs = [{"role": "system", "content": CLEANUP_SYSTEM_PROMPT}, {"role": "user", "content": raw}]
    return tokenizer.apply_chat_template(msgs, add_generation_prompt=True, enable_thinking=False, tokenize=False)


def clean_text(model, tokenizer, raw: str, max_tokens: int = 512) -> tuple[str, dict]:
    """Greedy decoding. Returns the cleaned text and timing stats."""
    prompt = build_prompt(tokenizer, raw)
    t0 = time.perf_counter()
    first = None
    text, last = "", None
    for resp in stream_generate(model, tokenizer, prompt=prompt, max_tokens=max_tokens):
        if first is None:
            first = time.perf_counter() - t0          # time to first token (prompt processing)
        text += resp.text
        last = resp
    total = time.perf_counter() - t0
    out = _THINK.sub("", text).strip()
    stats = {
        "latency_s": total,
        "ttft_s": first or total,
        "prompt_tokens": getattr(last, "prompt_tokens", None),
        "out_tokens": getattr(last, "generation_tokens", None),
        "prompt_tps": getattr(last, "prompt_tps", None),
        "gen_tps": getattr(last, "generation_tps", None),
        "hit_max_tokens": getattr(last, "finish_reason", None) == "length",
    }
    return out, stats
