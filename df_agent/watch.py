"""Real-time live watch loop: lets dwarves work visibly while monitoring crises."""

from __future__ import annotations

import time
from typing import Any

from .client import DFAgentClient
from .journal import append_journal, fortress_key, is_chronicle_due, load_cursor, save_cursor

CRITICAL_CATEGORIES = {"death", "invasion", "megabeast", "mood"}


def run_watch_loop(
    client: DFAgentClient,
    *,
    seconds: float = 30.0,
    max_ticks: int | None = None,
    poll_interval: float = 1.5,
    pause_at_end: bool = True,
    pause_on_crisis: bool = True,
    enable_spectate: bool = False,
    normal_fps: int | None = None,
    combat_fps: int = 20,
    stop_on_month_change: bool = True,
    auto_save_on_month: bool = True,
) -> dict[str, Any]:
    """Unpause the live fortress, stream new announcements, slow combat, auto-pause on crisis,
    and fire a purely calendar-driven reminder + quicksave on every DF in-game month change."""
    st0 = client.status()
    d0 = st0["data"]
    m0 = st0["meta"]
    fkey = fortress_key(d0)
    start_tick = int(m0["frame_counter"])
    start_ym = (int(m0["year"]), int(m0["month"]))
    cursor = load_cursor(fkey)
    if cursor < 0:
        cursor = int(d0.get("latest_report_id", -1))
        save_cursor(fkey, cursor)

    orig_fps = normal_fps if normal_fps is not None else int(d0.get("fps_cap", 100))
    in_combat_slowmo = False

    if enable_spectate:
        client.spectate(True)

    client.unpause()
    t_start = time.monotonic()
    collected_events: list[dict[str, Any]] = []
    stop_reason = "time_elapsed"
    crisis_reasons: list[str] = []
    month_changed = False
    auto_saved = False

    try:
        while True:
            elapsed = time.monotonic() - t_start
            if elapsed >= seconds:
                stop_reason = "time_elapsed"
                break

            time.sleep(min(poll_interval, max(0.1, seconds - elapsed)))
            fd = client.feed(since_id=cursor, limit=100)
            f_data = fd["data"]
            f_meta = fd["meta"]
            cur_tick = int(f_meta["frame_counter"])
            cur_ym = (int(f_meta["year"]), int(f_meta["month"]))
            new_cursor = int(f_data["next_since_id"])
            if new_cursor > cursor:
                cursor = new_cursor
                save_cursor(fkey, cursor)

            for item in f_data.get("items", []):
                collected_events.append(item)
                if item.get("category") in CRITICAL_CATEGORIES:
                    crisis_reasons.append(f"{item['category']}: {item['text']}")
                    append_journal(
                        {
                            "kind": "story_event",
                            "fort": d0.get("site_name_en") or d0.get("site_name"),
                            "year": item.get("year"),
                            "tick": cur_tick,
                            "category": item.get("category"),
                            "text": item.get("text"),
                            "pos": item.get("pos"),
                        }
                    )

            alerts = f_data.get("alerts", {})
            hostiles = int(alerts.get("hostiles_count", 0))
            invaders = int(alerts.get("invaders_count", 0))

            if hostiles > 0 and not in_combat_slowmo:
                client.setfps(combat_fps)
                in_combat_slowmo = True
            elif hostiles == 0 and in_combat_slowmo:
                client.setfps(orig_fps)
                in_combat_slowmo = False

            if invaders > 0:
                crisis_reasons.append(f"invaders_detected:{invaders}")
            if alerts.get("starving"):
                crisis_reasons.append(f"starving:{len(alerts['starving'])}")
            if alerts.get("dehydrated"):
                crisis_reasons.append(f"dehydrated:{len(alerts['dehydrated'])}")
            if alerts.get("moody"):
                crisis_reasons.append(f"strange_mood:{len(alerts['moody'])}")

            if pause_on_crisis and crisis_reasons:
                stop_reason = "crisis_interrupt"
                break

            if cur_ym != start_ym:
                month_changed = True
                if auto_save_on_month:
                    client.save()
                    auto_saved = True
                if stop_on_month_change:
                    stop_reason = "month_changed"
                    break

            if max_ticks is not None and (cur_tick - start_tick) >= max_ticks:
                stop_reason = "max_ticks_reached"
                break

            # If DF auto-paused itself (e.g., native announcement auto-pause)
            if f_meta.get("paused"):
                stop_reason = "game_auto_paused"
                break
    finally:
        if in_combat_slowmo:
            try:
                client.setfps(orig_fps)
            except Exception:
                pass
        if pause_at_end or stop_reason == "crisis_interrupt":
            client.pause()

    st_end = client.status()
    m_end = st_end["meta"]
    end_tick = int(m_end["frame_counter"])
    end_year = int(m_end["year"])
    end_month = int(m_end["month"])
    chronicle_due, last_ym = is_chronicle_due(fkey, end_year, end_month)
    reminder = None
    if chronicle_due or month_changed:
        prev_str = f"Y{last_ym[0]} M{last_ym[1]}" if last_ym else "never"
        reminder = (
            f"MONTHLY_CHRONICLE_DUE: Year {end_year} {m_end.get('season')} M{end_month}/D{m_end.get('day')} "
            f"(last chronicled: {prev_str}). Save game and update Obsidian fortress chronicle, then run 'df_cli.py chronicle-mark'."
        )
    return {
        "stop_reason": stop_reason,
        "elapsed_seconds": round(time.monotonic() - t_start, 2),
        "ticks_advanced": end_tick - start_tick,
        "start_tick": start_tick,
        "end_tick": end_tick,
        "date": {
            "year": end_year,
            "season": m_end.get("season"),
            "month": end_month,
            "day": int(m_end["day"]),
        },
        "month_changed": month_changed,
        "auto_saved": auto_saved,
        "chronicle_due": chronicle_due,
        "chronicle_reminder": reminder,
        "paused": m_end["paused"],
        "crisis_reasons": crisis_reasons,
        "events_count": len(collected_events),
        "events": collected_events,
        "kpis": st_end["data"].get("kpis"),
        "alerts": st_end["data"].get("alerts"),
    }
