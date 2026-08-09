#!/bin/zsh

set -euo pipefail

readonly APP_PATH="/Applications/ChatGPT.app"
readonly APP_BUNDLE_ID="com.openai.codex"
readonly STATE_FILE="$HOME/.codex/.codex-global-state.json"
readonly QUIT_TIMEOUT_SECONDS="${CODEX_QUIT_TIMEOUT_SECONDS:-60}"
readonly SCRIPT_NAME="Codex Project Order Reset"
readonly LOCK_DIR="${TMPDIR:-/tmp}/com.openai.codex.reset-project-order.lock"
readonly LOG_FILE="${TMPDIR:-/tmp}/com.openai.codex.reset-project-order.log"

fail() {
  print -u2 -- "Error: $*"
  exit 1
}

submit_worker() {
  local jq_bin
  local worker_pid
  local worker_payload

  jq_bin="$(command -v jq)" || fail "jq is required (brew install jq)."
  [[ -d "$APP_PATH" ]] || fail "App not found at $APP_PATH."
  [[ -f "$STATE_FILE" ]] || fail "State file not found at $STATE_FILE."
  [[ "$QUIT_TIMEOUT_SECONDS" == <-> ]] || fail "CODEX_QUIT_TIMEOUT_SECONDS must be an integer."
  "$jq_bin" -e . "$STATE_FILE" >/dev/null || fail "State file is not valid JSON; nothing was changed."

  if ! /bin/mkdir "$LOCK_DIR" 2>/dev/null; then
    if [[ -f "$LOCK_DIR/pid" ]] &&
      worker_pid="$(<"$LOCK_DIR/pid")" &&
      [[ "$worker_pid" == <-> ]] &&
      /bin/kill -0 "$worker_pid" 2>/dev/null; then
      fail "A reset worker is already running (PID $worker_pid)."
    fi

    /bin/rm -rf "$LOCK_DIR"
    /bin/mkdir "$LOCK_DIR" || fail "Could not create the reset lock."
  fi

  worker_payload="$(/bin/cat <<'ZSH'
set -euo pipefail

jq_bin="$1"
state_file="$2"
app_path="$3"
app_bundle_id="$4"
quit_timeout_seconds="$5"
notification_title="$6"
lock_dir="$7"

tmp_file=""
relaunch_needed=0

chatgpt_is_running() {
  /bin/ps -axo args= | /usr/bin/awk \
    -v target="$app_path/Contents/MacOS/ChatGPT" \
    '$1 == target { found = 1 } END { exit !found }'
}

notify() {
  local message="$1"
  /usr/bin/osascript \
    -e "display notification \"$message\" with title \"$notification_title\"" \
    >/dev/null 2>&1 || true
}

cleanup() {
  local status="$?"
  trap - EXIT INT TERM

  if [[ -n "$tmp_file" ]]; then
    /bin/rm -f "$tmp_file"
  fi

  if (( relaunch_needed )) && ! chatgpt_is_running; then
    /usr/bin/open "$app_path" >/dev/null 2>&1 || true
  fi

  if (( status != 0 )); then
    notify "Reset did not complete; the original state or a timestamped backup is available."
  fi

  /bin/rm -rf "$lock_dir"
  exit "$status"
}

trap cleanup EXIT INT TERM

"$jq_bin" -e . "$state_file" >/dev/null

# Allow the invoking Agent call to return before closing its host application.
/bin/sleep 1

if chatgpt_is_running; then
  /usr/bin/osascript -e "tell application id \"$app_bundle_id\" to quit"
  relaunch_needed=1

  for ((elapsed = 0; elapsed < quit_timeout_seconds * 4; elapsed++)); do
    chatgpt_is_running || break
    /bin/sleep 0.25
  done

  if chatgpt_is_running; then
    print -u2 -- "ChatGPT/Codex did not fully quit within ${quit_timeout_seconds}s."
    exit 1
  fi
fi

timestamp="$(/bin/date +%Y%m%d-%H%M%S)"
backup_file="${state_file}.before-project-order-reset-${timestamp}"
tmp_file="$(/usr/bin/mktemp "${state_file}.tmp.XXXXXX")"

/bin/cp -p "$state_file" "$backup_file"
"$jq_bin" '
  del(.["project-order"])
  | if (.["electron-persisted-atom-state"] | type) == "object" then
      del(.["electron-persisted-atom-state"]["unified-sidebar-project-order-v1"])
    else
      .
    end
' "$state_file" > "$tmp_file"
"$jq_bin" -e '
  (has("project-order") | not)
  and (
    (.["electron-persisted-atom-state"] | type) != "object"
    or (.["electron-persisted-atom-state"] | has("unified-sidebar-project-order-v1") | not)
  )
' "$tmp_file" >/dev/null
/bin/chmod 600 "$tmp_file"
/bin/mv "$tmp_file" "$state_file"
tmp_file=""

/usr/bin/open "$app_path"
relaunch_needed=1

for ((elapsed = 0; elapsed < 60; elapsed++)); do
  chatgpt_is_running && break
  /bin/sleep 0.25
done

if ! chatgpt_is_running; then
  print -u2 -- "Reset succeeded, but ChatGPT/Codex did not restart automatically."
  exit 1
fi

relaunch_needed=0
notify "Persisted project orders cleared and Codex restarted."
print -- "Removed project-order and unified-sidebar-project-order-v1 when present."
print -- "Backup: $backup_file"
print -- "ChatGPT/Codex restarted successfully."
ZSH
)"

  /usr/bin/nohup /bin/zsh -c "$worker_payload" reset-project-order-worker \
    "$jq_bin" \
    "$STATE_FILE" \
    "$APP_PATH" \
    "$APP_BUNDLE_ID" \
    "$QUIT_TIMEOUT_SECONDS" \
    "$SCRIPT_NAME" \
    "$LOCK_DIR" \
    >"$LOG_FILE" 2>&1 </dev/null &!

  worker_pid="$!"
  print -r -- "$worker_pid" > "$LOCK_DIR/pid"

  print -- "Reset worker started: PID $worker_pid"
  print -- "ChatGPT/Codex will quit and reopen automatically."
  print -- "Log: $LOG_FILE"
}

submit_worker
