# Dwarf Fortress Steam Edition — Autonomous AI Agent Bridge

A zero-dependency, Fail-Fast **Python + DFHack Lua** toolkit that lets an autonomous AI agent observe, command, and play **Dwarf Fortress Steam Edition (v53.18+ with DFHack 53.18-r1+)** in real time inside the visible Steam window—so you can watch your dwarves carry out live orders and weave emergent stories.

## Why This Architecture?

- **Zero MCP Context Overhead:** Exposed as a crisp CLI (`df_cli.py`) + importable Python client (`df_agent`) rather than registering dozens of heavy MCP tool schemas in every prompt.
- **Zero External Dependencies:** Pure Python stdlib (`socket`, `struct`, `json`) speaking DFHack's native TCP Protobuf RPC protocol on `127.0.0.1:5000` (`RunCommand` ID `1`), achieving **1–5 ms** round-trip latency with binary-safe UTF-8 payloads up to 64 MiB.
- **Strict Fair-Play & Zero Cheating (Enforced in Code):**
  - **Native-Equivalent Actions Only:** Every order (digging, workshops, farms, furniture via `buildingplan`, stockpiles, zones, pastures, work orders, noble appointments, levers, military squads, civilian alerts) triggers genuine in-game dwarven labor in the live Steam window. Cheat/speed commands (`reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `cursecheck`, `showmood`, `prospector`, `locate-ore`, etc.) are hard-blocked (`FAIR_PLAY_VIOLATION`).
  - **Unconditional Fog-of-War & Anti-Spoiler Sensors:** Hidden tiles, unrevealed ores/aquifers/caverns, ambushers (`hidden_in_ambush`), and disguised identities (`getVisibleName`) are strictly filtered with no bypass flag.
- **100% Extensible Escape Hatches:** Built-in `lua` and `cmd` commands plus live hot-reload (`df_cli.py reload`) let the agent self-improve the bridge mid-fortress without restarting Dwarf Fortress.

## Quick Start

1. Launch **Dwarf Fortress Steam Edition** with **DFHack** enabled.
2. Register the local `lua/` directory in DFHack's `dfhack-config/script-paths.txt` (idempotent, live-reloads immediately):
   ```powershell
   python df_cli.py install
   ```
3. Inspect the live game:
   ```powershell
   python df_cli.py status
   python df_cli.py map-overview
   python df_cli.py geology
   python df_cli.py units
   python df_cli.py stocks
   python df_cli.py fort
   ```
4. Bootstrap DFHack QoL automation and play in real time:
   ```powershell
   python df_cli.py automation --preset starter
   python df_cli.py dig mine 60 60 140 70 70 140
   python df_cli.py build carpenter 62 62 140 --auto-order
   python df_cli.py stockpile wood 55 55 141 59 59
   python df_cli.py zone pasture 50 50 141 58 58 --name "Surface Pasture"
   python df_cli.py assign-pasture <zone_id> --filter all_grazers
   python df_cli.py pause-alerts --preset important
   python df_cli.py wait --spectate
   ```

## Architecture

- `df_agent/rpc.py` — Pure-Python stdlib DFHack TCP RPC client (`127.0.0.1:5000`, `RunCommand` ID `1`, sentinel JSON framing).
- `df_agent/client.py` — Typed high-level Python API covering all sensors and actions.
- `df_agent/watch.py` — Event-driven blocking `wait` loop (instant wakeup on DF native important-alert pauses, modal popups, edge-triggered crises, caravans/migrants, and DF monthly rollovers with PID lock & compact formatter) plus bounded `watch` loop with combat FPS slow-motion and calendar-driven monthly auto-save + chronicle reminders (`chronicle-mark`).
- `df_agent/installer.py` — Idempotent `script-paths.txt` registrar with live DFHack reload.
- `df_agent/journal.py` — Persistent fortress chronicle (`state/fortress_journal.jsonl`), autosave-rotation-proof `fortress_key` state, and self-improvement lessons log (`state/lessons.json`).
- `lua/df_agent_bridge.lua` & `lua/internal/df_agent/*.lua` — Modular DFHack Lua bridge leveraging `quickfort`, `buildingplan`, `stockpiles`, `workorder`, native DF v53 Work Details, noble `assignments_by_type` registration, `assign-zone`, fair-play Caravan Trade (`act_trade.lua`: `trade-status`, `trade-broker`, `trade-bring`, `trade-execute`), `spectate`, `lever`, and `gui/civ-alert`.
- `docs/RESEARCH_AND_ARCHITECTURE.md` — SOTA survey (2024–2026) and verified DFHack v53 API specification.
- `skills/` — Autonomous gameplay skill and continuous self-improvement skill.

## License

MIT
