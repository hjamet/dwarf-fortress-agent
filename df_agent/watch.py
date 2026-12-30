"""Real-time live watch & event-driven blocking wait loops for Dwarf Fortress."""

from __future__ import annotations

import ctypes
import json
import os
import time
from dataclasses import dataclass, field
from typing import Any

from .client import DFAgentClient
from .journal import STATE_DIR, _utc_now, append_journal, fortress_key, is_chronicle_due, load_cursor, save_cursor
from .rpc import DFAgentError
from .screen import ensure_window_visible

# DF calendar physics: 1 dwarven month = 28 days * 1200 ticks/day = 33,600 ticks (12 months/year).
TICKS_PER_DF_MONTH = 28 * 1200
TICKS_PER_DF_YEAR = 12 * TICKS_PER_DF_MONTH

CRITICAL_CATEGORIES = {
    "death",
    "invasion",
    "megabeast",
    "mood",
    "insanity",
    "disaster",
    "ghost",
    "shortage",
}

NOTABLE_CATEGORIES = {
    "caravan",
    "migrants",
    "noble",
    "artifact",
    "discovery",
}

WAIT_LOCK_PATH = STATE_DIR / "wait_active.json"


@dataclass
class _AlertBaseline:
    """Edge-triggered snapshot of active alerts so pre-existing conditions (e.g. a permanently
    mad dwarf who refuses food/drink) never cause infinite tight-loop wakeups."""

    starving_ids: set[int] = field(default_factory=set)
    dehydrated_ids: set[int] = field(default_factory=set)
    injured_ids: set[int] = field(default_factory=set)
    ghost_ids: set[int] = field(default_factory=set)
    moody_states: dict[int, str] = field(default_factory=dict)
    invaders_count: int = 0
    hostiles_count: int = 0
    stranded_groups: int = 0
    traders_present: int = 0
    active_mandates: int = 0

    @classmethod
    def from_alerts(cls, alerts: dict[str, Any]) -> "_AlertBaseline":
        return cls(
            starving_ids={int(u["id"]) for u in alerts.get("starving", [])},
            dehydrated_ids={int(u["id"]) for u in alerts.get("dehydrated", [])},
            injured_ids={int(u["id"]) for u in alerts.get("injured", [])},
            ghost_ids={int(u["id"]) for u in alerts.get("ghosts", [])},
            moody_states={int(u["id"]): str(u.get("mood", "")) for u in alerts.get("moody", [])},
            invaders_count=int(alerts.get("invaders_count", 0)),
            hostiles_count=int(alerts.get("hostiles_count", 0)),
            stranded_groups=int(alerts.get("stranded_groups", 0)),
            traders_present=int(alerts.get("traders_present", 0)),
            active_mandates=int(alerts.get("active_mandates", 0)),
        )

    def diff_and_relax(self, alerts: dict[str, Any]) -> tuple[list[str], list[str]]:
        """Return (critical_edges, notable_edges) for NEW or ESCALATED alerts only,
        and relax baseline downward whenever a condition clears so future recurrences fire."""
        critical: list[str] = []
        notable: list[str] = []

        cur_starving = {int(u["id"]): u.get("name", f"#{u['id']}") for u in alerts.get("starving", [])}
        new_starving = [cur_starving[uid] for uid in cur_starving if uid not in self.starving_ids]
        if new_starving:
            critical.append(f"starving: {', '.join(new_starving)}")
        self.starving_ids &= set(cur_starving)

        cur_dehyd = {int(u["id"]): u.get("name", f"#{u['id']}") for u in alerts.get("dehydrated", [])}
        new_dehyd = [cur_dehyd[uid] for uid in cur_dehyd if uid not in self.dehydrated_ids]
        if new_dehyd:
            critical.append(f"dehydrated: {', '.join(new_dehyd)}")
        self.dehydrated_ids &= set(cur_dehyd)

        cur_injured = {int(u["id"]): u.get("name", f"#{u['id']}") for u in alerts.get("injured", [])}
        new_injured = [cur_injured[uid] for uid in cur_injured if uid not in self.injured_ids]
        if new_injured:
            critical.append(f"injured_citizen: {', '.join(new_injured)}")
        self.injured_ids &= set(cur_injured)

        cur_ghosts = {int(u["id"]): u.get("name", f"#{u['id']}") for u in alerts.get("ghosts", [])}
        new_ghosts = [cur_ghosts[uid] for uid in cur_ghosts if uid not in self.ghost_ids]
        if new_ghosts:
            critical.append(f"ghost: {', '.join(new_ghosts)}")
        self.ghost_ids &= set(cur_ghosts)

        cur_moody = {
            int(u["id"]): (str(u.get("mood", "")), u.get("name", f"#{u['id']}"))
            for u in alerts.get("moody", [])
        }
        for uid, (mood, name) in cur_moody.items():
            prev = self.moody_states.get(uid)
            if prev is None:
                critical.append(f"strange_mood: {name} ({mood})")
            elif prev != mood:
                critical.append(f"mood_changed: {name} ({prev} -> {mood})")
        self.moody_states = {uid: mood for uid, (mood, _) in cur_moody.items() if uid in self.moody_states}

        cur_invaders = int(alerts.get("invaders_count", 0))
        if cur_invaders > self.invaders_count:
            critical.append(f"invaders_detected: {cur_invaders} (+{cur_invaders - self.invaders_count})")
        self.invaders_count = min(self.invaders_count, cur_invaders)

        cur_hostiles = int(alerts.get("hostiles_count", 0))
        if cur_hostiles > self.hostiles_count:
            critical.append(f"hostiles_detected: {cur_hostiles} (+{cur_hostiles - self.hostiles_count})")
        self.hostiles_count = min(self.hostiles_count, cur_hostiles)

        cur_stranded = int(alerts.get("stranded_groups", 0))
        if cur_stranded > self.stranded_groups:
            notable.append(f"stranded_groups: {cur_stranded}")
        self.stranded_groups = min(self.stranded_groups, cur_stranded)

        cur_traders = int(alerts.get("traders_present", 0))
        if cur_traders > self.traders_present:
            notable.append(f"traders_present: {cur_traders}")
        self.traders_present = min(self.traders_present, cur_traders)

        cur_mandates = int(alerts.get("active_mandates", 0))
        if cur_mandates > self.active_mandates:
            notable.append(f"active_mandates: {cur_mandates}")
        self.active_mandates = min(self.active_mandates, cur_mandates)

        return critical, notable


def _is_pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
        STILL_ACTIVE = 259
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
        if not handle:
            return False
        try:
            code = ctypes.c_ulong(0)
            if not kernel32.GetExitCodeProcess(handle, ctypes.byref(code)):
                return False
            return code.value == STILL_ACTIVE
        finally:
            kernel32.CloseHandle(handle)
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def _acquire_wait_lock(fkey: str) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    if WAIT_LOCK_PATH.exists():
        try:
            info = json.loads(WAIT_LOCK_PATH.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            info = {}
        existing_pid = int(info.get("pid", 0))
        if existing_pid and existing_pid != os.getpid() and _is_pid_alive(existing_pid):
            raise DFAgentError(
                "WAIT_ALREADY_RUNNING",
                f"Another 'df_cli.py wait' process (PID {existing_pid}, started {info.get('started_at')}) "
                f"is already watching '{info.get('fortress_key', fkey)}'.",
                details=info,
            )
    WAIT_LOCK_PATH.write_text(
        json.dumps({"pid": os.getpid(), "fortress_key": fkey, "started_at": _utc_now()}, indent=2) + "\n",
        encoding="utf-8",
    )


def _release_wait_lock() -> None:
    if not WAIT_LOCK_PATH.exists():
        return
    try:
        info = json.loads(WAIT_LOCK_PATH.read_text(encoding="utf-8"))
        if int(info.get("pid", 0)) == os.getpid():
            WAIT_LOCK_PATH.unlink(missing_ok=True)
    except (json.JSONDecodeError, OSError):
        WAIT_LOCK_PATH.unlink(missing_ok=True)


def _build_chronicle_reminder(
    fkey: str, end_year: int, end_month: int, end_day: int, season: str | None, month_changed: bool
) -> tuple[bool, str | None]:
    chronicle_due, last_ym = is_chronicle_due(fkey, end_year, end_month)
    if not (chronicle_due or month_changed):
        return chronicle_due, None
    prev_str = f"Y{last_ym[0]} M{last_ym[1]}" if last_ym else "never"
    return (
        chronicle_due,
        f"MONTHLY_CHRONICLE_DUE: Year {end_year} {season} M{end_month}/D{end_day} "
        f"(last chronicled: {prev_str}). Save game and update Obsidian fortress chronicle, then run 'df_cli.py chronicle-mark'.",
    )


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
    """Unpause the live fortress for a bounded window, stream new announcements, slow combat,
    auto-pause on NEW crises, and fire a calendar-driven reminder + quicksave on DF month rollover."""
    st0 = client.status()
    d0 = st0["data"]
    m0 = st0["meta"]
    fkey = fortress_key(d0)
    start_tick = int(m0["frame_counter"])
    start_ym = (int(m0["year"]), int(m0["month"]))
    baseline = _AlertBaseline.from_alerts(d0.get("alerts", {}))
    cursor = load_cursor(fkey)
    if cursor < 0:
        cursor = int(d0.get("latest_report_id", -1))
        save_cursor(fkey, cursor)

    orig_fps = normal_fps if normal_fps is not None else int(d0.get("fps_cap", 100))
    in_combat_slowmo = False

    if enable_spectate:
        client.spectate(True, auto_unpause=False)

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
            if hostiles > 0 and not in_combat_slowmo:
                client.setfps(combat_fps)
                in_combat_slowmo = True
            elif hostiles == 0 and in_combat_slowmo:
                client.setfps(orig_fps)
                in_combat_slowmo = False

            crit_edges, _ = baseline.diff_and_relax(alerts)
            crisis_reasons.extend(crit_edges)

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
    chronicle_due, reminder = _build_chronicle_reminder(
        fkey, end_year, end_month, int(m_end["day"]), m_end.get("season"), month_changed
    )
    return {
        "stop_reason": stop_reason,
        "elapsed_seconds": round(time.monotonic() - t_start, 2),
        "ticks_advanced": (end_year - start_ym[0]) * TICKS_PER_DF_YEAR + (end_tick - start_tick),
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
        "popups": st_end["data"].get("popups", []),
        "crisis_reasons": crisis_reasons,
        "events_count": len(collected_events),
        "events": collected_events,
        "kpis": st_end["data"].get("kpis"),
        "alerts": st_end["data"].get("alerts"),
    }


def run_wait_loop(
    client: DFAgentClient,
    *,
    poll_interval: float = 1.0,
    max_seconds: float | None = None,
    unpause_on_start: bool = True,
    pause_on_alert: bool = True,
    configure_alerts: bool = True,
    enable_spectate: bool = False,
    normal_fps: int | None = None,
    combat_fps: int = 20,
    wake_on_month: bool = True,
    auto_save_on_month: bool = True,
    pause_on_month: bool = False,
    update_cursor: bool = True,
) -> dict[str, Any]:
    """Passive event-driven wait command designed to wake an AI agent immediately when
    notable DF news arrives (native DF auto-pause on important alerts, modal popups,
    edge-triggered survival crises, caravan/migrant arrivals, or DF month rollover).

    Zero arbitrary wall-clock cutoff by default: bounded naturally by the DF calendar month
    (33,600 ticks). Uses a PID lock to prevent duplicate wait instances."""
    st0 = client.status()
    d0 = st0["data"]
    m0 = st0["meta"]
    if not d0.get("fortress_mode"):
        return {
            "wake_reason": "not_in_fortress",
            "elapsed_seconds": 0.0,
            "ticks_advanced": 0,
            "paused": bool(m0.get("paused")),
            "triggers": [],
            "popups": [],
            "events_count": 0,
            "important_events": [],
            "recent_events": [],
        }

    fkey = fortress_key(d0)
    _acquire_wait_lock(fkey)

    t_start = time.monotonic()
    start_tick = int(m0["frame_counter"])
    start_ym = (int(m0["year"]), int(m0["month"]))
    orig_fps = normal_fps if normal_fps is not None else int(d0.get("fps_cap", 100))
    baseline = _AlertBaseline.from_alerts(d0.get("alerts", {}))
    in_combat_slowmo = False
    collected_events: list[dict[str, Any]] = []
    important_events: list[dict[str, Any]] = []
    triggers: list[str] = []
    wake_reason = "unknown"
    month_changed = False
    auto_saved = False

    try:
        if os.name == "nt":
            ensure_window_visible(bring_to_front=False)
        if configure_alerts:
            client.pause_alerts("important")
        if enable_spectate:
            client.spectate(True, auto_unpause=False)

        # Never silently dismiss an unread modal popup when entering wait
        if d0.get("popups"):
            wake_reason = "popup_already_open"
            triggers.extend(f"popup: {p}" for p in d0["popups"])
        else:
            if update_cursor:
                cursor = load_cursor(fkey)
                if cursor < 0:
                    cursor = int(d0.get("latest_report_id", -1))
                    save_cursor(fkey, cursor)
            else:
                cursor = int(d0.get("latest_report_id", -1))

            if unpause_on_start and m0.get("paused"):
                client.unpause()

            while True:
                if max_seconds is not None and max_seconds > 0:
                    elapsed = time.monotonic() - t_start
                    if elapsed >= max_seconds:
                        wake_reason = "max_seconds_reached"
                        break
                    sleep_s = min(poll_interval, max(0.05, max_seconds - elapsed))
                else:
                    sleep_s = max(0.1, poll_interval)

                time.sleep(sleep_s)
                fd = client.feed(since_id=cursor, limit=100)
                f_data = fd["data"]
                f_meta = fd["meta"]
                if not f_meta.get("fortress_mode"):
                    wake_reason = "fortress_unloaded"
                    break

                cur_tick = int(f_meta["frame_counter"])
                cur_ym = (int(f_meta["year"]), int(f_meta["month"]))
                new_cursor = int(f_data["next_since_id"])
                if new_cursor > cursor:
                    cursor = new_cursor
                    if update_cursor:
                        save_cursor(fkey, cursor)

                crit_triggers: list[str] = []
                notable_triggers: list[str] = []

                for item in f_data.get("items", []):
                    collected_events.append(item)
                    cat = str(item.get("category") or "general")
                    is_crit = cat in CRITICAL_CATEGORIES
                    is_notable = (
                        cat in NOTABLE_CATEGORIES
                        or bool(item.get("do_mega"))
                        or bool(item.get("pause"))
                    )
                    if is_crit:
                        crit_triggers.append(f"{cat}: {item['text']}")
                        important_events.append(item)
                        if update_cursor:
                            append_journal(
                                {
                                    "kind": "story_event",
                                    "fort": d0.get("site_name_en") or d0.get("site_name"),
                                    "year": item.get("year"),
                                    "tick": cur_tick,
                                    "category": cat,
                                    "text": item.get("text"),
                                    "pos": item.get("pos"),
                                }
                            )
                    elif is_notable:
                        notable_triggers.append(f"{cat}: {item['text']}")
                        important_events.append(item)

                alerts = f_data.get("alerts", {})
                hostiles = int(alerts.get("hostiles_count", 0))
                if hostiles > 0 and not in_combat_slowmo:
                    client.setfps(combat_fps)
                    in_combat_slowmo = True
                elif hostiles == 0 and in_combat_slowmo:
                    client.setfps(orig_fps)
                    in_combat_slowmo = False

                crit_edges, notable_edges = baseline.diff_and_relax(alerts)
                crit_triggers.extend(crit_edges)
                notable_triggers.extend(notable_edges)

                if crit_triggers:
                    triggers.extend(crit_triggers)
                    triggers.extend(notable_triggers)
                    if pause_on_alert and not f_meta.get("paused"):
                        client.pause()
                    wake_reason = "critical_alert"
                    break

                if f_meta.get("paused"):
                    st_chk = client.status()
                    popups_now = st_chk["data"].get("popups", [])
                    if popups_now:
                        triggers.extend(f"popup: {p}" for p in popups_now)
                        triggers.extend(notable_triggers)
                        wake_reason = "popup_pause"
                    elif notable_triggers:
                        triggers.extend(notable_triggers)
                        wake_reason = "alert_pause"
                    else:
                        wake_reason = "game_paused"
                    break

                if notable_triggers:
                    triggers.extend(notable_triggers)
                    if pause_on_alert:
                        client.pause()
                    wake_reason = "important_alert"
                    break

                if wake_on_month and cur_ym != start_ym:
                    month_changed = True
                    if auto_save_on_month:
                        client.save()
                        auto_saved = True
                    if pause_on_month:
                        client.pause()
                    wake_reason = "month_changed"
                    break
    finally:
        if in_combat_slowmo:
            try:
                client.setfps(orig_fps)
            except Exception:
                pass
        _release_wait_lock()

    st_end = client.status()
    d_end = st_end["data"]
    m_end = st_end["meta"]
    end_tick = int(m_end.get("frame_counter", start_tick))
    end_year = int(m_end.get("year", start_ym[0]))
    end_month = int(m_end.get("month", start_ym[1]))
    end_day = int(m_end.get("day", 1))
    fps_cap = max(10, int(d_end.get("fps_cap", orig_fps) or 100))
    chronicle_due, reminder = _build_chronicle_reminder(
        fkey, end_year, end_month, end_day, m_end.get("season"), month_changed
    )
    non_cancel_recent = [e for e in collected_events if e.get("category") != "cancellation"][-5:]
    return {
        "wake_reason": wake_reason,
        "elapsed_seconds": round(time.monotonic() - t_start, 2),
        "ticks_advanced": (end_year - start_ym[0]) * TICKS_PER_DF_YEAR + (end_tick - start_tick),
        "fort": d_end.get("site_name") or d_end.get("site_name_en") or "",
        "save_folder": d_end.get("save_folder", ""),
        "fps_cap": fps_cap,
        "recommended_notification_timeout_s": int((2 * TICKS_PER_DF_MONTH) / fps_cap),
        "date": {
            "year": end_year,
            "season": m_end.get("season"),
            "month": end_month,
            "day": end_day,
        },
        "month_changed": month_changed,
        "auto_saved": auto_saved,
        "chronicle_due": chronicle_due,
        "chronicle_reminder": reminder,
        "paused": bool(m_end.get("paused")),
        "popups": d_end.get("popups", []),
        "triggers": triggers,
        "events_count": len(collected_events),
        "important_events": important_events,
        "recent_events": non_cancel_recent,
        "kpis": d_end.get("kpis"),
        "alerts": d_end.get("alerts"),
    }
