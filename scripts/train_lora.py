"""Thin wrapper around mlx-lm's LoRA trainer that writes machine-readable metrics to a file.

Usage: python scripts/train_lora.py <segment_config.json>

The segment config is a normal mlx-lm LoRA config plus "metrics_path". Every report from mlx-lm's
TrainingCallback is appended to that file as one JSON line:
  {"kind": "train", "iteration": 10, "train_loss": ..., "learning_rate": ..., "iterations_per_second": ..., ...}
  {"kind": "val", "iteration": 200, "val_loss": ..., "val_time": ...}
  {"kind": "done"}
Writing to a file (not stdout) avoids clashing with mlx-lm's live console UI, which redraws the terminal
from a background thread and splits printed lines. mlx-lm's own progress bar is switched off for the same reason.
Checkpoints are written by mlx-lm into adapter_path as <step>_adapters.safetensors.
"""
import json
import os
import sys
import types

import numpy as np
from mlx_lm import lora
from mlx_lm.tuner.trainer import TrainingCallback

try:  # mlx-lm >= 0.32: turn off the animated progress bar (it floods logs when not in a terminal)
    import mlx_lm.cli_ui as _ui
    _orig_progress = _ui.make_train_progress
    _ui.make_train_progress = lambda console, *a, **k: _orig_progress(console, disable=True)
except Exception:
    pass


class FileCallback(TrainingCallback):
    def __init__(self, path):
        self.path = path

    def _write(self, rec):
        with open(self.path, "a") as f:
            f.write(json.dumps(rec) + "\n")
            f.flush()
            os.fsync(f.fileno())

    def on_train_loss_report(self, info: dict):
        self._write({"kind": "train", **{k: float(v) for k, v in info.items()}})

    def on_val_loss_report(self, info: dict):
        self._write({"kind": "val", **{k: float(v) for k, v in info.items()}})


def main(config_path: str):
    cfg = dict(lora.CONFIG_DEFAULTS)
    cfg.update(json.loads(open(config_path).read()))
    metrics_path = cfg.pop("metrics_path")
    args = types.SimpleNamespace(**cfg)
    np.random.seed(args.seed)

    print("Loading pretrained model", flush=True)
    model, tokenizer = lora.load(args.model, tokenizer_config={"trust_remote_code": args.trust_remote_code})
    print("Loading datasets", flush=True)
    train_set, valid_set, _ = lora.load_dataset(args, tokenizer)
    print("Training", flush=True)
    cb = FileCallback(metrics_path)
    lora.train_model(args, model, train_set, valid_set, cb)
    cb._write({"kind": "done"})
    print("Done", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
