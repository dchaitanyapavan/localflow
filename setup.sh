#!/usr/bin/env bash
# =============================================================================
# LocalFlow one-shot setup (macOS, Apple Silicon)
#
#   cd ~/Documents/Claude/Projects/localflow
#   bash setup.sh
#
# What it does:
#   1. Checks you're on a native Apple Silicon terminal (not Rosetta)
#   2. Installs uv (a fast Python + package manager) if missing
#   3. Installs Python 3.12 and rebuilds .venv with it
#      (MLX and friends don't reliably support Python 3.15 yet)
#   4. Installs everything in requirements.txt
#   5. Makes sure ffmpeg exists (Whisper uses it to read audio)
#   6. Registers the "localflow" Jupyter kernel
#   7. Runs scripts/check_env.py and prints a pass/fail summary
# Safe to re-run.
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

PY_VERSION="3.12"

step() { printf "\n\033[1;34m==> %s\033[0m\n" "$1"; }
ok()   { printf "  \033[32m✓\033[0m %s\n" "$1"; }
warn() { printf "  \033[33m!\033[0m %s\n" "$1"; }
fail() { printf "  \033[31m✗\033[0m %s\n" "$1"; exit 1; }

step "1/7 Checking machine"
[[ "$(uname -s)" == "Darwin" ]] || fail "This script is for macOS."
[[ "$(uname -m)" == "arm64" ]] || fail "Terminal is not native arm64 (Rosetta?). Open a normal Terminal and re-run."
if [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == "1" ]]; then
  fail "Terminal is running under Rosetta. Untick 'Open using Rosetta' for Terminal and re-run."
fi
ok "Apple Silicon, native arm64 ($(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo Mac))"

step "2/7 uv (Python + package manager)"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
if ! command -v uv >/dev/null 2>&1; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi
command -v uv >/dev/null 2>&1 || fail "uv install failed."
ok "$(uv --version)"

step "3/7 Python $PY_VERSION and a fresh .venv"
uv python install "$PY_VERSION"
if [[ -d .venv ]]; then
  rm -rf .venv
  warn "Removed the old .venv"
fi
uv venv --python "$PY_VERSION" .venv
ok "$(.venv/bin/python --version)"

step "4/7 Installing packages (a few minutes the first time)"
uv pip install --python .venv/bin/python -r requirements.txt
ok "requirements.txt installed"

step "5/7 ffmpeg (Whisper uses it to decode audio)"
if command -v ffmpeg >/dev/null 2>&1; then
  ok "Found system ffmpeg at $(command -v ffmpeg)"
else
  if uv pip install --python .venv/bin/python imageio-ffmpeg >/dev/null 2>&1; then
    FF="$(.venv/bin/python -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')"
    ln -sf "$FF" .venv/bin/ffmpeg
    ok "Linked a bundled ffmpeg into .venv/bin/ffmpeg"
  else
    warn "Couldn't get ffmpeg automatically. Install it with: brew install ffmpeg"
  fi
fi

step "6/7 Jupyter kernel"
.venv/bin/python -m ipykernel install --user --name localflow --display-name "localflow (Python $PY_VERSION)" >/dev/null
ok "Kernel 'localflow (Python $PY_VERSION)' registered"

step "7/7 Environment check"
.venv/bin/python scripts/check_env.py

cat <<'EOF'

Next:
  source .venv/bin/activate
  jupyter lab
Then open notebooks/01_data_generation.ipynb and pick the "localflow (Python 3.12)" kernel.
EOF
