#!/usr/bin/env python3
"""Pretend to be Hugging Face on this Mac, to test the app's setup before the model is published.

    python3 tools/serve_models.py [--mbps 400]
    defaults write io.github.dchaitanyapavan.localflow modelServer http://127.0.0.1:8765

Serves only the files listed in models.json, only to this Mac, and supports resuming.
"""
import argparse
import json
import re
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDERS = {"nemotron-560ms": ROOT / "models/asr/nemotron-560ms", "cleanup-8bit": ROOT / "models/qwen3-0.6b-cleanup-8bit",
           "whisper-turbo": ROOT / "models/asr/whisper-turbo", "whisper-turbo-tokenizer": ROOT / "models/asr/whisper-turbo-tokenizer"}
FILES = {f"/{m['repo']}/resolve/{m['commit']}/{f['remote']}": FOLDERS[m["name"]] / f["path"]
         for m in json.loads((ROOT / "engine/Sources/LocalFlowCore/Resources/models.json").read_text()) for f in m["files"]}

args = argparse.ArgumentParser()
args.add_argument("--port", type=int, default=8765)
args.add_argument("--mbps", type=float, default=0, help="limit the speed, in megabits per second")
args = args.parse_args()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = FILES.get(self.path)
        if not path:
            return self.send_error(404)
        size, match = path.stat().st_size, re.match(r"bytes=(\d+)-$", self.headers.get("Range", ""))
        start = int(match[1]) if match else 0
        if start and start >= size:
            return self.send_error(416)
        self.send_response(206 if match else 200)
        self.send_header("Content-Length", str(size - start))
        if match:
            self.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
        self.end_headers()
        with open(path, "rb") as f:
            f.seek(start)
            while block := f.read(1 << 18):
                self.wfile.write(block)
                if args.mbps:
                    time.sleep(len(block) * 8 / args.mbps / 1e6)


print(f"{len(FILES)} files on http://127.0.0.1:{args.port}")
ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()
