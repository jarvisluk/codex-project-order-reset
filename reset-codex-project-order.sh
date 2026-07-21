#!/bin/zsh

set -euo pipefail

readonly APP_PATH="/Applications/ChatGPT.app"
readonly APP_BUNDLE_ID="com.openai.codex"
readonly STATE_FILE="$HOME/.codex/.codex-global-state.json"
readonly QUIT_TIMEOUT_SECONDS="${CODEX_QUIT_TIMEOUT_SECONDS:-30}"
readonly JOB_LABEL="com.openai.codex.reset-project-order"
readonly SCRIPT_PATH="${0:A}"

tmp_file=""
relaunch_needed=0

fail() {
  print -u2 -- "Error: $*"
  exit 1
}

codex_is_running() {
  pgrep -x ChatGPT >/dev/null 2>&1 ||
    pgrep -f '^/Applications/ChatGPT\.app/Contents/Resources/codex .*app-server' >/dev/null 2>&1
}

notify_result() {
  local message="$1"
  osascript -e "display notification \"$message\" with title \"Codex Project Order Reset\"" >/dev/null 2>&1 || true
}

remove_worker_job() {
  trap - EXIT INT TERM
  launchctl remove "$JOB_LABEL" >/dev/null 2>&1 || true
}

worker_cleanup() {
  local status="$?"
  trap - EXIT INT TERM

  if [[ -n "$tmp_file" ]]; then
    rm -f "$tmp_file"
  fi

  if (( relaunch_needed )) && ! pgrep -x ChatGPT >/dev/null 2>&1; then
    open "$APP_PATH" >/dev/null 2>&1 || true
  fi

  if (( status != 0 )); then
    notify_result "Reset did not complete; the original state or a timestamped backup is available."
  fi

  launchctl remove "$JOB_LABEL" >/dev/null 2>&1 || true
  exit "$status"
}

run_worker() {
  local jq_bin="$1"
  local backup_file
  local timestamp

  trap worker_cleanup EXIT INT TERM

  [[ -x "$jq_bin" ]] || fail "jq is not executable at $jq_bin."
  [[ -d "$APP_PATH" ]] || fail "App not found at $APP_PATH."
  [[ -f "$STATE_FILE" ]] || fail "State file not found at $STATE_FILE."
  [[ "$QUIT_TIMEOUT_SECONDS" == <-> ]] || fail "CODEX_QUIT_TIMEOUT_SECONDS must be an integer."
  "$jq_bin" -e . "$STATE_FILE" >/dev/null || fail "State file is not valid JSON; nothing was changed."

  # Give the invoking agent enough time to receive the submission result before
  # quitting the app that hosts it.
  sleep 1

  if codex_is_running; then
    osascript -e "tell application id \"$APP_BUNDLE_ID\" to quit"
    relaunch_needed=1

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
  "$jq_bin" 'del(.["project-order"])' "$STATE_FILE" > "$tmp_file"
  "$jq_bin" -e 'has("project-order") | not' "$tmp_file" >/dev/null
  chmod 600 "$tmp_file"
  mv "$tmp_file" "$STATE_FILE"
  tmp_file=""

  open "$APP_PATH"
  relaunch_needed=0

  for ((elapsed = 0; elapsed < 60; elapsed++)); do
    pgrep -x ChatGPT >/dev/null 2>&1 && break
    sleep 0.25
  done

  if pgrep -x ChatGPT >/dev/null 2>&1; then
    notify_result "Project order cleared and Codex restarted."
  else
    relaunch_needed=1
    fail "Reset succeeded, but Codex did not restart automatically."
  fi

  print -- "Removed project-order."
  print -- "Backup: $backup_file"
  print -- "ChatGPT/Codex restarted successfully."

  remove_worker_job
}

submit_worker() {
  local jq_bin

  command -v launchctl >/dev/null 2>&1 || fail "launchctl is required."
  jq_bin="$(command -v jq)" || fail "jq is required (brew install jq)."
  [[ -x "$SCRIPT_PATH" ]] || fail "Script is not executable: $SCRIPT_PATH"

  if launchctl list "$JOB_LABEL" >/dev/null 2>&1; then
    fail "A reset worker is already running: $JOB_LABEL"
  fi

  launchctl submit -l "$JOB_LABEL" -- "$SCRIPT_PATH" --worker "$jq_bin"
  print -- "Reset worker started. ChatGPT/Codex will quit and reopen automatically."
}

if [[ "${1:-}" == "--worker" ]]; then
  [[ -n "${2:-}" ]] || fail "Missing jq path for worker mode."
  run_worker "$2"
else
  submit_worker
fi
