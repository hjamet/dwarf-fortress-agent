"""Real-time live watch loop: lets dwarves work visibly while monitoring crises."""

from __future__ import annotations

import time
from typing import Any

from .client import DFAgentClient
from .journal import append_journal, load_cursor, save_cursor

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
) -> dict[str, Any]:
    """Unpause the live fortress, stream new announcements, slow combat, and auto-pause on crisis."""
    st0 = client.status()
    d0 = st0["data"]
    m0 = st0["meta"]
    save_folder = d0.get("save_folder") or "default"
    start_tick = int(m0["frame_counter"])
    cursor = load_cursor(save_folder)
    if cursor < 0:
        cursor = int(d0.get("latest_report_id", -1))
        save_cursor(save_folder, cursor)

    orig_fps = normal_fps if normal_fps is not None else int(d0.get("fps_cap", 100))
    in_combat_slowmo = False

    if enable_spectate:
        client.spectate(True)

    client.unpause()
    t_start = time.monotonic()
    collected_events: list[dict[str, Any]] = []
    stop_reason = "time_elapsed"
    crisis_reasons: list[str] = []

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
            new_cursor = int(f_data["next_since_id"])
            if new_cursor > cursor:
                cursor = new_cursor
                save_cursor(save_folder, cursor)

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
    end_tick = int(st_end["meta"]["frame_counter"])
    return {
        "stop_reason": stop_reason,
        "elapsed_seconds": round(time.monotonic() - t_start, 2),
        "ticks_advanced": end_tick - start_tick,
        "start_tick": start_tick,
        "end_tick": end_tick,
        "paused": st_end["meta"]["paused"],
        "crisis_reasons": crisis_reasons,
        "events_count": len(collected_events),
        "events": collected_events,
        "kpis": st_end["data"].get("kpis"),
        "alerts": st_end["data"].get("alerts"),
    }
