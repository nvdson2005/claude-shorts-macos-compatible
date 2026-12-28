#!/usr/bin/env bash
# Setup dependencies for claude-shorts
# Usage: bash setup.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== claude-shorts dependency setup ==="
echo ""

# --- Python Virtual Environment ---

# mediapipe releases that still ship the face detection API used by the
# scripts only have wheels up to Python 3.12.
VERSION_CHECK='import sys; sys.exit(not (3, 10) <= sys.version_info[:2] <= (3, 12))'
# Creating a venv also needs these modules (pip cannot run without pyexpat)
CREATE_CHECK="import venv, ensurepip, pyexpat; $VERSION_CHECK"

create_venv() {
    local target="$1" py
    for py in python3.12 python3.11 python3.10 python3; do
        if command -v "$py" &>/dev/null && "$py" -c "$CREATE_CHECK" 2>/dev/null; then
            echo "[Python] Creating venv at $target with $("$py" --version)..."
            "$py" -m venv "$target"
            return
        fi
    done
    if command -v uv &>/dev/null; then
        echo "[Python] No usable Python 3.10-3.12 found, using uv to provide Python 3.12..."
        uv venv --managed-python --python 3.12 --seed "$target"
        return
    fi
    echo "[Python] ERROR: a working Python 3.10, 3.11 or 3.12 is required" >&2
    echo "         Install Python 3.12 or uv (https://docs.astral.sh/uv/), then rerun setup.sh" >&2
    return 1
}

# Prefer the shared venv (from claude-video) if it exists
if [ -d "$HOME/.video-skill" ]; then
    VENV="$HOME/.video-skill"
    echo "[Python] Found shared venv at ~/.video-skill"
else
    VENV="$HOME/.shorts-skill"
    if [ -d "$VENV" ]; then
        echo "[Python] Found venv at ~/.shorts-skill"
    else
        create_venv "$VENV"
    fi
fi

if ! "$VENV/bin/python3" -c "$VERSION_CHECK" 2>/dev/null || ! "$VENV/bin/python3" -m pip --version &>/dev/null; then
    echo "[Python] ERROR: $VENV is incomplete or does not use Python 3.10-3.12" >&2
    echo "         Move or remove that directory, then rerun setup.sh" >&2
    exit 1
fi

# PyTorch is only used to detect CUDA; transcription runs on CPU without it
if command -v nvidia-smi &>/dev/null && ! "$VENV/bin/python3" -c "import torch" 2>/dev/null; then
    echo "[Python] NVIDIA GPU detected — installing PyTorch with CUDA..."
    "$VENV/bin/python3" -m pip install --quiet torch torchvision torchaudio \
        --index-url https://download.pytorch.org/whl/cu128
fi

echo "[Python] Installing dependencies from requirements.txt..."
"$VENV/bin/python3" -m pip install --quiet -r "$SCRIPT_DIR/requirements.txt"

echo "[Python] Venv ready: $VENV"
echo ""

# --- Node.js / Remotion ---

echo "[Node] Setting up Remotion project..."

if [ ! -f "$SCRIPT_DIR/remotion/package.json" ]; then
    echo "[Node] ERROR: remotion/package.json not found"
    echo "       Run this script from the claude-shorts project root"
    exit 1
fi

cd "$SCRIPT_DIR/remotion"

if [ -d "node_modules" ]; then
    echo "[Node] node_modules exists — running npm install to check for updates..."
else
    echo "[Node] Installing Remotion dependencies..."
fi

npm install --silent 2>&1 | tail -1 || npm install

echo "[Node] Remotion ready"
echo ""

# --- System Dependencies ---

MISSING=()

if ! command -v ffmpeg &>/dev/null; then
    MISSING+=("ffmpeg")
fi

if ! command -v jq &>/dev/null; then
    MISSING+=("jq")
fi

if [ ${#MISSING[@]} -gt 0 ]; then
    echo "[System] Missing packages: ${MISSING[*]}"
    if [ "$(uname -s)" = "Darwin" ]; then
        echo "[System] Install with: brew install ${MISSING[*]}"
    else
        echo "[System] Install with: sudo apt install ${MISSING[*]}"
    fi
else
    echo "[System] All system dependencies present (ffmpeg, jq)"
fi

echo ""
echo "=== Setup complete ==="
echo ""
echo "Python venv: $VENV"
echo "Remotion:    $SCRIPT_DIR/remotion/"
echo ""
echo "To use: invoke /shorts in Claude Code"
