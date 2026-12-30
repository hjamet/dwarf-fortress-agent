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
CHRONICLE_PATH = STATE_DIR / "chronicle_state.json"


def _utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _ensure_state_dir() -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)


def fortress_key(status_data: dict[str, Any]) -> str:
    """Stable fortress identifier immune to DF seasonal autosave folder rotation (autosave 1/2/3)."""
    site = (status_data.get("site_name_en") or status_data.get("site_name") or "").strip()
    ent = (status_data.get("fort_entity_name_en") or status_data.get("fort_entity_name") or "").strip()
    if site:
        return f"{site}::{ent}" if ent else site
    return str(status_data.get("save_folder") or "default")


def load_cursor(fort_key: str) -> int:
    if not CURSOR_PATH.exists():
        return -1
    data = json.loads(CURSOR_PATH.read_text(encoding="utf-8"))
    return int(data.get(fort_key, -1))


def save_cursor(fort_key: str, report_id: int) -> None:
    _ensure_state_dir()
    data: dict[str, int] = {}
    if CURSOR_PATH.exists():
        data = json.loads(CURSOR_PATH.read_text(encoding="utf-8"))
    data[fort_key] = int(report_id)
    CURSOR_PATH.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def load_chronicle_ym(fort_key: str) -> tuple[int, int] | None:
    if not CHRONICLE_PATH.exists():
        return None
    data = json.loads(CHRONICLE_PATH.read_text(encoding="utf-8"))
    rec = data.get(fort_key)
    if not isinstance(rec, dict) or "year" not in rec or "month" not in rec:
        return None
    return (int(rec["year"]), int(rec["month"]))


def save_chronicle_ym(fort_key: str, year: int, month: int) -> dict[str, Any]:
    _ensure_state_dir()
    data: dict[str, Any] = {}
    if CHRONICLE_PATH.exists():
        data = json.loads(CHRONICLE_PATH.read_text(encoding="utf-8"))
    rec = {"year": int(year), "month": int(month), "updated_at": _utc_now()}
    data[fort_key] = rec
    CHRONICLE_PATH.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return rec


def is_chronicle_due(fort_key: str, year: int, month: int) -> tuple[bool, tuple[int, int] | None]:
    last_ym = load_chronicle_ym(fort_key)
    if last_ym is None:
        return (True, None)
    return ((int(year), int(month)) > last_ym, last_ym)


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
