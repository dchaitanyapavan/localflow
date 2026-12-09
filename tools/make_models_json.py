#!/usr/bin/env python3
"""Write engine/Sources/LocalFlowCore/Resources/models.json: what the app downloads, with sizes and checksums.

    python3 tools/make_models_json.py [--cleanup-repo OWNER/NAME --cleanup-commit SHA]

The cleanup model isn't published yet, so its repo is a placeholder until then (tools/serve_models.py serves it locally).
"""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLEANUP = ROOT / "models/qwen3-0.6b-cleanup-8bit"
FILES = ["chat_template.jinja", "config.json", "generation_config.json", "model.safetensors", "model.safetensors.index.json",
         "tokenizer.json", "tokenizer_config.json"]

args = argparse.ArgumentParser()
args.add_argument("--cleanup-repo", default="UNPUBLISHED/localflow-cleanup-8bit")
args.add_argument("--cleanup-commit", default="main")
args = args.parse_args()


def entry(name: str) -> dict:
    path = CLEANUP / name
    with open(path, "rb") as f:
        return {"remote": name, "path": name, "size": path.stat().st_size, "sha256": hashlib.file_digest(f, "sha256").hexdigest()}


# Nemotron and the cleanup model are the default download; the two Whisper folders only if chosen in Settings.
speech = [json.loads((ROOT / f"models/asr/{name}/manifest.json").read_text()) for name in ("nemotron-560ms", "whisper-turbo", "whisper-turbo-tokenizer")]
models = [speech[0], {"name": "cleanup-8bit", "repo": args.cleanup_repo, "commit": args.cleanup_commit, "files": [entry(f) for f in FILES]}, *speech[1:]]
(ROOT / "engine/Sources/LocalFlowCore/Resources/models.json").write_text(json.dumps(models, indent=1) + "\n")
print(", ".join(f"{m['name']}: {len(m['files'])} files, {sum(f['size'] for f in m['files']) / 1e6:.0f} MB" for m in models))
