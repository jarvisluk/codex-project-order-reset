#!/bin/zsh

set -euo pipefail

readonly APP_PATH="/Applications/ChatGPT.app"
readonly APP_BUNDLE_ID="com.openai.codex"
readonly STATE_FILE="$HOME/.codex/.codex-global-state.json"
readonly QUIT_TIMEOUT_SECONDS="${CODEX_QUIT_TIMEOUT_SECONDS:-30}"
readonly LOCK_DIR="${TMPDIR:-/tmp}/com.openai.codex.reset-project-order.lock"

tmp_file=""

cleanup() {
  if [[ -n "$tmp_file" ]]; then
    rm -f "$tmp_file"
  fi
  rmdir "$LOCK_DIR" 2>/dev/null || true
}

fail() {
  print -u2 -- "Error: $*"
  exit 1
}

codex_is_running() {
  pgrep -x ChatGPT >/dev/null 2>&1 ||
    pgrep -f '^/Applications/ChatGPT\.app/Contents/Resources/codex .*app-server' >/dev/null 2>&1
}

trap cleanup EXIT INT TERM

command -v jq >/dev/null 2>&1 || fail "jq is required (brew install jq)."
[[ -d "$APP_PATH" ]] || fail "App not found at $APP_PATH."
[[ -f "$STATE_FILE" ]] || fail "State file not found at $STATE_FILE."
[[ "$QUIT_TIMEOUT_SECONDS" == <-> ]] || fail "CODEX_QUIT_TIMEOUT_SECONDS must be an integer."

mkdir "$LOCK_DIR" 2>/dev/null || fail "Another reset appears to be running: $LOCK_DIR"
jq -e . "$STATE_FILE" >/dev/null || fail "State file is not valid JSON; nothing was changed."

if codex_is_running; then
  print -- "Quitting ChatGPT/Codex..."
  osascript -e "tell application id \"$APP_BUNDLE_ID\" to quit"

  for ((elapsed = 0; elapsed < QUIT_TIMEOUT_SECONDS * 4; elapsed++)); do
    codex_is_running || break
    sleep 0.25
  done

  codex_is_running && fail "Codex did not fully quit within ${QUIT_TIMEOUT_SECONDS}s; nothing was changed."
fi

timestamp="$(date +%Y%m%d-%H%M%S)"
backup_file="${STATE_FILE}.before-project-order-reset-${timestamp}"
tmp_file="$(mktemp "${STATE_FILE}.tmp.XXXXXX")"

cp -p "$STATE_FILE" "$backup_file"
jq 'del(.["project-order"])' "$STATE_FILE" > "$tmp_file"
jq -e 'has("project-order") | not' "$tmp_file" >/dev/null
chmod 600 "$tmp_file"
mv "$tmp_file" "$STATE_FILE"
tmp_file=""

print -- "Removed project-order."
print -- "Backup: $backup_file"
print -- "Starting ChatGPT/Codex..."
open "$APP_PATH"

for ((elapsed = 0; elapsed < 60; elapsed++)); do
  pgrep -x ChatGPT >/dev/null 2>&1 && break
  sleep 0.25
done

if pgrep -x ChatGPT >/dev/null 2>&1; then
  print -- "Done: ChatGPT/Codex restarted successfully."
else
  print -u2 -- "Reset succeeded, but the app did not start automatically. Open it manually."
fi
