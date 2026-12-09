#!/usr/bin/env python3
"""Give the app the models from this project folder, so a developer doesn't have to download them.

    python3 tools/install_models.py [--whisper]

Copies the files listed in models.json. On APFS the copies share their disk space with the originals.
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDERS = {"nemotron-560ms": ROOT / "models/asr/nemotron-560ms", "cleanup-8bit": ROOT / "models/qwen3-0.6b-cleanup-8bit",
           "whisper-turbo": ROOT / "models/asr/whisper-turbo", "whisper-turbo-tokenizer": ROOT / "models/asr/whisper-turbo-tokenizer"}
TARGET = Path.home() / "Library/Application Support/LocalFlow/Models"

for model in json.loads((ROOT / "engine/Sources/LocalFlowCore/Resources/models.json").read_text()):
    if model["name"].startswith("whisper") and "--whisper" not in sys.argv:
        continue
    for file in model["files"]:
        target = TARGET / model["name"] / file["path"]
        if not (target.exists() and target.stat().st_size == file["size"]):
            target.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(["cp", "-c", FOLDERS[model["name"]] / file["path"], target], check=True)
    print(f"{model['name']}: {len(model['files'])} files in {TARGET / model['name']}")
