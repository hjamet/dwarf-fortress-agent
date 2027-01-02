#!/usr/bin/env python3
"""Unified CLI for the Dwarf Fortress Steam Edition Autonomous AI Agent.

Zero MCP context overhead, zero third-party Python dependencies.
Speaks native DFHack TCP RPC (127.0.0.1:5000) to `lua/df_agent_bridge.lua`.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

from df_agent import formatters
from df_agent.client import DFAgentClient
from df_agent.installer import install_script_path
from df_agent.journal import (
    append_journal,
    fortress_key,
    is_chronicle_due,
    load_chronicle_ym,
    load_cursor,
    load_lessons,
    read_journal,
    record_lesson,
    save_chronicle_ym,
    save_cursor,
)
from df_agent.launcher import backup_saves, launch_df
from df_agent.rpc import DFAgentError
from df_agent.screen import ensure_window_visible
from df_agent.triggers import (
    add_or_update_trigger,
    build_context,
    format_triggers_block,
    load_triggers,
    match_triggers,
)
from df_agent.watch import run_wait_loop, run_watch_loop


def _print_result(env: dict[str, Any], as_json: bool, formatter: Any = None, *, action: str | None = None) -> None:
    if as_json or formatter is None:
        if action and isinstance(env, dict):
            rules = match_triggers(build_context(action=action))
            if rules:
                env = {**env, "contextual_rules": rules}
        print(json.dumps(env, indent=2, ensure_ascii=False))
    else:
        print(formatter(env))


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="df_cli.py",
        description="Real-time DFHack RPC CLI for autonomous Dwarf Fortress Steam Edition play.",
        allow_abbrev=False,
    )
    p.add_argument("--host", default=None, help="DFHack RPC host (default 127.0.0.1)")
    p.add_argument("--port", type=int, default=None, help="DFHack RPC port (default 5000)")
    p.add_argument("--timeout", type=float, default=15.0, help="RPC socket timeout seconds")
    p.add_argument("--json", action="store_true", dest="as_json", help="Emit full JSON envelope")

    sub = p.add_subparsers(dest="cmd", required=True)

    # Install / Launch / Backup / Reload
    sp = sub.add_parser("install", help="Register lua/ in dfhack-config/script-paths.txt and reload live")
    sp.add_argument("--df-dir", default=None, help="Path to Dwarf Fortress install folder")
    sp.add_argument("--no-reload", action="store_true", help="Skip live DFHack reload check")

    sp = sub.add_parser("launch", help="Launch Dwarf Fortress Steam Edition directly and wait for DFHack RPC")
    sp.add_argument("--df-dir", default=None, help="Path to Dwarf Fortress install folder")
    sp.add_argument("--wait", type=float, default=30.0, help="Seconds to wait for DFHack RPC")
    sp.add_argument("--stay-alive", action="store_true", help="Stay running attached to the DF process (for daemon hosts)")

    sp = sub.add_parser("show-window", help="Verify the visible Dwarf Fortress window is open and unminimized (optionally bring to front)")
    sp.add_argument("--focus", action="store_true", help="Also raise the Dwarf Fortress window to the foreground")

    sp = sub.add_parser("backup-saves", help="Back up %%APPDATA%%\\Bay 12 Games\\Dwarf Fortress\\save\\ safely")
    sp.add_argument("--label", default=None, help="Backup folder name under backups/")

    sub.add_parser("reload", help="Reload DFHack Lua scripts live without restarting DF")

    # Observation (strict fair-play fog-of-war enforced unconditionally)
    sub.add_parser("status", help="Game, world, date, KPIs, camera, and live alerts")

    sp = sub.add_parser("feed", help="Paginated announcements & combat reports (persists cursor)")
    sp.add_argument("--since-id", type=int, default=None, help="Override saved cursor")
    sp.add_argument("--limit", type=int, default=50)
    sp.add_argument("--no-cursor", action="store_true", help="Do not update saved cursor")
    sp.add_argument("--no-combat", action="store_true")
    sp.add_argument("--no-cancellations", action="store_true")

    sub.add_parser("alerts", help="Live crisis alerts only")

    sp = sub.add_parser("combat-log", help="Fair-play blow-by-blow combat log (fort-wide, per fighter --unit-id, or list recent fighters)")
    sp.add_argument("action", nargs="?", default="log", choices=["log", "fighters"])
    sp.add_argument("--unit-id", type=int, default=None, help="Read a specific fighter's native Combat report log")
    sp.add_argument("--since-id", type=int, default=-1)
    sp.add_argument("--since-year", type=int, default=None)
    sp.add_argument("--since-month", type=int, default=None)
    sp.add_argument("--limit", type=int, default=200)

    sp = sub.add_parser("units", help="List citizens, livestock, visitors, wildlife, ghosts, hostiles, or all")
    sp.add_argument("--group", default="citizens", choices=["citizens", "livestock", "visitors", "wildlife", "ghosts", "hostiles", "all"])

    sp = sub.add_parser("unit-detail", help="Full storytelling dossier for a single unit ID (strictly fair-play)")
    sp.add_argument("unit_id", type=int)

    sp = sub.add_parser("lore", help="Curated fair-play storytelling dossier (pantheon, couples, reputation, artworks, spotlights, naming audit)")
    sp.add_argument("--top", type=int, default=8, help="Number of spotlight citizens to include")

    sub.add_parser("threats", help="Active visible hostile units with decisive combat traits")
    sub.add_parser("moods", help="Active strange moods and workshop demands")
    sub.add_parser("stocks", help="Compact inventory summary (food, drink, wood, stone, furniture, gear)")
    sub.add_parser("fort", help="Workshops, farms, stockpiles, zones, orders, nobles, squads, plugins")
    sub.add_parser("map-overview", help="Map bounds, fort centroid, wagon, active z-levels, surface sample")

    sp = sub.add_parser("geology", help="Per-z-level visible soil/stone/aquifer/ore breakdown")
    sp.add_argument("--x", type=int, default=None)
    sp.add_argument("--y", type=int, default=None)
    sp.add_argument("--z", type=int, default=None)
    sp.add_argument("--radius", type=int, default=16)
    sp.add_argument("--z-span", type=int, default=20)

    sp = sub.add_parser("slice", help="2D ASCII map slice at a z-level (fog-of-war enforced)")
    sp.add_argument("z", type=int)
    sp.add_argument("--cx", type=int, default=None)
    sp.add_argument("--cy", type=int, default=None)
    sp.add_argument("--w", type=int, default=50)
    sp.add_argument("--h", type=int, default=30)
    sp.add_argument("--x1", type=int, default=None)
    sp.add_argument("--y1", type=int, default=None)
    sp.add_argument("--x2", type=int, default=None)
    sp.add_argument("--y2", type=int, default=None)

    sp = sub.add_parser("pathable", help="Check walkability between two 3D tiles")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z1", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("z2", type=int)

    # Simulation & Spectator
    sub.add_parser("pause", help="Pause simulation")
    sub.add_parser("unpause", help="Unpause simulation")

    sp = sub.add_parser("run-ticks", help="Unpause for N ticks then auto-pause")
    sp.add_argument("ticks", type=int)

    sp = sub.add_parser("watch", help="Run live in real time, slow combat FPS, stream feed, auto-pause on crisis, and alert on each DF month change")
    sp.add_argument("--seconds", type=float, default=30.0)
    sp.add_argument("--max-ticks", type=int, default=None)
    sp.add_argument("--poll", type=float, default=1.5)
    sp.add_argument("--leave-running", action="store_true")
    sp.add_argument("--no-crisis-pause", action="store_true")
    sp.add_argument("--no-month-stop", action="store_true", help="Do not stop watch loop early when the DF calendar enters a new month")
    sp.add_argument("--no-month-autosave", action="store_true", help="Do not trigger quicksave automatically on DF month change")
    sp.add_argument("--spectate", action="store_true")
    sp.add_argument("--combat-fps", type=int, default=20)

    sp = sub.add_parser(
        "wait",
        help="Block passively until important DF news arrives (native pause/popup, new crisis, caravan/migrants, or DF month rollover)",
    )
    sp.add_argument("--spectate", action="store_true", help="Enable DFHack spectate with auto-unpause=false")
    sp.add_argument("--no-unpause", action="store_true", help="Do not unpause DF on entry")
    sp.add_argument("--no-pause-on-alert", action="store_true", help="Do not actively pause DF when alerts are detected")
    sp.add_argument("--no-configure-alerts", action="store_true", help="Do not enable native DF auto-pause on important alerts on entry")
    sp.add_argument("--no-month", action="store_true", help="Do not wake on DF in-game month rollover")
    sp.add_argument("--no-month-autosave", action="store_true", help="Do not trigger quicksave automatically on DF month change")
    sp.add_argument("--pause-on-month", action="store_true", help="Pause DF on month rollover (default leaves fort running)")
    sp.add_argument("--no-cursor", action="store_true", help="Do not persist feed cursor or journal updates (read-only watch)")
    sp.add_argument("--poll", type=float, default=1.0, help="Local RPC check interval in seconds (default 1.0)")
    sp.add_argument("--max-seconds", type=float, default=None, help="Optional wall-clock ceiling in seconds (default: unbounded until event/month)")
    sp.add_argument("--combat-fps", type=int, default=20)

    sp = sub.add_parser("pause-alerts", help="Inspect or configure native DF auto-pause on important announcements (keeps benign announcements unpaused)")
    sp.add_argument("--preset", default="status", choices=["status", "important", "default"])

    sp = sub.add_parser("chronicle-mark", help="Mark the current DF in-game (year, month) as saved & chronicled in Obsidian")
    sp.add_argument("--save", action="store_true", help="Also trigger a DF quicksave before marking")

    sp = sub.add_parser("camera", help="Center visible Steam camera on (x,y,z)")
    sp.add_argument("x", type=int)
    sp.add_argument("y", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("--highlight", action="store_true")

    sp = sub.add_parser("follow", help="Lock camera on a unit ID (or --off)")
    sp.add_argument("unit_id", type=int, nargs="?", default=None)
    sp.add_argument("--off", action="store_true")

    sp = sub.add_parser("spectate", help="Enable/disable DFHack spectate live director")
    sp.add_argument("state", choices=["on", "off"])
    sp.add_argument("--auto-unpause", choices=["true", "false"], default=None)

    sp = sub.add_parser("setfps", help="Set simulation FPS cap")
    sp.add_argument("fps", type=int)

    sub.add_parser("save", help="Trigger non-blocking DF quicksave")

    # Digging & Building
    sp = sub.add_parser("dig", help="Designate digging/chopping/stairs/smoothing box")
    sp.add_argument("mode")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z1", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("z2", type=int)
    sp.add_argument("--priority", type=int, default=4)
    sp.add_argument("--warm", action="store_true")
    sp.add_argument("--damp", action="store_true")
    sp.add_argument("--dry-run", action="store_true")

    sp = sub.add_parser("cancel-dig", help="Clear dig designations in a 3D box")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z1", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("z2", type=int)

    sp = sub.add_parser("build", help="Place a workshop, farm, furniture, construction, trap, or bridge via buildingplan")
    sp.add_argument("kind")
    sp.add_argument("x", type=int)
    sp.add_argument("y", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("--w", type=int, default=None)
    sp.add_argument("--h", type=int, default=None)
    sp.add_argument("--do-now", action="store_true")
    sp.add_argument("--auto-order", action="store_true")
    sp.add_argument("--dry-run", action="store_true")

    sp = sub.add_parser("blueprint", help="Apply an inline quickfort CSV blueprint at (x,y,z)")
    sp.add_argument("mode", choices=["dig", "build", "place", "zone"])
    sp.add_argument("x", type=int)
    sp.add_argument("y", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("--file", default=None, help="Read CSV rows from a file")
    sp.add_argument("--row", action="append", default=[], help="Inline CSV row (repeatable)")
    sp.add_argument("--command", default="run", choices=["run", "orders", "undo"])
    sp.add_argument("--dry-run", action="store_true")

    sp = sub.add_parser("set-farm", help="Configure seasonal crops on a farm plot ID")
    sp.add_argument("building_id", type=int)
    sp.add_argument("--spring", default=None)
    sp.add_argument("--summer", default=None)
    sp.add_argument("--autumn", default=None)
    sp.add_argument("--winter", default=None)
    sp.add_argument("--all", dest="all_seasons", default=None)
    sp.add_argument("--exclude-autofarm", action="store_true")

    sp = sub.add_parser("deconstruct", help="Queue deconstruction of a building ID")
    sp.add_argument("building_id", type=int)

    sp = sub.add_parser("carve-track", help="Carve a native minecart track on stone floors/ramps along (x1,y1)-(x2,y2) at z")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("--corner", default="xy", choices=["xy", "yx"])
    sp.add_argument("--clear", action="store_true")
    sp.add_argument("--dry-run", action="store_true")

    sp = sub.add_parser("display-assign", help="Assign (or unassign) an item/artifact to a pedestal or display case natively")
    sp.add_argument("building_id", type=int)
    sp.add_argument("item_id", type=int)
    sp.add_argument("--unassign", action="store_true")

    # Stockpiles & Zones
    sp = sub.add_parser("stockpile", help="Create a stockpile box using a category or library/*.dfstock preset")
    sp.add_argument("preset")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("--name", default=None)
    sp.add_argument("--barrels", type=int, default=None)
    sp.add_argument("--bins", type=int, default=None)
    sp.add_argument("--wheelbarrows", type=int, default=None)

    sp = sub.add_parser("stockpile-config", help="Update name or container caps (barrels/bins/wheelbarrows) on a stockpile")
    sp.add_argument("building_id", type=int)
    sp.add_argument("--name", default=None)
    sp.add_argument("--barrels", type=int, default=None)
    sp.add_argument("--bins", type=int, default=None)
    sp.add_argument("--wheelbarrows", type=int, default=None)

    sp = sub.add_parser("zone", help="Create an activity zone (and optional tavern/hospital/temple/guildhall/library)")
    sp.add_argument("kind")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("--name", default=None)
    sp.add_argument("--location", default=None, choices=["tavern", "hospital", "temple", "library", "guildhall"])
    sp.add_argument("--allow", default=None, choices=["citizens", "residents", "visitors", "members"])
    sp.add_argument("--profession", default=None)

    sp = sub.add_parser("assign-pasture", help="Assign animals to a Pen/Pasture zone ID")
    sp.add_argument("zone_id", type=int)
    sp.add_argument("--filter", default="all_grazers")
    sp.add_argument("--unit-id", type=int, action="append", default=None)

    sp = sub.add_parser("assign-zone", help="Assign a citizen to an Office, Bedroom, Dining Hall, or Tomb zone ID")
    sp.add_argument("zone_id", type=int)
    sp.add_argument("unit_id", type=int)

    sp = sub.add_parser("rename", help="Native fair-play rename for zone, stockpile, location, squad, burrow, or unit_nickname (Dwarven/French)")
    sp.add_argument("target_type", choices=["zone", "stockpile", "location", "squad", "burrow", "unit_nickname"])
    sp.add_argument("target_id", type=int)
    sp.add_argument("name")

    sp = sub.add_parser("dwarf-words", help="Look up authentic Dwarven words from DF's built-in DWARF dictionary")
    sp.add_argument("words", nargs="+")

    # Management & Military
    sp = sub.add_parser("order-add", help="Queue a manager work order")
    sp.add_argument("job")
    sp.add_argument("--amount", type=int, default=5)
    sp.add_argument("--frequency", default="OneTime", choices=["OneTime", "Daily", "Monthly", "Seasonally", "Yearly"])
    sp.add_argument("--material", default=None)
    sp.add_argument("--item-type", default=None)
    sp.add_argument("--item-subtype", default=None)
    sp.add_argument("--reaction", default=None)

    sp = sub.add_parser("order-import", help="Import a DFHack orders library preset (e.g. library/basic)")
    sp.add_argument("preset")

    sp = sub.add_parser("order-cancel", help="Cancel a manager work order ID")
    sp.add_argument("order_id", type=int)

    sp = sub.add_parser("work-detail", help="List, configure, specialize, or assign/unassign native DF v53 Work Details")
    sp.add_argument("action", choices=["list", "assign", "unassign", "configure", "specialize"])
    sp.add_argument("--name", default=None, help="Work detail name (e.g. Miners, Forgerons d'Armes)")
    sp.add_argument("--unit-id", type=int, default=None)
    sp.add_argument("--mode", choices=["everybody", "nobody", "selected"], default=None)
    sp.add_argument("--labor", action="append", default=None, help="df.unit_labor name (repeatable for configure)")
    sp.add_argument("--icon", type=int, default=None)
    sp.add_argument("--min-adults", type=int, default=None)

    sp = sub.add_parser("workshop-job", help="Queue a direct task at a specific workshop ID")
    sp.add_argument("workshop_id", type=int)
    sp.add_argument("job")
    sp.add_argument("--count", type=int, default=1)
    sp.add_argument("--repeat", action="store_true")
    sp.add_argument("--do-now", action="store_true")

    sp = sub.add_parser("appoint-noble", help="Appoint a dwarf (or 'best') to a noble role")
    sp.add_argument("role")
    sp.add_argument("--unit-id", default="best")

    sp = sub.add_parser("pull-lever", help="Queue a dwarf to pull a lever ID")
    sp.add_argument("lever_id", type=int)
    sp.add_argument("--normal-priority", action="store_true")

    sp = sub.add_parser("link-lever", help="Queue a mechanic job to link a lever or pressure plate to a target building")
    sp.add_argument("lever_id", type=int)
    sp.add_argument("target_id", type=int)
    sp.add_argument("--urgent", action="store_true")

    sp = sub.add_parser("building-config", help="Configure a PressurePlate, TrackStop, SiegeEngine (BoltThrower/Ballista/Catapult), or Hive")
    sp.add_argument("building_id", type=int)
    sp.add_argument("--citizens", choices=["true", "false"], default=None)
    sp.add_argument("--units", choices=["true", "false"], default=None)
    sp.add_argument("--water", choices=["true", "false"], default=None)
    sp.add_argument("--magma", choices=["true", "false"], default=None)
    sp.add_argument("--track", choices=["true", "false"], default=None)
    sp.add_argument("--resets", choices=["true", "false"], default=None)
    sp.add_argument("--unit-min", type=int, default=None)
    sp.add_argument("--unit-max", type=int, default=None)
    sp.add_argument("--water-min", type=int, default=None)
    sp.add_argument("--water-max", type=int, default=None)
    sp.add_argument("--magma-min", type=int, default=None)
    sp.add_argument("--magma-max", type=int, default=None)
    sp.add_argument("--friction", type=int, default=None)
    sp.add_argument("--dump-dir", choices=["none", "north", "south", "east", "west"], default=None)
    sp.add_argument("--siege-action", choices=["not_in_use", "keep_loaded", "prepare_to_fire", "fire_at_will", "practice_fire"], default=None)
    sp.add_argument("--facing", choices=["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"], default=None)
    sp.add_argument("--do-install", choices=["true", "false"], default=None)
    sp.add_argument("--do-gather", choices=["true", "false"], default=None)

    sp = sub.add_parser("animal-train", help="List trainable animals or assign tame/war/hunting training natively")
    sp.add_argument("action", choices=["list", "tame", "war", "hunting", "clear"])
    sp.add_argument("--unit-id", type=int, default=None)
    sp.add_argument("--trainer-id", type=int, default=None)

    sp = sub.add_parser("minecart-route", help="Manage native minecart hauling routes, stops, stockpile links, and vehicles")
    sp.add_argument("action", choices=["list", "create", "add_stop", "link_stockpile", "assign_vehicle", "delete"])
    sp.add_argument("--route-id", type=int, default=None)
    sp.add_argument("--name", default=None)
    sp.add_argument("--x", type=int, default=None)
    sp.add_argument("--y", type=int, default=None)
    sp.add_argument("--z", type=int, default=None)
    sp.add_argument("--stop-id", type=int, default=None)
    sp.add_argument("--stockpile-id", type=int, default=None)
    sp.add_argument("--mode", choices=["take", "give"], default=None)
    sp.add_argument("--vehicle-id", type=int, default=None)

    sp = sub.add_parser("automation", help="Enable starter DFHack QoL preset or toggle a plugin")
    sp.add_argument("--preset", choices=["starter", "starter_spectate"], default=None)
    sp.add_argument("--plugin", default=None)
    sp.add_argument("--enable", action="store_true")
    sp.add_argument("--disable", action="store_true")

    sp = sub.add_parser("burrow-box", help="Add/remove/clear tiles in a named burrow")
    sp.add_argument("name")
    sp.add_argument("x1", type=int)
    sp.add_argument("y1", type=int)
    sp.add_argument("z1", type=int)
    sp.add_argument("x2", type=int)
    sp.add_argument("y2", type=int)
    sp.add_argument("z2", type=int)
    sp.add_argument("--mode", default="add", choices=["add", "remove", "clear"])

    sp = sub.add_parser("civ-alert", help="Manage civilian emergency alert")
    sp.add_argument("action", choices=["sound", "clear", "add_burrow", "remove_burrow"])
    sp.add_argument("--burrow", default=None)

    sp = sub.add_parser("squad-create", help="Create a military squad with a leader unit ID")
    sp.add_argument("name")
    sp.add_argument("leader_unit_id", type=int)

    sp = sub.add_parser("squad-assign", help="Add/remove a unit from a squad")
    sp.add_argument("squad_id", type=int)
    sp.add_argument("unit_id", type=int)
    sp.add_argument("--remove", action="store_true")

    sp = sub.add_parser("squad-order", help="Issue move/kill/patrol/defend_burrow/train/cancel order to a squad")
    sp.add_argument("squad_id", type=int)
    sp.add_argument("order", choices=["move", "kill", "patrol", "defend_burrow", "train", "cancel"])
    sp.add_argument("--x", type=int, default=None)
    sp.add_argument("--y", type=int, default=None)
    sp.add_argument("--z", type=int, default=None)
    sp.add_argument("--target", type=int, action="append", default=None)
    sp.add_argument("--route-id", type=int, default=None)
    sp.add_argument("--burrow", default=None)

    sp = sub.add_parser("patrol-route", help="Create, list, or delete native military patrol routes for watchtowers and ramparts")
    sp.add_argument("action", choices=["list", "create", "delete"])
    sp.add_argument("--name", default=None)
    sp.add_argument("--point", action="append", default=None, help="Waypoint 'x,y,z' (repeatable, >= 2 for create)")
    sp.add_argument("--route-id", type=int, default=None)

    sp = sub.add_parser("squad-mission", help="Fair-play off-map military expeditions (status/reports/send/recall)")
    sp.add_argument("action", choices=["status", "reports", "send", "recall"])
    sp.add_argument("--squad-id", type=int, action="append", default=None, help="Squad ID (repeatable for multi-squad missions)")
    sp.add_argument("--site-id", type=int, default=None, help="Target world site ID from world-sites")
    sp.add_argument(
        "--mission",
        choices=["recon", "raid", "pillage", "raze", "steal_livestock", "demand_tribute", "demand_tribute_ongoing", "conquer", "free_captives"],
        default=None,
    )
    sp.add_argument("--steal-livestock", action="store_true")
    sp.add_argument("--free-captives", action="store_true")
    sp.add_argument("--take-artifacts", action="store_true")
    sp.add_argument("--limit", type=int, default=15)

    sp = sub.add_parser("world-sites", help="Fair-play World Map recon: nearby sites sorted by distance & active squad missions")
    sp.add_argument("--race", default=None, help="Filter by LAIR, GOBLIN, ELF, HUMAN, DWARF, or RUIN")
    sp.add_argument("--max-dist", type=float, default=None, help="Maximum world-tile distance from fortress")
    sp.add_argument("--limit", type=int, default=25)

    # Trade Depot & Caravans
    sub.add_parser("trade-status", help="List active caravans, depot goods, and pending haul jobs")

    sp = sub.add_parser("trade-broker", help="Request or release broker at the Trade Depot (locks Broker-Only by default)")
    sp.add_argument("--cancel", action="store_true")
    sp.add_argument("--anyone", action="store_true", help="Allow any adult citizen to trade instead of Broker-Only")

    sp = sub.add_parser("trade-bring", help="Mark fortress goods to be hauled to the Trade Depot (native BringItemToDepot)")
    sp.add_argument("--filter", default="crafts", choices=["crafts", "gems", "goblets", "bins", "all_trade_goods"])
    sp.add_argument("--limit", type=int, default=20)
    sp.add_argument("--item-id", type=int, action="append", default=None)
    sp.add_argument("--no-broker", action="store_true")

    sp = sub.add_parser("trade-execute", help="Execute a fair-play trade at the Trade Depot (requires trader physically present & >=25%% merchant profit)")
    sp.add_argument("--buy", type=int, action="append", required=True)
    sp.add_argument("--sell", type=int, action="append", required=True)

    # Governance: Petitions, Diplomacy, Nobles/Mandates & Justice
    sp = sub.add_parser("petitions", help="List, accept, or reject pending fortress petitions (temples, guildhalls, residency)")
    sp.add_argument("action", nargs="?", default="list", choices=["list", "accept", "reject"])
    sp.add_argument("--agreement-id", type=int, default=None)

    sub.add_parser("diplomacy", help="Inspect civilization diplomacy (wars, allies, tribute, diplomats, meetings, caravans)")
    sub.add_parser("nobles", help="Inspect noble positions, room/furniture requirements, and active mandates/export bans")

    sp = sub.add_parser("justice", help="Inspect fair-play justice cases, law officers, dungeon capacity, interrogations, or convict")
    sp.add_argument("action", nargs="?", default="status", choices=["status", "convict"])
    sp.add_argument("--crime-id", type=int, default=None)
    sp.add_argument("--unit-id", type=int, default=None)

    # Full DF v53.18 Extended Completeness (Military, Economy, Society & Governance)
    # Every extended command supports optional action + ergonomic flags + --params JSON for full Lua schema access.
    _EXT_COMMANDS = [
        ("barracks-assign", "barracks_assign", "list", "Link/unlink Barracks or ArcheryRange zones to squads (train/sleep/indiv_eq/squad_eq)"),
        ("squad-uniform", "squad_uniform", "get", "Inspect/configure squad uniforms, presets, templates, supplies, and equipment refresh"),
        ("squad-ammo", "squad_ammo", "get", "Inspect/configure squad or hunter ammunition (combat/training bolts & material)"),
        ("squad-schedule", "squad_schedule", "get", "Inspect/configure squad monthly schedules, routines, sleep/uniform modes"),
        ("archery-config", "archery_target_config", "list", "Inspect/set ArcheryRange shooting direction (north/south/east/west)"),
        ("siege-link", "siege_link", "list", "Inspect/batch-configure siege engines & link ammo stockpiles/workshops"),
        ("burrow-manage", "burrow_manage", "list", "List burrows with tile counts, assign/unassign citizens, toggle flags, or delete"),
        ("door-lock", "door_lock", "list", "List or natively lock/unlock doors and hatches (single ID, IDs, or 3D box)"),
        ("war-animal", "war_animal_assign", "list", "List or assign/unassign war & hunting animals to citizens/soldiers"),
        ("standing-orders", "standing_orders", "get", "Inspect/set all 37 vanilla Standing Orders, chores, reserved containers & traffic costs"),
        ("workshop-config", "workshop_config", "get", "Inspect/configure workshop/furnace skill limits, workers, orders cap & stockpile links"),
        ("workshop-jobs", "workshop_jobs", "list", "List/suspend/unsuspend/do_now/repeat/promote/demote/cancel live building jobs"),
        ("stockpile-link", "stockpile_link", "list", "List/link/unlink stockpile & workshop reciprocal routes and take-from-links-only"),
        ("stockpile-filter", "stockpile_filter", "list_presets", "Inspect/edit stockpile filters, categories, qualities, or import/export presets"),
        ("kitchen-config", "kitchen_config", "list", "Inspect/toggle kitchen cook/brew permissions or apply ban-cooking presets"),
        ("stone-config", "stone_config", "list", "Inspect/toggle economic stone (flux/ore/coal/gypsum/obsidian) masonry restrictions"),
        ("item-action", "item_action", "search", "Fair-play item search, forbid/dump/melt by ID or box, and strip_cage for caged hostiles"),
        ("animal-action", "animal_action", "list", "List livestock or toggle native butcher (slaughter), geld, and adoptable flags"),
        ("machine-control", "machine_control", None, "Native ScrewPump manual-pump and Rollers speed/direction controls"),
        ("order-config", "order_config", "list", "Inspect/edit manager orders and attach item/order dependency conditions"),
        ("bookkeeper-config", "bookkeeper_config", "get", "Inspect/set Bookkeeper stock-counting precision level"),
        ("cage-assign", "cage_assign", "list", "Assign/unassign animals or prisoners to non-dungeon built Cages and Restraints/Chains"),
        ("location-config", "location_config", "list", "Configure Tavern/Temple/Library/Hospital/Guildhall (deity/profession/admission/targets/occupations/priests)"),
        ("assign-pit", "assign_pit", "list", "Configure Pit/Pond zones and assign caged enemies/animals to drop into pits"),
        ("zone-config", "zone_config", "list", "Configure zone active toggle, unassign owner, Tomb/PlantGathering/Archery/Barracks flags"),
        ("justice-ext", "justice_ext", "noble_demands", "Noble room/furniture demands, Fortress Guard squad binding, punishments & interrogation status"),
        ("diplomacy-ext", "diplomacy_ext", "status", "Trade agreements, elf tree quotas, barony/mountainhome elevation & Citizenship petition acceptance"),
    ]
    for cli_name, _, default_act, help_txt in _EXT_COMMANDS:
        sp = sub.add_parser(cli_name, help=help_txt)
        if default_act is not None:
            sp.add_argument("action", nargs="?", default=default_act, help=f"Sub-action (default: {default_act})")
        sp.add_argument("--params", default=None, help="JSON object of parameters passed directly to the DFHack bridge")
        sp.add_argument("--id", type=int, default=None, dest="target_id", help="Primary ID (building_id/squad_id/location_id/zone_id/order_id/unit_id)")
        sp.add_argument("--squad-id", type=int, default=None)
        sp.add_argument("--zone-id", type=int, default=None)
        sp.add_argument("--building-id", type=int, default=None)
        sp.add_argument("--unit-id", type=int, default=None)
        sp.add_argument("--location-id", type=int, default=None)
        sp.add_argument("--order-id", type=int, default=None)
        sp.add_argument("--name", default=None)

    sub.add_parser("military-overview", help="Complete fair-play military & defense tactical dashboard")
    sub.add_parser("power-status", help="Inspect all mechanical power networks (produced vs needed power, waterwheels, windmills, pumps)")
    sub.add_parser("hospital-status", help="Fair-play hospital supply inventory vs targets, doctors & patient treatment queue")

    sp = sub.add_parser("squad-set-leader", help="Promote or replace a squad's slot-0 captain natively")
    sp.add_argument("squad_id", type=int)
    sp.add_argument("unit_id", type=int)
    sp.add_argument("--remove-old", action="store_true")

    sp = sub.add_parser("squad-disband", help="Cleanly disband an on-map squad and scrub barracks/equipment references")
    sp.add_argument("squad_id", type=int)
    sp.add_argument("--keep-captain", action="store_true")

    # Raw escape hatches
    sp = sub.add_parser("lua", help="Execute raw Lua inside DFHack")
    sp.add_argument("code")

    sp = sub.add_parser("cmd", help="Execute any raw DFHack command")
    sp.add_argument("dfhack_cmd")
    sp.add_argument("dfhack_args", nargs="*")

    # Local Journal & Self-Improvement Lessons
    sp = sub.add_parser("journal-add", help="Append a narrative/strategic note to state/fortress_journal.jsonl")
    sp.add_argument("text")
    sp.add_argument("--fort", default="")
    sp.add_argument("--kind", default="decision")

    sp = sub.add_parser("journal-tail", help="Show recent fortress journal entries")
    sp.add_argument("--limit", type=int, default=20)

    sp = sub.add_parser("lesson-add", help="Record an error/fix lesson into state/lessons.json")
    sp.add_argument("--action", required=True)
    sp.add_argument("--symptom", required=True)
    sp.add_argument("--root-cause", required=True)
    sp.add_argument("--fix", required=True)
    sp.add_argument("--error-code", default="")
    sp.add_argument("--fort", default="")
    sp.add_argument("--bridge-patch", action="store_true")

    sub.add_parser("lessons", help="List recorded self-improvement lessons")

    sp = sub.add_parser("rules", help="List modular conditional rules (or evaluate active rules live with --active)")
    sp.add_argument("--active", action="store_true", help="Connect to DF and show only rules woken up right now")

    sp = sub.add_parser("rule-add", help="Add or update a modular conditional rule in rules/contextual_triggers.json")
    sp.add_argument("--id", required=True, dest="rule_id")
    sp.add_argument("--category", required=True)
    sp.add_argument("--when", required=True, help="JSON dict of trigger conditions (e.g. '{\"moody_gt\": 0}')")
    sp.add_argument("--rule", required=True, help="Concise actionable rule text")

    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    # Local-only commands (no RPC needed unless install live-reloads)
    if args.cmd == "install":
        res = install_script_path(df_dir=args.df_dir, reload_live=not args.no_reload)
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "launch":
        res = launch_df(df_dir=args.df_dir, wait_seconds=args.wait, stay_alive=args.stay_alive)
        if not args.stay_alive:
            print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "show-window":
        res = ensure_window_visible(bring_to_front=args.focus)
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "backup-saves":
        res = backup_saves(label=args.label)
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "journal-add":
        rec = append_journal({"kind": args.kind, "fort": args.fort, "text": args.text})
        print(json.dumps(rec, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "journal-tail":
        print(json.dumps(read_journal(limit=args.limit), indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "lesson-add":
        rec = record_lesson(
            action=args.action,
            symptom=args.symptom,
            root_cause=args.root_cause,
            fix_applied=args.fix,
            error_code=args.error_code,
            fort=args.fort,
            bridge_patch_needed=args.bridge_patch,
        )
        print(json.dumps(rec, indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "lessons":
        print(json.dumps(load_lessons(), indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "rules" and not args.active:
        print(json.dumps(load_triggers(), indent=2, ensure_ascii=False))
        return 0
    if args.cmd == "rule-add":
        when_obj = json.loads(args.when)
        res = add_or_update_trigger(
            rule_id=args.rule_id,
            category=args.category,
            when=when_obj,
            rule=args.rule,
        )
        print(json.dumps(res, indent=2, ensure_ascii=False))
        return 0

    try:
        with DFAgentClient(host=args.host, port=args.port, timeout=args.timeout) as client:
            if args.cmd == "reload":
                _print_result(client.reload(), True)
            elif args.cmd == "status":
                _print_result(client.status(), args.as_json, formatters.format_status)
            elif args.cmd == "feed":
                st = client.status()
                fkey = fortress_key(st["data"])
                since = args.since_id if args.since_id is not None else load_cursor(fkey)
                res = client.feed(
                    since_id=since,
                    limit=args.limit,
                    include_combat=not args.no_combat,
                    include_cancellations=not args.no_cancellations,
                )
                if not args.no_cursor:
                    next_id = int(res["data"]["next_since_id"])
                    if next_id > since:
                        save_cursor(fkey, next_id)
                _print_result(res, args.as_json, formatters.format_feed)
            elif args.cmd == "alerts":
                _print_result(client.alerts(), True)
            elif args.cmd == "combat-log":
                _print_result(
                    client.combat_log(
                        action=args.action,
                        unit_id=args.unit_id,
                        since_id=args.since_id,
                        since_year=args.since_year,
                        since_month=args.since_month,
                        limit=args.limit,
                    ),
                    True,
                    action="combat-log",
                )
            elif args.cmd == "units":
                _print_result(client.units(group=args.group), args.as_json, formatters.format_units)
            elif args.cmd == "unit-detail":
                _print_result(client.unit_detail(args.unit_id), True, action="unit-detail")
            elif args.cmd == "lore":
                _print_result(client.lore(top=args.top), args.as_json, formatters.format_lore, action="lore")
            elif args.cmd == "rules":
                st = client.status()
                ft = client.fort()
                un = client.units(group="livestock")
                d = st["data"]
                m = st["meta"]
                due = False
                if d.get("fortress_mode") and m.get("year") is not None and m.get("month") is not None:
                    due, _ = is_chronicle_due(fortress_key(d), int(m["year"]), int(m["month"]))
                ctx = build_context(
                    status_data=d,
                    meta=m,
                    fort_data=ft["data"],
                    units_data=un["data"],
                    chronicle_due=due,
                )
                matched = match_triggers(ctx)
                if args.as_json:
                    print(json.dumps({"context": ctx, "triggered_rules": matched}, indent=2, ensure_ascii=False))
                else:
                    print(format_triggers_block(matched, english_names=ctx.get("english_names")) or "No contextual rules woken up right now.")
            elif args.cmd == "threats":
                _print_result(client.threats(), True)
            elif args.cmd == "moods":
                _print_result(client.moods(), True)
            elif args.cmd == "stocks":
                _print_result(client.stocks(), args.as_json, formatters.format_stocks)
            elif args.cmd == "fort":
                _print_result(client.fort(), args.as_json, formatters.format_fort)
            elif args.cmd == "map-overview":
                _print_result(client.map_overview(), args.as_json, formatters.format_map_overview)
            elif args.cmd == "geology":
                _print_result(
                    client.geology(x=args.x, y=args.y, z=args.z, radius=args.radius, z_span=args.z_span),
                    args.as_json,
                    formatters.format_geology,
                )
            elif args.cmd == "slice":
                _print_result(
                    client.slice(
                        args.z,
                        cx=args.cx, cy=args.cy, w=args.w, h=args.h,
                        x1=args.x1, y1=args.y1, x2=args.x2, y2=args.y2,
                    ),
                    args.as_json,
                    formatters.format_slice,
                )
            elif args.cmd == "pathable":
                _print_result(client.pathable(args.x1, args.y1, args.z1, args.x2, args.y2, args.z2), True)
            elif args.cmd == "pause":
                _print_result(client.pause(), True)
            elif args.cmd == "unpause":
                _print_result(client.unpause(), True)
            elif args.cmd == "run-ticks":
                _print_result(client.run_ticks(args.ticks), True)
            elif args.cmd == "watch":
                res = run_watch_loop(
                    client,
                    seconds=args.seconds,
                    max_ticks=args.max_ticks,
                    poll_interval=args.poll,
                    pause_at_end=not args.leave_running,
                    pause_on_crisis=not args.no_crisis_pause,
                    enable_spectate=args.spectate,
                    combat_fps=args.combat_fps,
                    stop_on_month_change=not args.no_month_stop,
                    auto_save_on_month=not args.no_month_autosave,
                )
                print(json.dumps(res, indent=2, ensure_ascii=False))
            elif args.cmd == "wait":
                res = run_wait_loop(
                    client,
                    poll_interval=args.poll,
                    max_seconds=args.max_seconds,
                    unpause_on_start=not args.no_unpause,
                    pause_on_alert=not args.no_pause_on_alert,
                    configure_alerts=not args.no_configure_alerts,
                    enable_spectate=args.spectate,
                    combat_fps=args.combat_fps,
                    wake_on_month=not args.no_month,
                    auto_save_on_month=not args.no_month_autosave,
                    pause_on_month=args.pause_on_month,
                    update_cursor=not args.no_cursor,
                )
                _print_result(res, args.as_json, formatters.format_wait)
            elif args.cmd == "pause-alerts":
                _print_result(client.pause_alerts(preset=args.preset), True)
            elif args.cmd == "chronicle-mark":
                if args.save:
                    client.save()
                st = client.status()
                fkey = fortress_key(st["data"])
                year = int(st["meta"]["year"])
                month = int(st["meta"]["month"])
                rec = save_chronicle_ym(fkey, year, month)
                print(json.dumps({"ok": True, "fortress_key": fkey, "marked": rec, "saved": bool(args.save)}, indent=2, ensure_ascii=False))
            elif args.cmd == "camera":
                _print_result(client.camera(args.x, args.y, args.z, highlight=args.highlight), True)
            elif args.cmd == "follow":
                _print_result(client.follow(unit_id=args.unit_id, off=args.off), True)
            elif args.cmd == "spectate":
                auto_unpause = None if args.auto_unpause is None else (args.auto_unpause == "true")
                _print_result(client.spectate(args.state == "on", auto_unpause=auto_unpause), True)
            elif args.cmd == "setfps":
                _print_result(client.setfps(args.fps), True)
            elif args.cmd == "save":
                _print_result(client.save(), True)
            elif args.cmd == "dig":
                _print_result(
                    client.dig(
                        args.mode, args.x1, args.y1, args.z1, args.x2, args.y2, args.z2,
                        priority=args.priority, warm=args.warm, damp=args.damp, dry_run=args.dry_run,
                    ),
                    True,
                    action="dig",
                )
            elif args.cmd == "cancel-dig":
                _print_result(client.cancel_dig(args.x1, args.y1, args.z1, args.x2, args.y2, args.z2), True)
            elif args.cmd == "build":
                _print_result(
                    client.build(
                        args.kind, args.x, args.y, args.z,
                        w=args.w, h=args.h, do_now=args.do_now, auto_order=args.auto_order, dry_run=args.dry_run,
                    ),
                    True,
                )
            elif args.cmd == "blueprint":
                rows = list(args.row)
                if args.file:
                    rows.extend(Path(args.file).read_text(encoding="utf-8").splitlines())
                _print_result(
                    client.blueprint(args.mode, args.x, args.y, args.z, rows, command=args.command, dry_run=args.dry_run),
                    True,
                )
            elif args.cmd == "set-farm":
                crops: dict[str, str] = {}
                if args.all_seasons:
                    crops = {s: args.all_seasons for s in ("spring", "summer", "autumn", "winter")}
                for s in ("spring", "summer", "autumn", "winter"):
                    val = getattr(args, s)
                    if val is not None:
                        crops[s] = val
                _print_result(client.set_farm(args.building_id, crops, exclude_autofarm=args.exclude_autofarm), True)
            elif args.cmd == "deconstruct":
                _print_result(client.deconstruct(args.building_id), True)
            elif args.cmd == "carve-track":
                _print_result(
                    client.carve_track(
                        args.z,
                        x1=args.x1, y1=args.y1, x2=args.x2, y2=args.y2,
                        corner=args.corner, clear=args.clear, dry_run=args.dry_run,
                    ),
                    True,
                )
            elif args.cmd == "display-assign":
                _print_result(client.display_assign(args.building_id, args.item_id, unassign=args.unassign), True)
            elif args.cmd == "stockpile":
                _print_result(
                    client.stockpile(
                        args.preset, args.x1, args.y1, args.z, args.x2, args.y2,
                        name=args.name, max_barrels=args.barrels, max_bins=args.bins, max_wheelbarrows=args.wheelbarrows,
                    ),
                    True,
                    action="stockpile",
                )
            elif args.cmd == "stockpile-config":
                _print_result(
                    client.stockpile_config(
                        args.building_id,
                        name=args.name, max_barrels=args.barrels, max_bins=args.bins, max_wheelbarrows=args.wheelbarrows,
                    ),
                    True,
                    action="stockpile-config",
                )
            elif args.cmd == "zone":
                loc: dict[str, Any] | None = None
                if args.location:
                    loc = {"type": args.location}
                    if args.allow:
                        loc["allow"] = args.allow
                    if args.profession:
                        loc["profession"] = args.profession
                _print_result(
                    client.zone(args.kind, args.x1, args.y1, args.z, args.x2, args.y2, name=args.name, location=loc),
                    True,
                    action="zone",
                )
            elif args.cmd == "assign-pasture":
                _print_result(
                    client.assign_pasture(args.zone_id, filter_mode=args.filter, unit_ids=args.unit_id),
                    True,
                    action="assign-pasture",
                )
            elif args.cmd == "assign-zone":
                _print_result(client.assign_zone(args.zone_id, args.unit_id), True)
            elif args.cmd == "rename":
                _print_result(client.rename(args.target_type, args.target_id, args.name), True, action="rename")
            elif args.cmd == "dwarf-words":
                _print_result(client.dwarf_words(args.words), True)
            elif args.cmd == "order-add":
                _print_result(
                    client.order_add(
                        args.job, args.amount,
                        frequency=args.frequency, material=args.material,
                        item_type=args.item_type, item_subtype=args.item_subtype, reaction=args.reaction,
                    ),
                    True,
                    action="order-add",
                )
            elif args.cmd == "order-import":
                _print_result(client.order_import(args.preset), True)
            elif args.cmd == "order-cancel":
                _print_result(client.order_cancel(args.order_id), True)
            elif args.cmd == "work-detail":
                _print_result(
                    client.work_detail(
                        args.action,
                        name=args.name,
                        unit_id=args.unit_id,
                        mode=args.mode,
                        labors=args.labor,
                        icon=args.icon,
                        min_adults=args.min_adults,
                    ),
                    True,
                    action="work_detail",
                )
            elif args.cmd == "workshop-job":
                _print_result(
                    client.workshop_job(args.workshop_id, args.job, count=args.count, repeat=args.repeat, do_now=args.do_now),
                    True,
                )
            elif args.cmd == "appoint-noble":
                uid: int | str = args.unit_id
                if uid != "best":
                    uid = int(uid)
                _print_result(client.appoint_noble(args.role, unit_id=uid), True)
            elif args.cmd == "pull-lever":
                _print_result(client.pull_lever(args.lever_id, urgent=not args.normal_priority), True)
            elif args.cmd == "link-lever":
                _print_result(client.link_lever(args.lever_id, args.target_id, urgent=args.urgent), True)
            elif args.cmd == "building-config":
                def _opt_bool(val: str | None) -> bool | None:
                    return None if val is None else (val == "true")
                _print_result(
                    client.building_config(
                        args.building_id,
                        citizens=_opt_bool(args.citizens),
                        units=_opt_bool(args.units),
                        water=_opt_bool(args.water),
                        magma=_opt_bool(args.magma),
                        track=_opt_bool(args.track),
                        resets=_opt_bool(args.resets),
                        unit_min=args.unit_min,
                        unit_max=args.unit_max,
                        water_min=args.water_min,
                        water_max=args.water_max,
                        magma_min=args.magma_min,
                        magma_max=args.magma_max,
                        friction=args.friction,
                        dump_dir=args.dump_dir,
                        siege_action=args.siege_action,
                        facing=args.facing,
                        do_install=_opt_bool(args.do_install),
                        do_gather=_opt_bool(args.do_gather),
                    ),
                    True,
                )
            elif args.cmd == "animal-train":
                _print_result(
                    client.animal_train(args.action, unit_id=args.unit_id, trainer_id=args.trainer_id),
                    True,
                )
            elif args.cmd == "minecart-route":
                _print_result(
                    client.minecart_route(
                        args.action,
                        route_id=args.route_id,
                        name=args.name,
                        x=args.x,
                        y=args.y,
                        z=args.z,
                        stop_id=args.stop_id,
                        stockpile_id=args.stockpile_id,
                        mode=args.mode,
                        vehicle_id=args.vehicle_id,
                    ),
                    True,
                    action="minecart-route" if args.action == "create" else None,
                )
            elif args.cmd == "automation":
                if args.preset:
                    _print_result(client.automation(preset=args.preset), True)
                elif args.plugin and (args.enable or args.disable):
                    _print_result(client.automation(plugin=args.plugin, enable=args.enable), True)
                else:
                    parser.error("automation requires --preset OR (--plugin with --enable/--disable)")
            elif args.cmd == "burrow-box":
                _print_result(
                    client.burrow_box(args.name, args.x1, args.y1, args.z1, args.x2, args.y2, args.z2, mode=args.mode),
                    True,
                    action="burrow-box",
                )
            elif args.cmd == "civ-alert":
                _print_result(client.civ_alert(args.action, burrow_name=args.burrow), True)
            elif args.cmd == "squad-create":
                _print_result(client.squad_create(args.name, args.leader_unit_id), True, action="squad-create")
            elif args.cmd == "squad-assign":
                _print_result(client.squad_assign(args.squad_id, args.unit_id, action="remove" if args.remove else "add"), True)
            elif args.cmd == "squad-order":
                pos = {"x": args.x, "y": args.y, "z": args.z} if args.x is not None else None
                _print_result(
                    client.squad_order(
                        args.squad_id,
                        args.order,
                        pos=pos,
                        target_unit_ids=args.target,
                        route_id=args.route_id,
                        burrow_name=args.burrow,
                    ),
                    True,
                )
            elif args.cmd == "patrol-route":
                pts = None
                if args.point:
                    pts = []
                    for raw_pt in args.point:
                        parts = [int(p.strip()) for p in raw_pt.split(",")]
                        if len(parts) != 3:
                            parser.error(f"Invalid --point '{raw_pt}': expected x,y,z")
                        pts.append({"x": parts[0], "y": parts[1], "z": parts[2]})
                _print_result(
                    client.patrol_route(args.action, name=args.name, points=pts, route_id=args.route_id),
                    True,
                    action="patrol-route" if args.action == "create" else None,
                )
            elif args.cmd == "squad-mission":
                sids = args.squad_id or []
                _print_result(
                    client.squad_mission(
                        args.action,
                        squad_id=sids[0] if len(sids) == 1 else None,
                        squad_ids=sids if len(sids) > 1 else None,
                        site_id=args.site_id,
                        mission=args.mission,
                        steal_livestock=args.steal_livestock,
                        free_captives=args.free_captives,
                        take_artifacts=args.take_artifacts,
                        limit=args.limit,
                    ),
                    True,
                    action="squad-mission",
                )
            elif args.cmd == "world-sites":
                _print_result(client.world_sites(race=args.race, max_dist=args.max_dist, limit=args.limit), True)
            elif args.cmd == "trade-status":
                _print_result(client.trade_status(), True, action="trade-status")
            elif args.cmd == "trade-broker":
                _print_result(client.trade_broker(request=not args.cancel, anyone=bool(args.anyone)), True, action="trade-broker")
            elif args.cmd == "trade-bring":
                _print_result(
                    client.trade_bring(
                        filter_mode=args.filter,
                        limit=args.limit,
                        item_ids=args.item_id,
                        request_broker=not args.no_broker,
                    ),
                    True,
                    action="trade-bring",
                )
            elif args.cmd == "trade-execute":
                _print_result(client.trade_execute(args.buy, args.sell), True, action="trade-execute")
            elif args.cmd == "petitions":
                _print_result(client.petitions(args.action, agreement_id=args.agreement_id), True, action="petitions")
            elif args.cmd == "diplomacy":
                _print_result(client.diplomacy(), True, action="diplomacy")
            elif args.cmd == "nobles":
                _print_result(client.nobles(), True, action="nobles")
            elif args.cmd == "justice":
                _print_result(client.justice(args.action, crime_id=args.crime_id, unit_id=args.unit_id), True, action="justice")
            elif args.cmd == "military-overview":
                _print_result(client.military_overview(), True)
            elif args.cmd == "power-status":
                _print_result(client.power_status(), True)
            elif args.cmd == "hospital-status":
                _print_result(client.hospital_status(), True)
            elif args.cmd == "squad-set-leader":
                _print_result(client.squad_set_leader(args.squad_id, args.unit_id, keep_old_leader=not args.remove_old), True)
            elif args.cmd == "squad-disband":
                _print_result(client.squad_disband(args.squad_id, vacate_captain=not args.keep_captain), True)
            elif args.cmd in {
                "barracks-assign", "squad-uniform", "squad-ammo", "squad-schedule",
                "archery-config", "siege-link", "burrow-manage", "door-lock", "war-animal",
                "standing-orders", "workshop-config", "workshop-jobs", "stockpile-link",
                "stockpile-filter", "kitchen-config", "stone-config", "item-action",
                "animal-action", "machine-control", "order-config", "bookkeeper-config",
                "cage-assign", "location-config", "assign-pit", "zone-config",
                "justice-ext", "diplomacy-ext",
            }:
                _BRIDGE_MAP = {
                    "archery-config": "archery_target_config",
                    "war-animal": "war_animal_assign",
                }
                bridge_action = _BRIDGE_MAP.get(args.cmd, args.cmd.replace("-", "_"))
                payload: dict[str, Any] = {}
                if getattr(args, "params", None):
                    parsed = json.loads(args.params)
                    if not isinstance(parsed, dict):
                        parser.error("--params must decode to a JSON object")
                    payload.update(parsed)
                if hasattr(args, "action") and args.action is not None and "action" not in payload:
                    payload["action"] = args.action
                for flag_name in ("squad_id", "zone_id", "building_id", "unit_id", "location_id", "order_id", "name"):
                    val = getattr(args, flag_name, None)
                    if val is not None and flag_name not in payload:
                        payload[flag_name] = val
                if getattr(args, "target_id", None) is not None:
                    # Map generic --id to the primary ID field of the target bridge action
                    _PRIMARY_ID = {
                        "location_config": "location_id",
                        "order_config": "order_id",
                        "assign_pit": "zone_id",
                        "zone_config": "zone_id",
                        "barracks_assign": "zone_id",
                        "squad_uniform": "squad_id",
                        "squad_ammo": "squad_id",
                        "squad_schedule": "squad_id",
                        "animal_action": "unit_id",
                    }
                    id_key = _PRIMARY_ID.get(bridge_action, "building_id")
                    if id_key not in payload:
                        payload[id_key] = args.target_id
                _print_result(client.call(bridge_action, payload), True, action=args.cmd)
            elif args.cmd == "lua":
                _print_result(client.lua(args.code), True)
            elif args.cmd == "cmd":
                _print_result(client.cmd(args.dfhack_cmd, args.dfhack_args), True)
    except DFAgentError as exc:
        err_payload = {"ok": False, "error_code": exc.code, "error": exc.message, "details": exc.details}
        print(json.dumps(err_payload, indent=2, ensure_ascii=False), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
