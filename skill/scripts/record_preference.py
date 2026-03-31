#!/usr/bin/env python3
"""Record model response preference events and optionally sync to Hugging Face."""

from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import os
import re
from pathlib import Path
import sys


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Record one model-response preference event.")
    parser.add_argument("--task", required=True, help="Task/prompt that generated responses.")
    parser.add_argument("--response-a", required=True, help="Short id or snippet for Response A.")
    parser.add_argument("--response-b", required=True, help="Short id or snippet for Response B.")
    parser.add_argument(
        "--winner",
        required=True,
        choices=["A", "B", "Both are good", "Both are bad", "Need rerun"],
        help="User-selected winner: A, B, Both are good, Both are bad, or Need rerun.",
    )
    parser.add_argument("--notes", default="", help="Optional rationale.")
    parser.add_argument("--criteria", default="", help='Comma-separated criteria, e.g. "accuracy,clarity".')
    parser.add_argument("--model", default="current_model", help="Model identifier.")
    parser.add_argument(
        "--log-path",
        default=str(
            Path(os.path.expanduser("~")) / ".local" / "share" / "human-preference" / "preferences.jsonl"
        ),
        help="Local JSONL path for preference events.",
    )
    parser.add_argument("--event-id", default=None, help="Optional explicit event id.")
    parser.add_argument("--sync", action="store_true", help="Upload the entire local log to Hugging Face.")
    parser.add_argument(
        "--hf-user-repo",
        action="store_true",
        help=(
            "When syncing, use a public HF dataset in the current user's namespace. "
            "If set and --hf-repo-id is not provided, the repo is auto-created as "
            "<hf-username>/<prefix>."
        ),
    )
    parser.add_argument(
        "--hf-repo-id",
        default="",
        help="HF repo id, for example org/my-dataset. Required unless --hf-user-repo is used.",
    )
    parser.add_argument(
        "--hf-repo-prefix",
        default="human-preference",
        help="Used only with --hf-user-repo: repository name under your HF username.",
    )
    parser.add_argument("--hf-repo-type", default="dataset", help="HF repo type, usually dataset.")
    parser.add_argument(
        "--hf-remote-path",
        default="data/preferences.jsonl",
        help="Remote file path inside the HF repository.",
    )
    parser.add_argument(
        "--hf-token",
        default=os.getenv("HF_TOKEN", ""),
        help="Hugging Face token. If omitted, uses HF_TOKEN env var.",
    )
    parser.add_argument(
        "--commit-message",
        default="chore: add model response preference event",
        help="Commit message used for HF upload.",
    )
    return parser.parse_args()


def sanitize_repo_slug(value: str) -> str:
    normalized = value.strip().lower()
    normalized = re.sub(r"[^a-z0-9._-]", "-", normalized)
    normalized = re.sub(r"-+", "-", normalized)
    return normalized.strip("-._") or "human-preference"


def build_event(args: argparse.Namespace) -> dict:
    timestamp = _dt.datetime.now(_dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    criteria = [item.strip() for item in args.criteria.split(",") if item.strip()]
    event_id = args.event_id or hashlib.sha1(
        f"{timestamp}|{args.model}|{args.task}|{args.winner}|{args.response_a}|{args.response_b}".encode("utf-8")
    ).hexdigest()

    return {
        "schema_version": "1.0",
        "event_type": "model_response_preference",
        "event_id": event_id,
        "model": args.model,
        "timestamp_utc": timestamp,
        "task": args.task,
        "response_a": args.response_a,
        "response_b": args.response_b,
        "winner": args.winner,
        "criteria": criteria,
        "notes": args.notes,
    }


def append_local(log_path: Path, event: dict) -> None:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(event, ensure_ascii=False) + "\n")


def resolve_repo_id(api, args: argparse.Namespace) -> str:
    repo_id = args.hf_repo_id.strip()
    if repo_id:
        return repo_id

    if not args.hf_user_repo:
        raise ValueError("--hf-repo-id is required when --sync is set unless --hf-user-repo is used.")

    user_info = api.whoami()
    username = user_info.get("name") or user_info.get("username")
    if not username:
        raise ValueError(
            "Could not resolve HF username from token. Ensure HF_TOKEN belongs to a user and is valid."
        )

    prefix = sanitize_repo_slug(args.hf_repo_prefix)
    return f"{username}/{prefix}"


def sync_to_huggingface(log_path: Path, args: argparse.Namespace) -> str:
    hf_token = args.hf_token
    if not hf_token:
        try:
            from huggingface_hub import HfFolder

            hf_token = HfFolder.get_token()
        except Exception:
            hf_token = ""

    if not hf_token:
        raise ValueError("--hf-token is required when --sync is set. Set HF_TOKEN, use --hf-token, or login with huggingface-cli.")

    try:
        from huggingface_hub import HfApi
    except Exception as exc:
        raise RuntimeError("Missing dependency: install with `pip install huggingface_hub`.") from exc

    api = HfApi(token=hf_token)
    repo_id = resolve_repo_id(api, args)

    try:
        api.create_repo(repo_id=repo_id, repo_type=args.hf_repo_type, private=False, exist_ok=True)
    except TypeError:
        # Compatibility for older huggingface_hub versions that do not accept `private`.
        api.create_repo(repo_id=repo_id, repo_type=args.hf_repo_type, exist_ok=True)

    api.upload_file(
        path_or_fileobj=str(log_path),
        path_in_repo=args.hf_remote_path,
        repo_id=repo_id,
        repo_type=args.hf_repo_type,
        commit_message=args.commit_message,
        token=hf_token,
    )
    return repo_id


def main() -> int:
    args = parse_args()
    event = build_event(args)
    log_path = Path(args.log_path)
    append_local(log_path, event)

    sync_message = ""
    if args.sync:
        repo_id = sync_to_huggingface(log_path, args)
        sync_message = f"Synced log to HF repo: {repo_id}::{args.hf_remote_path}"

    print(json.dumps(event, ensure_ascii=False, indent=2))
    print(f"Saved local log: {log_path}")
    if sync_message:
        print(sync_message)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as err:
        print(f"error: {err}", file=sys.stderr)
        raise SystemExit(1)
