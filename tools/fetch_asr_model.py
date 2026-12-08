#!/usr/bin/env python3
"""Download a Core ML speech model from Hugging Face into models/asr/ and record its file hashes.

    python3 tools/fetch_asr_model.py nemotron-560ms
    python3 tools/fetch_asr_model.py nemotron-1120ms
    python3 tools/fetch_asr_model.py whisper-turbo            (benchmark comparison only)
    python3 tools/fetch_asr_model.py whisper-turbo-tokenizer

Standard library only. The repo commit is resolved once and written to manifest.json, so the app can later
download exactly the same bytes and verify them. Re-running resumes: files with a matching size are kept.
"""
import hashlib
import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEMOTRON = "FluidInference/nemotron-speech-streaming-en-0.6b-coreml"


def nemotron(ms: int) -> dict:
    tier = f"nemotron_coreml_{ms}ms"
    return {
        "repo": NEMOTRON,
        # remote prefix -> local prefix. The v2 encoder replaces the one inside the tier folder.
        "paths": {
            f"{tier}/metadata.json": "metadata.json",
            f"{tier}/tokenizer.json": "tokenizer.json",
            f"{tier}/decoder.mlmodelc/": "decoder.mlmodelc/",
            f"{tier}/joint.mlmodelc/": "joint.mlmodelc/",
            f"{tier}/decoder_joint.mlmodelc/": "decoder_joint.mlmodelc/",
            f"encoder-v2/{ms}ms/encoder_int8_v2.mlmodelc/": "encoder/encoder_int8_v2.mlmodelc/",
        },
    }


WHISPER = "openai_whisper-large-v3-v20240930_626MB"
MODELS = {
    "nemotron-560ms": nemotron(560),
    "nemotron-1120ms": nemotron(1120),
    # "folder" lists only that part of a very large repo.
    "whisper-turbo": {"repo": "argmaxinc/whisperkit-coreml", "folder": WHISPER, "paths": {f"{WHISPER}/": ""}},
    # WhisperKit looks for the tokenizer in models/openai/whisper-large-v3 inside its tokenizer folder.
    "whisper-turbo-tokenizer": {"repo": "openai/whisper-large-v3", "paths": {
        f: f"models/openai/whisper-large-v3/{f}" for f in ("config.json", "tokenizer.json", "tokenizer_config.json")}},
}


def get_json(url: str):
    with urllib.request.urlopen(url, timeout=60) as r:
        return json.load(r)


def fetch(url: str, dest: Path, size: int) -> str:
    if not (dest.exists() and dest.stat().st_size == size):
        dest.parent.mkdir(parents=True, exist_ok=True)
        part = dest.with_name(dest.name + ".partial")
        with urllib.request.urlopen(url, timeout=120) as r, open(part, "wb") as f:
            while block := r.read(1 << 20):
                f.write(block)
        if part.stat().st_size != size:
            raise SystemExit(f"{dest.name}: got {part.stat().st_size} bytes, expected {size}")
        part.rename(dest)
    h = hashlib.sha256()
    with open(dest, "rb") as f:
        while block := f.read(1 << 20):
            h.update(block)
    return h.hexdigest()


def main(name: str) -> None:
    spec, out = MODELS[name], ROOT / "models" / "asr" / name
    commit = get_json(f"https://huggingface.co/api/models/{spec['repo']}")["sha"]
    tree = get_json(f"https://huggingface.co/api/models/{spec['repo']}/tree/{commit}/{spec.get('folder', '')}?recursive=true")
    jobs = []
    for item in tree:
        if item["type"] != "file":
            continue
        for remote, local in spec["paths"].items():
            if item["path"] == remote or (remote.endswith("/") and item["path"].startswith(remote)):
                jobs.append((item, local + item["path"][len(remote):]))
    if not jobs:
        raise SystemExit("no files matched; has the repo layout changed?")

    def run(job):
        item, local = job
        url = f"https://huggingface.co/{spec['repo']}/resolve/{commit}/{item['path']}"
        digest = fetch(url, out / local, item["size"])
        # Large files carry their SHA-256 in the listing: check it.
        expected = (item.get("lfs") or {}).get("oid")
        if expected and expected != digest:
            raise SystemExit(f"checksum mismatch: {local}")
        return {"remote": item["path"], "path": local, "size": item["size"], "sha256": digest}

    with ThreadPoolExecutor(4) as pool:
        files = sorted(pool.map(run, jobs), key=lambda f: f["path"])
    manifest = {"name": name, "repo": spec["repo"], "commit": commit, "files": files}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1) + "\n")
    print(f"{name}: {len(files)} files, {sum(f['size'] for f in files) / 1e6:.0f} MB, commit {commit[:10]}")


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in MODELS:
        raise SystemExit(f"usage: fetch_asr_model.py {{{'|'.join(MODELS)}}}")
    main(sys.argv[1])
