"""Modular, condition-gated rules engine for Dwarf Fortress autonomous play.

Directly inspired by eMush's `contextual_triggers.json` + `trigger_engine.py`:
rules stay outside the main skill prompt and wake up automatically ONLY when the
live fortress state or current CLI action matches their `when` condition, preventing
context window saturation while enabling continuous learning from gameplay,
organization, storytelling, architecture, and tooling mistakes.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
TRIGGERS_PATH = REPO_ROOT / "rules" / "contextual_triggers.json"

# Word-boundary heuristic for detecting unambiguously English fortress names so the
# Dwarven/French naming rule wakes up automatically without flagging French cognates.
_ENGLISH_NAME_RE = re.compile(
    r"\b("
    r"tavern|barracks|pasture|meadow|office|infirmary|hospital|quarters|"
    r"study|sanctuary|library|outpost|dormitory|stockpile|vault|"
    r"armory|foundry|underground|cellar|refuse|shelter|safe|"
    r"picks|ancestors|iron|silver|gold|tankard|overseer|bookkeeper|founder|"
    r"west|east|north|south|ageless|rampage|trumpetbowels|trumpets|"
    r"weapons|armor|seeds|food|wood|drink|drinks|trade|crafts|fuel|bars|"
    r"dwarven|the|of"
    r")\b",
    re.IGNORECASE,
)

# Valid condition keys (Fail-Fast: any typo or unknown key raises ValueError immediately).
SUPPORTED_CONDITION_KEYS = frozenset({
    "always",
    "action",
    "action_in",
    "season",
    "chronicle_due",
    "citizens_ge",
    "citizens_le",
    "drinks_per_citizen_lt",
    "drinks_per_citizen_ge",
    "food_per_citizen_lt",
    "moody_gt",
    "invaders_gt",
    "invaders_eq",
    "hostiles_gt",
    "hostiles_eq",
    "ghosts_gt",
    "injured_gt",
    "stranded_groups_gt",
    "traders_present_gt",
    "traders_present_eq",
    "popups_gt",
    "unpastured_grazers_gt",
    "unvalidated_orders_gt",
    "has_english_names",
    "engravings_eq",
    "statues_eq",
})


def load_triggers(path: Path = TRIGGERS_PATH) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    raw = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(raw, list):
        raise ValueError(f"Invalid format in {path}: expected a JSON list")
    return raw


def detect_english_names(named_places: dict[str, Any] | None = None, fort_data: dict[str, Any] | None = None) -> list[dict[str, Any]]:
    """Return all zones, locations, stockpiles, squads, or burrows whose name contains English terms."""
    offenders: list[dict[str, Any]] = []

    def _check(kind: str, item_id: Any, name: str | None) -> None:
        text = str(name or "").strip()
        if not text:
            return
        if _ENGLISH_NAME_RE.search(text):
            offenders.append({"type": kind, "id": item_id, "name": text})

    if named_places:
        for loc in named_places.get("locations", []):
            # Flag locations whose native name still renders an English translated label or English custom name
            cand = loc.get("name_native") or ""
            en = loc.get("name_en") or ""
            if _ENGLISH_NAME_RE.search(cand) or (en and en != cand and _ENGLISH_NAME_RE.search(en)):
                offenders.append({
                    "type": "location",
                    "id": loc.get("id"),
                    "name": f"{cand} ({en})" if en and en != cand else cand,
                })
        for z in named_places.get("zones", []):
            _check("zone", z.get("id"), z.get("name"))
        for sp in named_places.get("stockpiles", []):
            _check("stockpile", sp.get("id"), sp.get("name"))
        for sq in named_places.get("squads", []):
            _check("squad", sq.get("id"), sq.get("name"))
        for bw in named_places.get("burrows", []):
            _check("burrow", bw.get("id"), bw.get("name"))
    elif fort_data:
        for z in fort_data.get("zones", []):
            _check("zone", z.get("id"), z.get("name"))
            loc = z.get("location")
            if isinstance(loc, dict) and loc.get("name"):
                _check("location", loc.get("location_id"), loc.get("name"))
        for sp in fort_data.get("stockpiles", []):
            _check("stockpile", sp.get("id"), sp.get("name"))
        for sq in fort_data.get("squads", []):
            _check("squad", sq.get("id"), sq.get("name"))
        for bw in fort_data.get("burrows", []):
            _check("burrow", bw.get("id"), bw.get("name"))

    # Deduplicate by (type, id)
    seen: set[tuple[str, Any]] = set()
    unique: list[dict[str, Any]] = []
    for o in offenders:
        key = (o["type"], o["id"])
        if key not in seen:
            seen.add(key)
            unique.append(o)
    return unique


def build_context(
    *,
    action: str | None = None,
    status_data: dict[str, Any] | None = None,
    meta: dict[str, Any] | None = None,
    wait_res: dict[str, Any] | None = None,
    fort_data: dict[str, Any] | None = None,
    lore_data: dict[str, Any] | None = None,
    units_data: dict[str, Any] | None = None,
    chronicle_due: bool | None = None,
) -> dict[str, Any]:
    """Assemble a normalized, Fail-Fast context dict for evaluating modular rules."""
    ctx: dict[str, Any] = {}
    if action:
        ctx["action"] = action

    kpis: dict[str, Any] = {}
    alerts: dict[str, Any] = {}
    popups: list[Any] = []

    if status_data:
        kpis = status_data.get("kpis") or {}
        alerts = status_data.get("alerts") or {}
        popups = status_data.get("popups") or []
    elif wait_res:
        kpis = wait_res.get("kpis") or {}
        alerts = wait_res.get("alerts") or {}
        popups = wait_res.get("popups") or []
        dt = wait_res.get("date") or {}
        if dt.get("season"):
            ctx["season"] = dt["season"]
        if chronicle_due is None:
            chronicle_due = bool(wait_res.get("chronicle_due"))

    if meta and meta.get("season"):
        ctx["season"] = meta["season"]

    if chronicle_due is not None:
        ctx["chronicle_due"] = bool(chronicle_due)

    if kpis:
        cits = int(kpis.get("citizens", 0))
        ctx["citizens"] = cits
        denom = max(1, cits)
        if kpis.get("drinks") is not None:
            ctx["drinks_per_citizen"] = float(kpis["drinks"]) / denom
        if kpis.get("food") is not None:
            ctx["food_per_citizen"] = float(kpis["food"]) / denom

    if alerts:
        ctx["moody"] = len(alerts.get("moody") or [])
        ctx["invaders"] = int(alerts.get("invaders_count", 0))
        ctx["hostiles"] = int(alerts.get("hostiles_count", 0))
        ctx["ghosts"] = len(alerts.get("ghosts") or [])
        ctx["injured"] = len(alerts.get("injured") or [])
        ctx["stranded_groups"] = int(alerts.get("stranded_groups", 0))
        ctx["traders_present"] = int(alerts.get("traders_present", 0))

    if status_data is not None or wait_res is not None:
        ctx["popups"] = len(popups)

    if units_data and "unpastured_grazers" in units_data:
        ctx["unpastured_grazers"] = int(units_data["unpastured_grazers"])

    if fort_data:
        orders = fort_data.get("orders") or []
        ctx["unvalidated_orders"] = sum(1 for o in orders if not o.get("validated", True))
        bf = fort_data.get("built_furniture") or {}
        if "statues" in bf:
            ctx["statues"] = int(bf["statues"])
        english = detect_english_names(fort_data=fort_data)
        ctx["has_english_names"] = len(english) > 0
        ctx["english_names"] = english

    if lore_data:
        art = lore_data.get("artworks") or {}
        if "engravings_count" in art:
            ctx["engravings"] = int(art["engravings_count"])
        if "statues" in art:
            ctx["statues"] = len(art["statues"])
        english = detect_english_names(named_places=lore_data.get("named_places"))
        ctx["has_english_names"] = len(english) > 0
        ctx["english_names"] = english

    return ctx


def evaluate_trigger(when: dict[str, Any], ctx: dict[str, Any]) -> bool:
    if not isinstance(when, dict) or not when:
        raise ValueError(f"Invalid trigger condition (non-empty dict required): {when!r}")
    for key, expected in when.items():
        if key not in SUPPORTED_CONDITION_KEYS:
            raise ValueError(f"Unknown condition key '{key}' in contextual_triggers.json")
        if key == "always":
            if not expected:
                return False
        elif key == "action":
            if ctx.get("action") != expected:
                return False
        elif key == "action_in":
            if not isinstance(expected, list) or ctx.get("action") not in expected:
                return False
        elif key == "season":
            if ctx.get("season") != expected:
                return False
        elif key == "chronicle_due":
            if ctx.get("chronicle_due") is not bool(expected):
                return False
        elif key == "citizens_ge":
            val = ctx.get("citizens")
            if val is None or val < int(expected):
                return False
        elif key == "citizens_le":
            val = ctx.get("citizens")
            if val is None or val > int(expected):
                return False
        elif key == "drinks_per_citizen_lt":
            val = ctx.get("drinks_per_citizen")
            if val is None or val >= float(expected):
                return False
        elif key == "drinks_per_citizen_ge":
            val = ctx.get("drinks_per_citizen")
            if val is None or val < float(expected):
                return False
        elif key == "food_per_citizen_lt":
            val = ctx.get("food_per_citizen")
            if val is None or val >= float(expected):
                return False
        elif key == "moody_gt":
            val = ctx.get("moody")
            if val is None or val <= int(expected):
                return False
        elif key == "invaders_gt":
            val = ctx.get("invaders")
            if val is None or val <= int(expected):
                return False
        elif key == "invaders_eq":
            val = ctx.get("invaders")
            if val is None or val != int(expected):
                return False
        elif key == "hostiles_gt":
            val = ctx.get("hostiles")
            if val is None or val <= int(expected):
                return False
        elif key == "hostiles_eq":
            val = ctx.get("hostiles")
            if val is None or val != int(expected):
                return False
        elif key == "ghosts_gt":
            val = ctx.get("ghosts")
            if val is None or val <= int(expected):
                return False
        elif key == "injured_gt":
            val = ctx.get("injured")
            if val is None or val <= int(expected):
                return False
        elif key == "stranded_groups_gt":
            val = ctx.get("stranded_groups")
            if val is None or val <= int(expected):
                return False
        elif key == "traders_present_gt":
            val = ctx.get("traders_present")
            if val is None or val <= int(expected):
                return False
        elif key == "traders_present_eq":
            val = ctx.get("traders_present")
            if val is None or val != int(expected):
                return False
        elif key == "popups_gt":
            val = ctx.get("popups")
            if val is None or val <= int(expected):
                return False
        elif key == "unpastured_grazers_gt":
            val = ctx.get("unpastured_grazers")
            if val is None or val <= int(expected):
                return False
        elif key == "unvalidated_orders_gt":
            val = ctx.get("unvalidated_orders")
            if val is None or val <= int(expected):
                return False
        elif key == "has_english_names":
            val = ctx.get("has_english_names")
            if val is None or bool(val) != bool(expected):
                return False
        elif key == "engravings_eq":
            val = ctx.get("engravings")
            if val is None or val != int(expected):
                return False
        elif key == "statues_eq":
            val = ctx.get("statues")
            if val is None or val != int(expected):
                return False
    return True


def match_triggers(ctx: dict[str, Any], path: Path = TRIGGERS_PATH) -> list[dict[str, Any]]:
    matched: list[dict[str, Any]] = []
    for item in load_triggers(path):
        if evaluate_trigger(item["when"], ctx):
            matched.append({
                "id": item["id"],
                "category": item.get("category", "general"),
                "rule": item["rule"],
            })
    return matched


def add_or_update_trigger(
    *,
    rule_id: str,
    category: str,
    when: dict[str, Any],
    rule: str,
    path: Path = TRIGGERS_PATH,
) -> dict[str, Any]:
    # Fail-Fast validation of all condition keys before writing
    for k in when:
        if k not in SUPPORTED_CONDITION_KEYS:
            raise ValueError(
                f"Unsupported condition key '{k}'. Supported: {', '.join(sorted(SUPPORTED_CONDITION_KEYS))}"
            )
    if not when:
        raise ValueError("'when' condition dict must not be empty")
    items = load_triggers(path)
    entry = {"id": rule_id, "category": category, "when": when, "rule": rule}
    updated = False
    for i, existing in enumerate(items):
        if existing.get("id") == rule_id:
            items[i] = entry
            updated = True
            break
    if not updated:
        items.append(entry)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(items, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return {"action": "updated" if updated else "added", "rule": entry, "total_rules": len(items)}


def format_triggers_block(rules: list[dict[str, Any]], english_names: list[dict[str, Any]] | None = None) -> str:
    if not rules:
        return ""
    lines = [f"Contextual Rules Woken Up ({len(rules)}):"]
    for r in rules:
        lines.append(f"  [{r['category']}:{r['id']}] {r['rule']}")
    if english_names:
        sample = ", ".join(f"{e['type']}#{e['id']}:{e['name']}" for e in english_names[:8])
        more = f" (+{len(english_names) - 8} more)" if len(english_names) > 8 else ""
        lines.append(f"  -> English names detected: {sample}{more}")
    return "\n".join(lines)
