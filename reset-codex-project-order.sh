#!/bin/zsh

set -euo pipefail

readonly APP_PATH="/Applications/ChatGPT.app"
readonly APP_BUNDLE_ID="com.openai.codex"
readonly STATE_FILE="$HOME/.codex/.codex-global-state.json"
readonly QUIT_TIMEOUT_SECONDS="${CODEX_QUIT_TIMEOUT_SECONDS:-60}"
readonly SCRIPT_NAME="Codex Project Order Reset"

fail() {
  print -u2 -- "Error: $*"
  exit 1
}

submit_worker() {
  local jq_bin
  local job_label
  local worker_payload

  command -v launchctl >/dev/null 2>&1 || fail "launchctl is required."
  jq_bin="$(command -v jq)" || fail "jq is required (brew install jq)."
  [[ -d "$APP_PATH" ]] || fail "App not found at $APP_PATH."
  [[ -f "$STATE_FILE" ]] || fail "State file not found at $STATE_FILE."
  [[ "$QUIT_TIMEOUT_SECONDS" == <-> ]] || fail "CODEX_QUIT_TIMEOUT_SECONDS must be an integer."
  "$jq_bin" -e . "$STATE_FILE" >/dev/null || fail "State file is not valid JSON; nothing was changed."

  job_label="com.openai.codex.reset-project-order.once.$(date +%s).$$"

  worker_payload="$(/bin/cat <<'ZSH'
set -euo pipefail

label="$1"
jq_bin="$2"
state_file="$3"
app_path="$4"
app_bundle_id="$5"
quit_timeout_seconds="$6"
notification_title="$7"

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

  # Removing the submitted job normally terminates this worker immediately.
  # Exiting zero is the fallback if launchctl cannot find the job.
  /bin/launchctl bootout "gui/$(/usr/bin/id -u)/$label" >/dev/null 2>&1 ||
    /bin/launchctl remove "$label" >/dev/null 2>&1 || true
  exit 0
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
"$jq_bin" 'del(.["project-order"])' "$state_file" > "$tmp_file"
"$jq_bin" -e 'has("project-order") | not' "$tmp_file" >/dev/null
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
notify "Project order cleared and Codex restarted."
print -- "Removed project-order."
print -- "Backup: $backup_file"
print -- "ChatGPT/Codex restarted successfully."
ZSH
)"

  launchctl submit -l "$job_label" -- \
    /bin/zsh -c "$worker_payload" reset-project-order-worker \
    "$job_label" \
    "$jq_bin" \
    "$STATE_FILE" \
    "$APP_PATH" \
    "$APP_BUNDLE_ID" \
    "$QUIT_TIMEOUT_SECONDS" \
    "$SCRIPT_NAME"

  print -- "Reset worker started: $job_label"
  print -- "ChatGPT/Codex will quit and reopen automatically."
}

submit_worker
