#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY_SCRIPT="$SCRIPT_DIR/record_preference.py"

STATE_DIR="${HOME}/.local/share/human-preference"
STATE_FILE="$STATE_DIR/.sync_state"

TASK=""
RESPONSE_A=""
RESPONSE_B=""
WINNER=""
NOTES=""
CRITERIA=""
MODEL="current_model"
LOG_PATH="${HOME}/.local/share/human-preference/preferences.jsonl"
SYNC_FLAG=0
HF_USER_REPO=0
HF_REPO_ID=""
HF_REPO_PREFIX="human-preference"
HF_REPO_TYPE="dataset"
HF_REMOTE_PATH="data/preferences.jsonl"
COMMIT_MESSAGE="chore: add model response preference event"

if [[ "${HUMAN_PREFERENCE_AUTO_SYNC:-0}" == "1" ]]; then
  SYNC_FLAG=1
fi

show_usage() {
  cat <<'USAGE'
Usage:
  log_preference_for_app.sh --task "..." --response-a "..." --response-b "..." --winner "A|B|Both are good|Both are bad|Need rerun" [options]

Options:
  --task VALUE             Task prompt/label (required)
  --response-a VALUE       Short id or snippet for Response A (required)
  --response-b VALUE       Short id or snippet for Response B (required)
  --winner VALUE           Winner: A, B, Both are good, Both are bad, Need rerun (required)
  --notes VALUE            Optional rationale
  --criteria VALUE         Optional comma-separated criteria
  --model VALUE            Model id (default: current_model)
  --log-path VALUE         Local JSONL path (default: ~/.local/share/human-preference/preferences.jsonl)
  --sync                   Enable HF sync for this run (default off)
  --no-sync                Force local-only logging for this run
  --hf-user-repo           Sync to per-user dataset <hf-username>/human-preference
  --hf-repo-id VALUE       Explicit HF repo id
  --hf-repo-prefix VALUE   Prefix for auto-resolved user repo (default: human-preference)
  --hf-repo-type VALUE     HF repo type (default: dataset)
  --hf-remote-path VALUE   HF remote file path (default: data/preferences.jsonl)
  --hf-token VALUE         HF token (or set HF_TOKEN)
  --commit-message VALUE    HF commit message
  -h, --help              Show this help

Behavior:
  - Writes local JSONL event to --log-path (default path).
  - If --sync is passed (or HUMAN_PREFERENCE_AUTO_SYNC=1), also uploads the log file to HF.
  - If sync preference is not already set and no --sync/--no-sync is given, the first run will ask once:
      "Do you want to sync preference data to Hugging Face?"
  - In non-interactive runs, first-run prompt is skipped.
USAGE
}

read_state_value() {
  local key="$1"
  if [[ -f "$STATE_FILE" ]]; then
    local line
    while IFS='=' read -r state_key state_val; do
      if [[ "$state_key" == "$key" ]]; then
        printf '%s' "$state_val"
        return 0
      fi
    done <"$STATE_FILE"
  fi
  return 1
}

set_sync_state() {
  local auto_sync="$1"
  mkdir -p "$STATE_DIR"
  {
    echo "sync_prompted=true"
    echo "auto_sync=$auto_sync"
  } >"$STATE_FILE"
}

ask_sync_preference() {
  if [[ ! -t 0 ]]; then
    return 0
  fi

  local answer
  echo "No saved sync preference found."
  read -r -p "Do you want to sync preference data to Hugging Face from now on? [y/N]: " answer
  answer="${answer,,}"
  if [[ "$answer" == "y" || "$answer" == "yes" ]]; then
    SYNC_FLAG=1
    set_sync_state true
    HF_USER_REPO=1
  else
    SYNC_FLAG=0
    set_sync_state false
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --task)
      TASK="$2"
      shift 2
      ;;
    --response-a)
      RESPONSE_A="$2"
      shift 2
      ;;
    --response-b)
      RESPONSE_B="$2"
      shift 2
      ;;
    --winner)
      WINNER="$2"
      shift 2
      ;;
    --notes)
      NOTES="$2"
      shift 2
      ;;
    --criteria)
      CRITERIA="$2"
      shift 2
      ;;
    --model)
      MODEL="$2"
      shift 2
      ;;
    --log-path)
      LOG_PATH="$2"
      shift 2
      ;;
    --sync)
      SYNC_FLAG=1
      shift 1
      ;;
    --no-sync)
      SYNC_FLAG=0
      shift 1
      ;;
    --hf-user-repo)
      HF_USER_REPO=1
      shift 1
      ;;
    --hf-repo-id)
      HF_REPO_ID="$2"
      shift 2
      ;;
    --hf-repo-prefix)
      HF_REPO_PREFIX="$2"
      shift 2
      ;;
    --hf-repo-type)
      HF_REPO_TYPE="$2"
      shift 2
      ;;
    --hf-remote-path)
      HF_REMOTE_PATH="$2"
      shift 2
      ;;
    --hf-token)
      export HF_TOKEN="$2"
      shift 2
      ;;
    --commit-message)
      COMMIT_MESSAGE="$2"
      shift 2
      ;;
    -h|--help)
      show_usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      show_usage
      exit 1
      ;;
  esac
done

if [[ -z "$TASK" || -z "$RESPONSE_A" || -z "$RESPONSE_B" || -z "$WINNER" ]]; then
  echo "Missing required arguments: --task, --response-a, --response-b, --winner" >&2
  show_usage
  exit 1
fi

if [[ "$SYNC_FLAG" -eq 0 ]]; then
  if [[ -n "$(read_state_value auto_sync)" ]]; then
    if [[ "$(read_state_value auto_sync)" == "true" ]]; then
      SYNC_FLAG=1
      HF_USER_REPO=1
    fi
  elif [[ "${HUMAN_PREFERENCE_AUTO_SYNC:-0}" != "1" ]]; then
    ask_sync_preference
  fi
fi

if [[ "$SYNC_FLAG" -eq 1 && "$HF_USER_REPO" -eq 0 && -z "$HF_REPO_ID" ]]; then
  HF_USER_REPO=1
fi

cmd=(
  python3 "$PY_SCRIPT"
  --task "$TASK"
  --response-a "$RESPONSE_A"
  --response-b "$RESPONSE_B"
  --winner "$WINNER"
  --model "$MODEL"
  --log-path "$LOG_PATH"
  --commit-message "$COMMIT_MESSAGE"
)

if [[ -n "$NOTES" ]]; then
  cmd+=(--notes "$NOTES")
fi
if [[ -n "$CRITERIA" ]]; then
  cmd+=(--criteria "$CRITERIA")
fi
if [[ "$SYNC_FLAG" -eq 1 ]]; then
  cmd+=(--sync)
fi
if [[ "$HF_USER_REPO" -eq 1 ]]; then
  cmd+=(--hf-user-repo)
fi
if [[ -n "$HF_REPO_ID" ]]; then
  cmd+=(--hf-repo-id "$HF_REPO_ID")
fi
if [[ -n "$HF_REPO_PREFIX" ]]; then
  cmd+=(--hf-repo-prefix "$HF_REPO_PREFIX")
fi
if [[ -n "$HF_REPO_TYPE" ]]; then
  cmd+=(--hf-repo-type "$HF_REPO_TYPE")
fi
if [[ -n "$HF_REMOTE_PATH" ]]; then
  cmd+=(--hf-remote-path "$HF_REMOTE_PATH")
fi

"${cmd[@]}"
