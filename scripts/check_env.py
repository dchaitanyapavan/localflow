"""Check that the LocalFlow environment is ready. Run: .venv/bin/python scripts/check_env.py"""
import importlib
import os
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
results = []


def check(name, fn):
    try:
        detail = fn()
        results.append((True, name, detail or ""))
    except Exception as e:  # noqa: BLE001
        results.append((False, name, f"{type(e).__name__}: {e}"))


def version_of(mod):
    m = importlib.import_module(mod)
    return getattr(m, "__version__", "installed")


def py_version():
    if sys.version_info < (3, 10):
        raise RuntimeError(f"Python {sys.version.split()[0]} is too old")
    return sys.version.split()[0]


check("Python >= 3.10", py_version)
for mod in ["mlx", "mlx_lm", "mlx_whisper", "openai", "dotenv", "tqdm", "datasketch", "jiwer", "pandas", "matplotlib", "ipywidgets"]:
    check(f"import {mod}", lambda m=mod: version_of(m))


def gpu():
    import mlx.core as mx
    dev = mx.default_device()
    a = mx.random.normal((512, 512))
    mx.eval(a @ a)
    if "gpu" not in str(dev).lower():
        raise RuntimeError(f"default device is {dev}, expected GPU")
    return str(dev)


check("MLX runs on the Apple GPU", gpu)


def key():
    from dotenv import load_dotenv
    load_dotenv(ROOT / ".env", override=True)
    k = os.environ.get("OPENROUTER_API_KEY", "")
    if not k or "your-key" in k:
        raise RuntimeError("OPENROUTER_API_KEY missing in .env")
    return f"loaded ({len(k)} chars)"


check("OpenRouter key in .env", key)


def ffmpeg():
    path = shutil.which("ffmpeg", path=f"{Path(sys.executable).parent}{os.pathsep}{os.environ.get('PATH', '')}")
    if not path:
        raise RuntimeError("ffmpeg not found (brew install ffmpeg)")
    return path


check("ffmpeg available", ffmpeg)


def disk():
    free_gb = shutil.disk_usage(ROOT).free / 1e9
    if free_gb < 15:
        raise RuntimeError(f"only {free_gb:.0f} GB free; models + data need ~15 GB")
    return f"{free_gb:.0f} GB free"


check("Disk space", disk)

print()
for ok, name, detail in results:
    mark = "\033[32m✓\033[0m" if ok else "\033[31m✗\033[0m"
    print(f"  {mark} {name:<28} {detail}")
n_fail = sum(not ok for ok, *_ in results)
print("\nAll good." if n_fail == 0 else f"\n{n_fail} check(s) failed. Paste this output to Claude.")
sys.exit(1 if n_fail else 0)
