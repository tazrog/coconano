#!/bin/sh
# Start Ollama (if it isn't running) and the AICHAT bridge.
#   bridge/start.sh                 default model llama3.1:8b, port 8642
#   bridge/start.sh --model llama3.2:3b   (faster, less accurate)
# Ctrl-C stops the bridge (and Ollama, if this script started it).

OLLAMA="${OLLAMA:-$(command -v ollama || echo "$HOME/.local/ollama/bin/ollama")}"
HERE="$(cd "$(dirname "$0")" && pwd)"
STARTED=""

if ! curl -s -m 2 http://127.0.0.1:11434/api/version >/dev/null 2>&1; then
    echo "Starting Ollama ($OLLAMA)"
    OLLAMA_HOST=127.0.0.1:11434 "$OLLAMA" serve >"${TMPDIR:-/tmp}/aichat-ollama.log" 2>&1 &
    STARTED=$!
    until curl -s -m 2 http://127.0.0.1:11434/api/version >/dev/null 2>&1; do sleep 1; done
fi
[ -n "$STARTED" ] && trap 'kill $STARTED 2>/dev/null' EXIT INT TERM

echo "CoCo side: AICHAT uses $(ip -4 -o route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p'):8642 (or type /HOST ip:8642)"
python3 "$HERE/aichat_bridge.py" "$@"
