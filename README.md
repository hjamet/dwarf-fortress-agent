# Dwarf Fortress Steam Edition — Autonomous Storytelling AI Agent Bridge

A zero-dependency, Fail-Fast **Python + DFHack Lua** toolkit that lets an autonomous AI agent observe, command, curate rich character lore, and weave emergent stories inside the live visible **Dwarf Fortress Steam Edition (v53.18+ with DFHack 53.18-r1+)** window.

## Why This Architecture?

- **Zero MCP Context Overhead + Modular Conditional Rules (eMush Pattern):** Exposed as a crisp CLI (`df_cli.py`) paired with a declarative rules engine (`rules/contextual_triggers.json` + `df_agent/triggers.py`) so gameplay, storytelling, naming, architecture, and tooling lessons wake up automatically ONLY when their situation or CLI action matches — never saturating the main context window.
- **Zero External Dependencies:** Pure Python stdlib (`socket`, `struct`, `json`) speaking DFHack's native TCP Protobuf RPC protocol on `127.0.0.1:5000` (`RunCommand` ID `1`) with 1–5 ms latency and idempotent UTF-8 ↔ DF CP437 conversion (`util.utf8` / `util.df_str`) for French accents and Dwarven diacritics.
- **Strict Fair-Play & Zero Cheating (Enforced in Code):**
  - **Native-Equivalent Actions Only:** Every order (digging, smoothing/engraving, workshops, farms, furniture via `buildingplan`, stockpiles, zones, native renaming, pastures, work orders, noble appointments, levers, military squads, civilian alerts, fair-play caravan trading) triggers genuine in-game dwarven labor. Cheat/speed commands (`reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `cursecheck`, `showmood`, `prospector`, `locate-ore`, etc.) are hard-blocked (`FAIR_PLAY_VIOLATION`).
  - **Unconditional Fog-of-War & Anti-Spoiler Storytelling Sensors:** Hidden tiles, unrevealed ores/aquifers/caverns, ambushers (`hidden_in_ambush`), and disguised vampire/werebeast/spy identities (`getVisibleName`, `is_disguised_unit`; zero inspection of `curse`, `syndromes`, or `intrigues`) are strictly filtered.
- **Built for Storytelling & Lore Curation:** Native `lore`, enriched `unit-detail`, `rename`, and `dwarf-words` commands surface character traits, values, preferences, local pantheon deities, romances/families/friendships/rivalries/pets, peer appreciation scores, life-changing core memories, artifacts, statues, and engravings while supporting authentic Dwarven or French place naming.

## Quick Start

1. Launch **Dwarf Fortress Steam Edition** with **DFHack** enabled.
2. Register the local `lua/` directory in DFHack's `dfhack-config/script-paths.txt` (idempotent, live-reloads immediately):
   ```powershell
   python df_cli.py install
   ```
3. Inspect the live game, storytelling dossier, and woken contextual rules:
   ```powershell
   python df_cli.py status
   python df_cli.py lore --top 10
   python df_cli.py unit-detail <unit_id>
   python df_cli.py rules --active
   python df_cli.py dwarf-words iron silver pick temple sanctuary
   ```
4. Build, rename in Dwarven/French, learn continuously, and play in real time:
   ```powershell
   python df_cli.py automation --preset starter
   python df_cli.py zone pasture 50 50 141 58 58 --name "Prairie du Levant"
   python df_cli.py rename location 1 "La Chope de Fer"
   python df_cli.py rename squad 42 "Les Pioches d'Argent"
   python df_cli.py rule-add --id "my_rule" --category "gameplay" --when '{"moody_gt": 0}' --rule "..."
   python df_cli.py wait --spectate
   ```

## Architecture

- `df_agent/rpc.py` & `df_agent/client.py` — Pure-Python stdlib DFHack TCP RPC client and typed high-level API.
- `df_agent/triggers.py` & `rules/contextual_triggers.json` — Modular condition-gated rules engine (wakes up automatically on `status`, `wait`, `fort`, `lore`, and key actions; supports `df_cli.py rules --active` and `df_cli.py rule-add`).
- `df_agent/watch.py` — Event-driven blocking `wait` loop (instant wakeup on native important-alert pauses, popups, edge-triggered crises, caravans/migrants, and DF monthly rollovers with PID lock) plus bounded `watch` loop.
- `df_agent/journal.py` — Persistent chronicle state (`fortress_key`), feed cursor, and self-improvement lessons log (`state/lessons.json`).
- `lua/df_agent_bridge.lua` & `lua/internal/df_agent/*.lua` — Modular hot-reloadable DFHack Lua bridge (`obs_status`, `obs_units` with `lore` & enriched `unit_detail`, `obs_economy`, `obs_terrain`, `act_sim`, `act_build`, `act_zones` with `rename` & `dwarf_words`, `act_mgmt`, `act_military`, `act_trade`, idempotent CP437/UTF-8 `util`).
- `skills/` — Autonomous storytelling gameplay skill and continuous modular self-improvement skill.

## License

MIT
