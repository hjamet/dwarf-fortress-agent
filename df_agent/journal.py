"""Persistent fortress chronicle, feed cursor, and self-improvement lessons log."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STATE_DIR = Path(__file__).resolve().parent.parent / "state"
JOURNAL_PATH = STATE_DIR / "fortress_journal.jsonl"
LESSONS_PATH = STATE_DIR / "lessons.json"
CURSOR_PATH = STATE_DIR / "feed_cursor.json"


def _utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _ensure_state_dir() -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)


def load_cursor(save_folder: str) -> int:
    if not CURSOR_PATH.exists():
        return -1
    data = json.loads(CURSOR_PATH.read_text(encoding="utf-8"))
    return int(data.get(save_folder, -1))


def save_cursor(save_folder: str, report_id: int) -> None:
    _ensure_state_dir()
    data: dict[str, int] = {}
    if CURSOR_PATH.exists():
        data = json.loads(CURSOR_PATH.read_text(encoding="utf-8"))
    data[save_folder] = int(report_id)
    CURSOR_PATH.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def append_journal(entry: dict[str, Any]) -> dict[str, Any]:
    _ensure_state_dir()
    record = {"timestamp": _utc_now(), **entry}
    with JOURNAL_PATH.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")
    return record


def read_journal(limit: int = 30) -> list[dict[str, Any]]:
    if not JOURNAL_PATH.exists():
        return []
    lines = [ln for ln in JOURNAL_PATH.read_text(encoding="utf-8").splitlines() if ln.strip()]
    return [json.loads(ln) for ln in lines[-limit:]]


def load_lessons() -> list[dict[str, Any]]:
    if not LESSONS_PATH.exists():
        return []
    return json.loads(LESSONS_PATH.read_text(encoding="utf-8"))


def record_lesson(
    *,
    action: str,
    symptom: str,
    root_cause: str,
    fix_applied: str,
    error_code: str = "",
    fort: str = "",
    year_tick: int | None = None,
    bridge_patch_needed: bool = False,
) -> dict[str, Any]:
    _ensure_state_dir()
    lessons = load_lessons()
    entry = {
        "id": len(lessons) + 1,
        "timestamp": _utc_now(),
        "fort": fort,
        "year_tick": year_tick,
        "action": action,
        "error_code": error_code,
        "symptom": symptom,
        "root_cause": root_cause,
        "fix_applied": fix_applied,
        "bridge_patch_needed": bridge_patch_needed,
    }
    lessons.append(entry)
    LESSONS_PATH.write_text(json.dumps(lessons, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return entry
