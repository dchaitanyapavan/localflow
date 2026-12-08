"""Project-wide settings shared by all notebooks. Change the base model here only."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

BASE_MODEL = "Qwen/Qwen3-0.6B"        # Apache 2.0, standard transformer: fast LoRA training in MLX
MODEL_SLUG = "qwen3-0.6b"             # used in file and run names

# Qwen3.5-0.8B was tried first (7 Dec 2026) but trains at ~0.08 steps/s in mlx-lm 0.32: its DeltaNet layers
# only have a fast kernel for inference, training falls back to a per-token loop. Kept as an untuned reference.
REFERENCE_MODELS = ["Qwen/Qwen3.5-0.8B"]

DATA_PROCESSED = ROOT / "data" / "processed"
DATA_GOLDEN = ROOT / "data" / "golden"
RUNS_DIR = ROOT / "runs"              # one folder per training run: config, logs, metrics, checkpoints
MODELS_DIR = ROOT / "models"          # fused and quantised models (gitignored)
RESULTS_DIR = ROOT / "eval" / "results"
REPORTS_DIR = ROOT / "reports"        # evidence for the README: summaries + figures (committed to git)
FIG_DIR = REPORTS_DIR / "figures"

for _d in (RUNS_DIR, MODELS_DIR, RESULTS_DIR, FIG_DIR):
    _d.mkdir(parents=True, exist_ok=True)
