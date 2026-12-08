#!/usr/bin/env python3
"""Fail if the prompt shipped in the app differs by a single byte from scripts/prompts.py."""
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root / "scripts"))
sys.dont_write_bytecode = True
from prompts import CLEANUP_SYSTEM_PROMPT  # noqa: E402

shipped = (root / "engine/Sources/LocalFlowCore/Resources/cleanup_prompt.v1.txt").read_bytes()
if shipped != CLEANUP_SYSTEM_PROMPT.encode():
    sys.exit("cleanup_prompt.v1.txt differs from scripts/prompts.py")
print("prompt identical")
