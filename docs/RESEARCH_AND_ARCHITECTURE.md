# Dwarf Fortress Autonomous AI Agent — SOTA Research & DFHack 53.17 Architecture Specification

**Target Environment:** Dwarf Fortress Steam Edition **v53.18+** + **DFHack 53.18-r1+** on Windows (`<DF_INSTALL_DIR>`)  
**Project Root:** `<REPO_ROOT>/`  
**Goal:** A modular, Ockham-simple, Fail-Fast Python + DFHack Lua bridge and autonomous overseer harness that plays Dwarf Fortress in real time inside the visible Steam window—letting the player watch dwarves carry out live orders and weave emergent stories while self-improving from gameplay errors.

---

## 1. State of the Art (2024–2026) & Gap Analysis

### 1.1 Existing Projects Controlling Dwarf Fortress Programmatically or with AI/LLMs

All repositories below were verified via web search and live GitHub API / README inspection on 2026-12-30.

| Project & URL | Stack / Transport | DF Steam v53.17 Status | Capabilities | Key Gaps for Our Goal |
|---|---|---|---|---|
| **[BenLubar/df-ai](https://github.com/BenLubar/df-ai)** (283★, dormant since 2022-10-10) | C++ DFHack plugin | **Incompatible** (legacy ASCII DF v0.47.05) | Full deterministic expert-system fortress player (digging, rooms, farming, trading, military) | Broken on v50–v53 memory layouts; rigid hardcoded blueprints; zero LLM adaptability or storytelling. |
| **[thegaryleonard/DF-AI-Steam-edition](https://github.com/thegaryleonard/DF-AI-Steam-edition)** (2★, `v53-port`, active 2026-12-30) | C++ DFHack plugin + Python stream kit (`supervisor/`, Herald, Overseer Desk) | **ABI-locked to v53.18 / DFHack 53.18-r1** (won't load on 53.17-r1 without MSVC rebuild) | Plays a full Steam fortress autonomously; includes dynamic combat FPS (`dfai-fps`), watchdog, and OBS "Herald" newspaper overlay | Still a fixed C++ rule engine (not an LLM overseer); fragile exact-minor-version DLL lock-in; cannot take creative/strategic or narrative directions. |
| **[alexanderolvera/dfhack-mcp](https://github.com/alexanderolvera/dfhack-mcp)** (3★, active 2026-11-21, npm `dfhack-mcp`) | TypeScript (Node 20+) + Lua query scripts over `dfhack-remote-node` (TCP `127.0.0.1:5000`) | **Works on v53** | 39 clean read-only "facts, not advice" sensors (`fort_status`, `stocks`, `threats`, `unmet_needs`, `moods`, `citizen`, `tile_region`, `geology`, `game_data`, etc.) + opt-in actuators (`work_order_*`, `blueprint_apply` for `dig`/`zone`, `assign_work_detail`, `civilian_alert`, `pull_lever`, `squad_orders`, `game_save`) | **Cannot build or place**: `blueprint_apply` explicitly rejects `build` and `place` in v1 (no workshops, farms, furniture, walls, bridges, or stockpiles). No simulation pacing (`pause`/`unpause`/`run-ticks`/`watch`), no camera/spectate control, no noble appointment, no squad creation, no pasture assignment, no DFHack plugin automation toggles. Mandatory 2-step `preview -> confirm_token` doubles autonomous loop latency. |
| **[Dicklesworthstone/dwarf_fortress_mcp](https://github.com/Dicklesworthstone/dwarf_fortress_mcp)** (30★, active 2026-12-14) | Rust nightly (`unsafe_code = "forbid"`) + MVCC control plane over DFHack protobuf RPC | **Not ready for Windows live play** (checked-in compatibility registry is empty; no admitted live mutation RPC; Linux gameplay dev only) | Formal transactional world model, deterministic replay, evidence-backed plans | Massive complexity violating Ockham's Razor; explicitly forbids raw Lua and live mutations in default builds. |
| **[nordicnode/dfkit](https://github.com/nordicnode/dfkit)** (2026-11-25), **[lemoz/fort-gym](https://github.com/lemoz/fort-gym)** (2026-09-14), **[GameOctane/df-agent](https://github.com/GameOctane/df-agent)** (2026-12-29), **[BentWorks/DF_AI](https://github.com/BentWorks/DF_AI)** (2026-11-03) | Python + DFHack | Early experimental / benchmark repos (0★) | Prototype Python world models, gym/benchmark wrappers, experimental agent loops | Unproven/incomplete action sets; lack full `buildingplan` / `quickfort` / `stockpiles` / live spectator integration for DF v53.17. |
| **[frederico-kluser/dwarf-fortress-agent-skill](https://github.com/frederico-kluser/dwarf-fortress-agent-skill)** (1★, 2026-11-09) | Python + CoALA memory + narrator | Adventure Mode only | Autonomous Adventure Mode player with narrative layer | Not built for Fortress Mode management. |
| **DFHack RPC Clients & Readers:** [McArcady/dfhack-client-python](https://github.com/McArcady/dfhack-client-python) (8★, 2021), [alexchandel/dfhack-remote](https://github.com/alexchandel/dfhack-remote) (JS), `dfhack-remote-node` (npm), `RemoteFortressReader.plug.dll` (bundled in DFHack) | Protobuf over TCP port `5000` | Protocol unchanged (`DFHack?\n` v1); `RemoteFortressReader.plug.dll` is present locally | Low-level RPC transport (`BindMethod`, `RunCommand`, `RunLua`, `RemoteFortressReader` 3D map streaming for Armok Vision/Stonesense) | `dfhack-client-python` is stale (2021) and pulls external protobuf toolchain overhead; `RemoteFortressReader` is read-only map streaming. |

### 1.2 Design Lessons Adopted from SOTA

1. **From `alexanderolvera/dfhack-mcp`:**
   - **Real `.lua` modules, not inline strings:** Keep all version-sensitive DF struct access inside clean `.lua` files loaded via `dfhack-config/script-paths.txt`. Version bumps stay localized and arguments are injection-safe.
   - **Fog-of-war by default (`reveal_hidden=false`):** Never leak undiscovered caverns, veins, or ambushers unless explicitly requested—the agent plays fairly like a human overseer.
   - **Facts-first structured JSON + narrative sensors:** Return compact raw facts (`threats` with decisive traits like flier/webber/fire/trapavoid/building-destroyer; `moods` cross-referenced against stock; `citizen` dossiers with personality/thoughts/social links) plus human-readable CLI formatting.
   - **Stable machine-readable error codes:** `NOT_CONNECTED`, `NO_FORT`, `NO_WORLD`, `NOT_FOUND`, `INVALID_ARG`, `LUA_ERROR`, `TIMEOUT`.
2. **From `thegaryleonard/DF-AI-Steam-edition`:**
   - **Spectator UX for watching live:** Dynamic combat FPS slow-motion (`setfps 20` on combat, `setfps 60` normal), smooth camera jumping/following (`spectate` + `follow_unit`), and a fortress chronicle/herald feed.
   - **Zero C++ ABI lock-in:** Unlike `df-ai.plug.dll`, pure DFHack Lua scripts + Python RPC survive every DF/DFHack minor update without Visual Studio recompilation.

---

## 2. Audit of Local DFHack 53.17-r1 Automation Tools (Reuse vs. Build)

Every plugin/script below was **directly verified** on disk in `<DF_INSTALL_DIR>\hack\` (`plugins/*.plug.dll`, `lua/plugins/*.lua`, `scripts/*.lua`, `docs/docs/tools/*.txt`, `data/*`).

### 2.1 Reuse Directly from DFHack 53.17-r1 (Zero Reinvention)

These battle-tested native plugins eliminate tedious micro-management while letting the AI agent own 100% of fortress design, strategy, economy goals, military tactics, and emergent storytelling:

| Tool | Local Verification | Exact Role in Our Architecture |
|---|---|---|
| **`labormanager`** (`autolabor.plug.dll` modern mode) | `hack/docs/docs/tools/labormanager.txt` | **Use `labormanager enable` (NOT legacy `autolabor`!)**. Manages DF v53 native Work Details (`auto:*`), prevents unskilled job starvation, equips tool details (`Miners`/`Woodcutters`/`Hunters`) without churn, respects dwarf personal needs & guildhalls, and exposes `autolabor_getStarvingJobs()` for diagnostics. |
| **`quickfort`** (`scripts/quickfort.lua` + `scripts/internal/quickfort/*.lua`) | `hack/scripts/quickfort.lua` | Exposes Lua `quickfort.apply_blueprint(params)` supporting `dig`, `build`, `place`, `zone`, `query`, `orders`, `undo`, `dry_run`. Handles vanilla tile-validity checks (beds inside, doors wall-adjacent, farm mud/soil, bridge supports, idempotent constructions) and bundled blueprints (`hack/data/blueprints/`). |
| **`buildingplan`** (`buildingplan.plug.dll` + `lua/plugins/buildingplan.lua`) | `hack/lua/plugins/buildingplan.lua` | **Essential for real-time visible construction**: lets the agent place workshops, furniture, walls, bridges, and traps before materials exist; suspends them cleanly (`P`/clock icon) and automatically attaches items + unsuspends jobs as soon as dwarves craft/haul materials (`addPlannedBuilding`, `scheduleCycle`, `setDoNow`). |
| **`orders`** (`orders.plug.dll` + `scripts/workorder.lua` + `data/orders/*.json`) | `hack/data/orders/{basic,furnace,military,rockstock,glassstock,smelting}.json` | Native manager work orders import/export/sort/recheck + Lua `workorder.create_orders(...)` supporting full item/order conditions and repeat frequencies. |
| **`stockpiles`** (`stockpiles.plug.dll` + `lua/plugins/stockpiles.lua` + `data/stockpiles/*.dfstock`) | `hack/data/stockpiles/` (90+ presets: `cat_wood`, `cat_food`, `cat_stone`, `cat_refuse`, `booze`, `seeds`, `metalore`, etc.) | Configure newly created stockpiles in one Lua call: `stockpiles.import_settings('library/cat_food', {id=bld.id, mode='enable'})`. |
| **`suspendmanager`** (`suspendmanager.plug.dll`) | `hack/docs/docs/tools/suspendmanager.txt` | Auto-unsuspends jobs interrupted by wildlife/items and auto-suspends corner/cave-in blocking constructions. |
| **`prioritize`** (`scripts/prioritize.lua`) | `hack/scripts/prioritize.lua` | `prioritize -a defaults` auto-sets `do_now=true` on rotting food/bodies, medical care, lever pulls, slaughtering, and depot hauling (while safely refusing to spam dig/smooth). |
| **`work-now`** (`work-now.plug.dll`) | `hack/docs/docs/tools/work-now.txt` | Cuts idle wandering delay after job completion so Henri sees brisk, lively dwarves. |
| **`autofarm`** (`autofarm.plug.dll` + `lua/plugins/autofarm.lua`) | `hack/docs/docs/tools/autofarm.txt` | Manages seasonal crop selection (`plant_id[0..3]`) by stock thresholds across multi-biome farms; individual plots can still be overridden manually (`autofarm_setFarmExcluded`). |
| **`tailor`** (`tailor.plug.dll`) | `hack/docs/docs/tools/tailor.txt` | Replaces worn clothing and queues clothing orders from available silk/cloth/yarn/leather. |
| **`autochop`** (`autochop.plug.dll`) | `hack/docs/docs/tools/autochop.txt` | Keeps wood stocks healthy (configurable target & clearcut burrows) without cutting inaccessible trees. |
| **`autobutcher`** (`autobutcher.plug.dll`) | `hack/docs/docs/tools/autobutcher.txt` | Prevents catsplosion/FPS-death while preserving named pets, war/hunting animals, and breeding pairs. |
| **`autoslab`** (`autoslab.plug.dll`) | `hack/docs/docs/tools/autoslab.txt` | Auto-queues memorial slab engraving for ghosts so dead dwarves don't haunt the fort. |
| **`ban-cooking`**, **`seedwatch`**, **`nestboxes`** | `hack/scripts/ban-cooking.lua`, `seedwatch.txt`, `nestboxes.txt` | `ban-cooking booze tallow seeds` + `enable seedwatch` + `enable nestboxes` prevent classic newbie fort killers (cooking all booze/seeds/fertile eggs). |
| **`logistics`** (`logistics.plug.dll`) | `hack/docs/docs/tools/logistics.txt` | Automates stockpile melt/trade/dump/train tagging + animal re-training (`logistics enable autoretrain`). |
| **`spectate`** (`spectate.plug.dll` + `lua/plugins/spectate.lua`) | `hack/docs/docs/tools/spectate.txt` | **Built for Henri watching live**: smooth auto-follow camera with conflict priority, nicknamed-dwarf priority, and live on-screen job/stress tooltips! |
| **`timestream`** (`timestream.plug.dll`), **`setfps`**, **`quicksave`** | `timestream.txt`, `setfps.lua`, `quicksave.lua` | Prevents late-game FPS death (`timestream`), slows combat (`setfps`), and triggers non-blocking autosave checkpoints (`quicksave`). |
| **`burrow`** (`burrow.plug.dll`), **`gui/civ-alert`** (module API), **`lever`**, **`warn-stranded`**, **`prospector`**, **`locate-ore`**, **`blueprint`** | Verified in `hack/lua/plugins/` & `hack/scripts/` | Exact primitives for burrows, civilian emergency alerts, lever pulls, stranded dwarf detection, geological prospecting, and blueprint export. |

### 2.2 Verified Traps & Unavailable Tools in DFHack 53.17-r1 (DO NOT Rely On)

Zero-Trust inspection caught **5 real pitfalls** in this exact local installation:

1. **`embark-assistant` is UNAVAILABLE** (`Tags: unavailable` in `hack/docs/docs/tools/embark-assistant.txt`). Do not call it.
2. **`zone` CLI commands (`zone set`, `zone assign`, `zone tocages`) are UNAVAILABLE** (`Tags: unavailable` in `hack/docs/docs/tools/zone.txt`). Only `zone.plug.dll` GUI overlays exist in v53.17. **Solution:** Create activity zones directly via `dfhack.buildings.constructBuilding{type=df.building_type.Civzone, ...}` / `quickfort`'s `internal/quickfort/zone.lua`, and assign animals to pastures directly in Lua via `df.general_ref_building_civzone_assignedst` + `zone.assigned_units` (verified verbatim in `hack/lua/plugins/zone.lua:973–982`).
3. **Legacy `autolabor` breaks v53 Work Details** (`hack/docs/docs/tools/autolabor.txt` warns it disables the vanilla Work Details screen and hasn't been updated for v50+). **Solution:** Always use **`labormanager enable`** (`autolabor mode modern`).
4. **`dfhack.units.computeMovementSpeed(unit)` is broken** (`Lua API.txt:1788` explicitly warns: *"Currently broken due to move speed changes, will always return 0!"*). Do not use it.
5. **RPC `RunLua` rejects external script-path modules** (verified in DFHack `library/RemoteTools.cpp`: `CoreService::doRunLuaFunction` enforces module names matching `rpc.*`, `*.rpc`, or `*-rpc` via `require()`, not `script-paths.txt`). **Solution:** Use built-in RPC **`RunCommand`** (hardcoded ID `1`), which natively searches `dfhack-config/script-paths.txt`!

### 2.3 What We Must Build (Our Value-Add Layer)

DFHack provides raw tools and micro-automation, **not** an AI overseer interface. We build:
1. **Unified Observation Bridge (Lua + Python):** Compact, fog-of-war-safe JSON snapshots + cursor-paginated story/announcement feeds + ASCII 2D terrain slices + 3D geology/ore/aquifer summaries + rich dwarf character dossiers.
2. **Unified Real-Time Action Bridge (Lua + Python):** High-level, validated actions covering digging, building/workshops/furniture via `buildingplan`, stockpiles via `stockpiles`, zones/locations (tavern/temple/hospital/guildhall/library), pasture animal assignment, farm crops, manager work orders, noble appointment, military squads & orders, civilian alerts, simulation stepping (`run-ticks`), and live camera/spectator control.
3. **Live Watch & Pacing Loop (`watch`):** Lets the visible game run in real time for Henri while continuously streaming announcements, detecting combat/moods/deaths/starvation, adjusting combat FPS, moving the camera to interesting events, and auto-pausing when strategic decisions are needed.
4. **Fortress Chronicle & Self-Improvement Memory:** Persistent `state/fortress_journal.jsonl` and `state/lessons.json` so gameplay mistakes and DF quirks feed directly back into improving both strategy and the bridge script.

---

## 3. IPC Transport Architecture Comparison (Ockham's Razor Analysis)

We inspected `hack/dfhack-run.exe`, `hack/dfhack-client.dll`, `hack/lua/plugins/luasocket.lua`, `hack/lua/json.lua`, `dfhack-config/remote-server.json`, and `hack/docs/docs/dev/Remote.txt` + DFHack's `CoreProtocol.proto` / `RemoteClient.h` / `RemoteTools.cpp`.

| Criterion | Option A: `dfhack-run.exe` Subprocess | Option B: Lua TCP JSON-RPC Server (`luasocket.plug.dll`) | **Option C (SELECTED): Pure-Python Native DFHack RPC (`127.0.0.1:5000`, `RunCommand` ID `1`)** |
|---|---|---|---|
| **Round-trip Latency** | ~40–100 ms (Windows process spawn + DLL load + TCP handshake every call) | ~16–33 ms (polled every render frame via `dfhack.timeout(1, 'frames')`; stalls when DF minimized/modal) | **~1–5 ms** (persistent TCP socket straight to DFHack C++ `RemoteServer` thread) |
| **External Dependencies** | Zero (`subprocess.run`) | Zero (bundled `luasocket.plug.dll` + `json.lua`) | **Zero** (~90 lines Python stdlib `socket` + `struct` + minimal proto2 varint/string codec; no `protobuf` pip pkg, no `.proto` compiler) |
| **Payload Size & Quoting Safety** | **Weak**: Windows 8 KB (`cmd`) / 32 KB (`CreateProcessW`) CLI limit + quoting hazards for JSON | Good (TCP stream), but must manually implement framing/partial-read buffering over non-blocking `receive()` | **Excellent**: Binary-safe UTF-8 length-prefixed protobuf `repeated string arguments`, up to **64 MiB** (`Remote.txt:112`), zero shell quoting |
| **Server Lifecycle & Crash Safety** | Excellent (stateless; uses DFHack's C++ port `5000`) | **Risky**: `luasocket.lua:85` literally has `--TODO garbage collect stuff` (socket/port leak on script reload/error); requires starting a daemon in DF; opens a 2nd port; manual `SC_WORLD_UNLOADED` cleanup | **Excellent**: Reuses DFHack's official C++ port `5000` (already running by default on `127.0.0.1` even with `"allow_remote": false`), native `CoreSuspender` locking, zero daemon to start or leak |
| **Console Noise Isolation** | Poor unless framed (sub-commands like `quickfort`/`orders` mix into stdout) | Clean | **Clean**: Sentinel-framed JSON (`<<<DFAGENT_JSON>>>...<<<END_DFAGENT_JSON>>>`) separates structured JSON response from incidental `RPC_REPLY_TEXT` sub-command logs (which are preserved in `logs`) |
| **Works from In-Game Console & `dfhack-run.exe`?** | Yes | No (separate daemon code path) | **Yes**: Same `df_agent_bridge.lua` script works via Python RPC, `dfhack-run.exe`, AND in-game DFHack console (`df_agent_bridge status`)! |
| **Installation Footprint** | Add 1 line to `dfhack-config/script-paths.txt` | Add `script-paths.txt` + `onLoad.init` hook + custom port config | **Add 1 line to `dfhack-config/script-paths.txt`** (zero changes to `hack/`, survives Steam/DFHack updates) |

### Decision: **Option C (Pure-Python Native DFHack RPC to `127.0.0.1:5000` calling `df_agent_bridge`)**

Option C wins decisively on **every** Ockham's Razor dimension:
- Zero third-party Python dependencies (`socket` + `struct` only).
- Zero Lua daemon or socket leak risk.
- Zero Windows CLI quoting or 8 KB/32 KB length limits.
- Sub-5 ms persistent connection latency with strict per-call socket timeouts (`Fail-Fast`).
- Identical Lua entry point works from Python, `dfhack-run.exe`, and the in-game DFHack console.

#### Exact Verified Wire Protocol (`hack/docs/docs/dev/Remote.txt`, `CoreProtocol.proto`, `RemoteClient.h`)

1. **Connect:** TCP to `DFHACK_HOST` (default `127.0.0.1`) : `DFHACK_PORT` (default `5000`, matching `dfhack-config/remote-server.json`).
2. **Handshake (12 bytes each way):**
   - Client sends: `b"DFHack?\n" + struct.pack("<i", 1)`
   - Server replies: `b"DFHack!\n" + struct.pack("<i", 1)` (Fail-Fast raise `DFConnectionError` on mismatch).
3. **Header (8 bytes, little-endian):** `struct.pack("<hhi", msg_id, 0, size)`
   - Built-in method IDs: `0 = BindMethod`, `1 = RunCommand`.
   - Special reply/control IDs: `RPC_REPLY_RESULT = -1`, `RPC_REPLY_FAIL = -2` (`size` holds `CR_*` error code), `RPC_REPLY_TEXT = -3` (payload is `dfproto.CoreTextNotification`), `RPC_REQUEST_QUIT = -4` (`size = 0`).
4. **`RunCommand` Request (`msg_id = 1`, `dfproto.CoreRunCommandRequest`):**
   - Field 1 (`required string command`): tag `(1 << 3) | 2 = 0x0A`, varint length, UTF-8 bytes (`"df_agent_bridge"`).
   - Field 2 (`repeated string arguments`): tag `(2 << 3) | 2 = 0x12`, varint length, UTF-8 bytes (e.g., `["<action>", "<json_payload>"]`).
5. **Response Loop:**
   - Read 8-byte header `(reply_id, _, size)`.
   - If `reply_id == -3` (`RPC_REPLY_TEXT`): read `size` bytes, decode `CoreTextNotification` (`repeated CoreTextFragment fragments = 1` [tag `0x0A`] -> `required string text = 1` [tag `0x0A`], optional `color = 2` [tag `0x10`]), append text fragments to buffer.
   - If `reply_id == -1` (`RPC_REPLY_RESULT`): read `size` bytes (`EmptyMessage`), break with success.
   - If `reply_id == -2` (`RPC_REPLY_FAIL`): `size` is `CR_*` (`-3=CR_LINK_FAILURE`, `-2=CR_WOULD_BREAK`, `-1=CR_NOT_IMPLEMENTED`, `1=CR_FAILURE`, `2=CR_WRONG_USAGE`, `3=CR_NOT_FOUND`); raise Fail-Fast `DFCommandError` with captured text!
6. **Sentinel Framing inside `df_agent_bridge.lua`:**
   - All DF CP437 strings are converted to UTF-8 via `dfhack.df2utf(s)` before `json.encode(envelope, {pretty=false})`.
   - Lua prints:
     ```lua
     print('\n<<<DFAGENT_JSON>>>\n' .. json.encode(envelope, {pretty=false}) .. '\n<<<END_DFAGENT_JSON>>>')
     ```
   - Python extracts the exact JSON block between the markers and places any surrounding console lines into `response["logs"]`. If the markers are missing, Python fails fast with `DFProtocolError` including raw output.

---

## 4. "Le Script Parfait" — Modular Architecture & Verified DFHack 53.17 API Specification

### 4.1 Directory Layout (`dwarf-fortress-agent/`)

```text
dwarf-fortress-agent/
├── docs/
│   └── RESEARCH_AND_ARCHITECTURE.md     # This specification
├── lua/                                 # Registered via dfhack-config/script-paths.txt
│   ├── df_agent_bridge.lua              # Thin CLI/RPC dispatcher + error/guard envelope + UTF-8 JSON framing
│   └── internal/df_agent/
│       ├── util.lua                     # UTF-8 helpers, pos/box parsing, fog-of-war checks, safe_call, unit/item helpers
│       ├── obs_status.lua               # status, feed (paginated reports/combat/alerts), chronicle
│       ├── obs_units.lua                # units summary, unit_detail dossier, threats, moods, nobles, squads
│       ├── obs_economy.lua              # stocks, fort (buildings/workshops/farms/zones/stockpiles/orders/levers/burrows)
│       ├── obs_terrain.lua              # map_overview, geology/ores/aquifer, ASCII tile_slice, pathable
│       ├── act_sim.lua                  # pause, unpause, run_ticks, camera, follow, spectate, setfps, save
│       ├── act_build.lua                # dig, cancel_dig, blueprint (quickfort), build (buildingplan), deconstruct, set_farm
│       ├── act_zones.lua                # stockpile, zone (+tavern/temple/hospital/guildhall/library), assign_pasture, burrow
│       ├── act_mgmt.lua                 # orders (add/list/cancel/import), appoint_noble, automation toggles, pull_lever
│       └── act_military.lua             # squad_create, squad_assign, squad_order, civ_alert
├── df_agent/                            # Pure-Python stdlib package (zero external deps!)
│   ├── __init__.py
│   ├── rpc.py                           # Native DFHack TCP RPC client (127.0.0.1:5000, proto2 codec, persistent conn, Fail-Fast)
│   ├── client.py                        # Typed high-level Python API wrapping every bridge action & sensor
│   ├── installer.py                     # Idempotent registration in dfhack-config/script-paths.txt + live script-manager reload
│   ├── watch.py                         # Real-time live watch loop (polls feed/threats, auto-slows combat FPS, auto-pauses on danger)
│   ├── journal.py                       # Fortress chronicle (state/fortress_journal.jsonl) & lesson log (state/lessons.json)
│   └── formatters.py                    # Compact human/LLM-readable terminal renderers (with --json switch on every CLI command)
├── df_cli.py                            # Unified CLI entry point for both Henri and the AI agent
├── state/                               # Runtime persistent data (gitignored)
│   ├── fortress_journal.jsonl           # Append-only chronicle of ticks, decisions, orders, emergent story beats
│   ├── lessons.json                     # Structured gameplay & script-error lessons for self-improvement
│   └── feed_cursor.json                 # Last seen report ID per save folder so feed never misses or duplicates events
└── blueprints/                          # Reusable custom quickfort CSV layouts (starter fort, bedrooms, defenses, etc.)
```

### 4.2 Uniform Response Envelope & Error Contract

Every bridge call returns a UTF-8 JSON object:

```json
{
  "ok": true,
  "action": "status",
  "meta": {
    "year": 100,
    "season": "Spring",
    "month": 1,
    "day": 15,
    "year_tick": 18000,
    "frame_counter": 54321,
    "paused": true,
    "fog_of_war": "applied"
  },
  "data": { ... },
  "logs": []
}
```

On failure (`ok: false`):
```json
{
  "ok": false,
  "action": "build",
  "error_code": "INVALID_ARG",
  "error": "Cannot place Bed at (42,50,145): tile is outside (beds must be indoors)",
  "traceback": "...",
  "logs": []
}
```

Standard `error_code` values: `NOT_CONNECTED`, `TIMEOUT`, `PROTOCOL_ERROR`, `NO_WORLD`, `NO_FORT`, `WRONG_MODE`, `INVALID_ARG`, `NOT_FOUND`, `BLOCKED`, `LUA_ERROR`.  
**Fail-Fast Invariant:** `df_agent_bridge.lua` wraps dispatch in `xpcall` ONLY at the top boundary to serialize the full error message + Lua stacktrace into `ok=false` JSON; inside handlers, any missing precondition calls `error(...)` immediately with zero silent fallbacks. Python raises typed `DFAgentError` subclasses (and exits non-zero in `df_cli.py`).

---

### 4.3 Observation Layer (Verified DFHack 53.17-r1 Lua APIs)

All Lua APIs below were verified directly against `hack/docs/docs/dev/Lua API.txt` and `hack/scripts/*.lua` in DFHack 53.17-r1.

#### 1. `status` — Game, World, Clock, Camera & Fortress Summary (`obs_status.lua`)
- **Works even at title/worldgen/embark screen** (only command allowed when `dfhack.isMapLoaded() == false`).
- **Verified APIs:**
  - Versions: `dfhack.getDFVersion()`, `dfhack.getDFHackVersion()`, `dfhack.getDFHackRelease()`.
  - Load/Mode state: `dfhack.isWorldLoaded()`, `dfhack.isMapLoaded()`, `dfhack.isSiteLoaded()`, `dfhack.world.isFortressMode()`, `dfhack.world.isAdventureMode()`, `dfhack.world.isLegends()`.
  - Active viewscreen & focus: `dfhack.gui.getCurFocus(true)` (e.g. `{"dwarfmode/Default"}`, `{"title"}`, `{"choose_start_site"}`).
  - Simulation state: `dfhack.world.ReadPauseState()`, `df.global.enabler.fps` (target FPS cap), `df.global.enabler.gfps` (graphical FPS cap), `dfhack.persistent.getUnsavedSeconds()`.
  - Calendar (`position.lua:41–44` & `World module`): `dfhack.world.ReadCurrentYear()`, `dfhack.world.ReadCurrentMonth()` (0–11), `dfhack.world.ReadCurrentDay()` (1–28), `df.global.cur_season` (0=Spring, 1=Summer, 2=Autumn, 3=Winter), `df.global.cur_year_tick` (0–403199; 1200 ticks/day), `dfhack.world.ReadCurrentTick()` (`world.frame_counter`), `dfhack.maps.getCurrentWeather()`.
  - Fortress identity: `dfhack.world.ReadWorldFolder()`, `site = dfhack.world.getCurrentSite()` (`dfhack.translation.translateName(site.name, false/true)`, `site.pos.x/y`), `fort_ent = df.global.plotinfo.main.fortress_entity`, `dfhack.maps.getTileSize()`.
  - Camera/Follow: `df.global.world.viewport.corner` (`x, y, z`), `df.global.window_z`, `df.global.plotinfo.follow_unit`, `require('plugins.spectate').isEnabled()`.
  - Quick KPIs (when in fort mode): citizen count (`#dfhack.units.getCitizens(true)`), resident count, idle adults, hostile count, active mood count, wounded count, drink count, food count, latest report ID.

#### 2. `feed` — Paginated Announcements, Combat Reports & Live Alerts (`obs_status.lua`)
- **Parameters:** `since_id` (int, optional cursor; persisted automatically by `df_cli.py`), `limit` (default 50), `include_combat` (bool, default `true`), `only_important` (bool, default `false`).
- **Verified APIs:**
  - `df.global.world.status.reports` (vector of `df.report`): each entry has `r.id`, `r.type` (`df.announcement_type[r.type]`), `r.text` (convert via `dfhack.df2utf`), `r.year`, `r.time`, `r.pos` (`x,y,z` if `x >= 0`), `r.repeat_count`, `r.flags.announcement`, `r.flags.continuation`.
  - **Cursor pagination:** Iterate backwards from `#reports - 1` until `r.id <= since_id` (or `limit` reached), returning `next_since_id` = highest `r.id` seen so the agent never misses a single death, strange mood, migrant wave, caravan, siege, or Forgotten Beast!
  - **Story-beat classifier:** Tags each report by `df.announcement_type` into `combat`, `death`, `invasion`, `megabeast`, `mood`, `migrants`, `caravan`, `noble`, `weather`, `cancellation`, `general`.
  - **Live Alerts snapshot** (same predicates verified in `hack/scripts/internal/notify/notifications.lua`):
    - `starving_dehydrated_drowsy` (`counters2.hunger_timer > 75000`, `thirst_timer > 50000`, `sleepiness_timer > 150000`)
    - `invaders`, `hostiles`, `agitated_wildlife`
    - `moody_dwarves` (active strange mood + workshop/missing-item state!)
    - `injured_citizens` + whether a functional hospital exists
    - `stranded_groups` (`reqscript('warn-stranded').getStrandedGroups()`)
    - `traders_at_depot` (`df.global.plotinfo.caravans`)
    - `expiring_mandates` (`df.global.world.mandates.all`)
    - `pending_petitions` (`reqscript('list-agreements').get_fort_agreements(true)`)
    - `starving_jobs` (`require('plugins.autolabor').autolabor_getStarvingJobs()` if loaded)

#### 3. `units`, `unit_detail`, `threats`, `moods` — Citizens, Nobles, Livestock & Threats (`obs_units.lua`)
- **`units`** (params: `group`: `"citizens"|"livestock"|"visitors"|"wildlife"|"hostiles"|"ghosts"|"all"`, `reveal_hidden=false`):
  - Citizens (`dfhack.units.getCitizens(false, true)`): `id`, `name` (`dfhack.df2utf(dfhack.units.getReadableName(u))`), `profession` (`dfhack.units.getProfessionName(u)`), `pos` (`dfhack.units.getPosition(u)`), `age` (`dfhack.units.getAge(u)`), `is_adult`, `stress_cat` (`0..6` via `dfhack.units.getStressCategory(u)`), `job` (`u.job.current_job` -> `dfhack.job.getName(job)` or `idle`), `social_activity` (`dfhack.units.getMainSocialActivity(u)`), `needs_alert` (`hunger_timer`/`thirst_timer`/`sleepiness_timer`), `injured` (`u.health and u.health.flags.needs_healthcare`), `squad_id` (`u.military.squad_id`), `nobles` (`dfhack.units.getNoblePositions(u)`), `top_skills` (top 3 non-zero skills via `u.status.current_soul.skills` + `dfhack.units.getNominalSkill`).
  - Also summarizes workforce metrics: `total_citizens`, `adults`, `children`, `babies`, `working`, `idle`, `stress_histogram[0..6]`, `ghosts` (`dfhack.units.isGhost(u)` in `world.units.active`).
  - Livestock: fort-controlled animals (`dfhack.units.isFortControlled(u) and dfhack.units.isAnimal(u)`) grouped by race with `tame`, `pet`, `grazer` (`isGrazer`), `egg_layer` (`isEggLayer`), `milkable` (`isMilkable`), `pastured_zone_id` (via `dfhack.units.getGeneralRef(u, df.general_ref_type.BUILDING_CIVZONE_ASSIGNED)`), `caged`, `marked_slaughter`.
- **`unit_detail <unit_id>`** (Storytelling Dossier):
  - Full character sheet for emergent narration: native + English name, profession, age, dream goal (`dfhack.units.getGoalName(u)`, `isGoalAchieved(u)`), top skills, physical/mental attributes, notable personality facets, unmet needs (`u.status.current_soul.personality.needs` sorted by `focus_level`), recent thoughts (`u.status.current_soul.personality.emotions`), wounds (`u.body.wounds`), kills (`dfhack.units.getKillCount(u)`), equipped items (`u.inventory`).
- **`threats`** (`reveal_hidden=false`):
  - Active dangerous units (`dfhack.units.isDanger(u)` and not dead/caged/chained; skips hidden tiles unless `reveal_hidden`).
  - Reports exact `(x, y, z)`, race/name, flags (`isInvader`, `isGreatDanger`, `isUndead`, `isAgitated`, `isForgottenBeast`, `isMegabeast`, `isTitan`, `isNightCreature`), and **decisive combat traits** from `dfhack.units.getCasteRaw(u).flags` (`FLIER`, `TRAPAVOID`, `BUILDINGDESTROYER`, `FIREIMMUNE`, `WEBIMMUNE`, `CAN_SPEAK`, syndromes/webs/fire breath).
- **`moods`**:
  - Active strange moods with dwarf id/name, mood type, claimed workshop (or "seeking workshop"), and each required job item from `job.job_items` cross-referenced against available fort stocks!

#### 4. `stocks` — Economy & Inventory Summary (`obs_economy.lua`)
- **Verified pattern (`hack/scripts/gui/dfstatus.lua:120–145`):** Single pass over `df.global.world.items.other.IN_PLAY`, excluding `flags.rotten`, `flags.dump`, `flags.forbid`, `flags.construction`, `flags.trader`, `flags.garbage_collect`, `flags.in_building` (for installed furniture), and `flags.owned` (optional breakdown for worn clothing).
- **Compact structured categories:**
  - `drink` (total stack + by type), `food` (`prepared_meals`, `plants`, `meat`, `fish`, `eggs`, `cheese`, `fat_tallow`), `seeds` (by plant raw ID),
  - `raw_materials`: `wood` (logs), `stone` (boulders + economic/flux count), `blocks`, `ores` (by metal-bearing inorganic), `bars` (by metal + charcoal/coke `fuel`), `clay`, `sand`, `leather` (`SKIN_TANNED`), `cloth`, `thread`, `rough_gems`,
  - `furniture_and_containers`: `beds`, `tables`, `chairs`, `doors`, `coffins`, `cabinets`, `boxes`, `statues`, `slabs` (blank vs engraved), `barrels`, `pots` (`TOOL` with `FOOD_STORAGE`), `bins`, `buckets`, `wheelbarrows`, `mechanisms` (`TRAPPARTS`), `cages`, `chains_ropes`, `anvils`, `nestboxes`,
  - `military_and_clothing`: `weapons`, `armor`, `shields`, `helms`, `ammo`, `quivers`, `backpacks`, `flasks`, `unowned_clothes` (non-worn fresh clothing), `medical` (`splints`, `crutches`, `soap`, `plaster`).

#### 5. `fort` — Buildings, Workshops, Farms, Zones, Stockpiles, Orders, Nobles, Military (`obs_economy.lua`)
- **Workshops & Furnaces** (`df.global.world.buildings.other.WORKSHOP_ANY`, `FURNACE_ANY`): `id`, `type`, `subtype`, `pos (x,y,z)`, `built` (`getBuildStage() == getMaxBuildStage()`), `planned` (`buildingplan.isPlannedBuilding(bld)`), `suspended`, `active_jobs`, `linked_piles`.
- **Farm Plots** (`df.global.world.buildings.other.FARM_PLOT`): `id`, `pos`, `w x h`, `built`, `subterranean`, `crops[spring/summer/autumn/winter]` from `bld.plant_id[0..3]` resolved via `df.plant_raw.find(id)`, `autofarm_excluded`.
- **Other Key Buildings**: Trade Depot (`TRADE_DEPOT`, built + wagon accessibility), Wells (`WELL`), Bridges (`BRIDGE`, direction + raised/lowered), Levers (`TRAP` where `trap_type == Lever`, state + `linked_mechanisms` targets as in `lever.lua`), Beds/Tables/Chairs/Coffins built counts, pending planned/suspended constructions.
- **Stockpiles** (`df.global.world.buildings.other.STOCKPILE`): `id`, `stockpile_number`, `name`, `pos`, `w x h`, `enabled_categories`, `max_barrels`, `max_bins`, `max_wheelbarrows`, `item_count` (`#dfhack.buildings.getStockpileContents(sp)`), `logistics_flags`.
- **Activity Zones & Locations** (`df.global.world.buildings.other.CIVZONE` + `site.buildings`): `id`, `subtype` (`df.civzone_type[z.type]`), `name`, `pos`, `w x h`, `active`, `location` (Tavern/Temple/Hospital/Library/Guildhall via `sitemap.lua:get_location_desc`), `owner_id`, `assigned_units_count`.
- **Manager Work Orders** (`df.global.world.manager_orders.all`): `id`, `name` (`dfhack.job.getManagerOrderName(o)`), `job_type`, `amount_left`, `amount_total`, `frequency`, `active`, `validated`, `workshop_id`, `conditions_count`.
- **Nobles** (`df.global.plotinfo.main.fortress_entity.positions.own` + `positions.assignments`): every fort role (`EXPEDITION_LEADER`, `MAYOR`, `MANAGER`, `BOOKKEEPER`, `BROKER`, `CHIEF_MEDICAL_DWARF`, `MILITIA_COMMANDER`, `MILITIA_CAPTAIN`, `SHERIFF`, `CAPTAIN_OF_THE_GUARD`, etc.) -> assigned dwarf `unit_id` + name (or `vacant`).
- **Burrows & Civ-Alert**: `df.global.plotinfo.burrows.list` + `reqscript('gui/civ-alert')` active state & alert burrows.
- **Military Squads** (`df.global.world.squads.all` where `entity_id == df.global.plotinfo.group_id`): `id`, `name` (`dfhack.military.getSquadName(sq.id)`), `members` (filled/10), `cur_alert_idx`, `orders` (`movest`, `kill_listst`, `trainst`, etc.), `uniform_ready_summary`.
- **Active DFHack Automation Plugins**: `isEnabled()` status for `labormanager`, `buildingplan`, `suspendmanager`, `prioritize`, `work-now`, `autofarm`, `tailor`, `autochop`, `autobutcher`, `autoslab`, `seedwatch`, `nestboxes`, `logistics`, `spectate`, `timestream`.

#### 6. `terrain` — Spatial Map Overview, Geology/Ores, ASCII Slices & Pathability (`obs_terrain.lua`)
- **`map_overview`** (`reveal_hidden=false`):
  - Map dimensions (`dfhack.maps.getTileSize()`), surface z-level range (scanning top-down for first non-`EMPTY` visible tile or wagon/citizen z-level), fort core centroid (median position of citizens + workshops), active z-levels (z-levels containing workshops, stockpiles, zones, dug floors, or stairways), surface water (brook/river/pond tile counts & centroid), tree count & nearest cluster, vertical stair columns.
- **`geology`** (`reveal_hidden=false`):
  - Fast per-z-level layer summary leveraging **native C++ `dfhack.maps.forEachTile`** (`Lua API.txt:2356`) + `block.block_events` (`mineral` events, verified in `locate-ore.lua:69–106`): soil z-levels (ideal for underground farms!), stone layers, light/heavy aquifers (`dfhack.maps.isTileAquifer` / `isTileHeavyAquifer`), discovered caverns (`world.features.map_features` filtered by visibility unless `reveal_hidden`), visible ore veins (`METAL_ORE` with sample coordinates).
- **`slice`** (params: `z`, `x1, y1, x2, y2` OR `center=(x,y)` + `w=60, h=40`, hard-capped at `100x100`, `reveal_hidden=false`):
  - Compact ASCII grid (1 char/tile) + legend + overlay metadata (units, buildings, designations in box):
    - `?` hidden (fog of war), ` ` open space, `#` solid rock wall, `,` soil wall, `.` floor/walkable ground, `+` constructed floor, `=` constructed wall, `r` ramp, `v` ramp top, `<` up stair, `>` down stair, `X` up/down stair, `T` tree, `"` shrub/plant, `~` water, `%` magma, `W` workshop/furnace, `S` stockpile, `F` farm plot, `n` furniture/door, `D` trade depot, `*` designated dig tile, `@` dwarf, `!` hostile!
- **`pathable`** (params: `x1,y1,z1`, `x2,y2,z2`):
  - Verified API: `dfhack.maps.canWalkBetween(pos1, pos2)` + `dfhack.maps.getWalkableGroup(pos1)` / `getWalkableGroup(pos2)` (note in response that DF refreshes walk groups when unpaused).

---

### 4.4 Action Layer (Real-Time Visible Orders — Verified DFHack 53.17-r1 Lua APIs)

Every mutating action is designed so **dwarves perform real work visibly in the Steam window** (no cheating via `dig-now` or `build-now`!).

#### 1. Simulation Pacing & Live Spectator Control (`act_sim.lua` + `df_agent/watch.py`)
| Action | Verified DFHack 53.17 Lua API | Behavior |
|---|---|---|
| `pause` / `unpause` | `dfhack.world.SetPauseState(true / false)` | Toggles live simulation cleanly. |
| `run_ticks <N>` | `dfhack.world.SetPauseState(false)` + `dfhack.timeout(N, 'ticks', function() dfhack.world.SetPauseState(true) end)` (cancelable token + optional early-stop on threat/mood/death!) | Advances the visible game by exactly `N` unpaused ticks (1 day = 1200 ticks), then auto-pauses cleanly so the agent can observe results without losing control! |
| `camera <x> <y> <z> [--highlight]` | `dfhack.gui.revealInDwarfmodeMap(xyz2pos(x,y,z), true, highlight)` | Smoothly centers the visible Steam camera on the site of the agent's latest project or battle. |
| `follow <unit_id \| off>` | `df.global.plotinfo.follow_unit = unit_id` (or `-1`) + `revealInDwarfmodeMap` | Locks the Steam camera onto a specific hero/moody/builder dwarf so Henri watches them live (`sitemap.lua:181–190`). |
| `spectate <on \| off \| config>` | `dfhack.run_command('enable'/'disable', 'spectate')` & `spectate set ...` | Turns DFHack's cinematic auto-director on/off (follows action/conflict/nicknamed dwarves + floating job/stress tooltips!). |
| `setfps <cap>` | `df.global.enabler.fps = cap; df.global.enabler.fps_per_gfps = cap / df.global.enabler.gfps` (`setfps.lua:27–28`) | Speeds up quiet digging (`60–100`) or slows battles (`20`) so Henri can savor combat! |
| `save` | `dfhack.run_script('quicksave')` | Triggers DF's asynchronous autosave checkpoint (Fortress mode only). |
| **`watch`** (Python CLI `df_cli.py watch --seconds 60`) | Polls `status` + `feed(since_id)` + `threats` every 1.5 s while unpaused | Streams live story beats to terminal/journal; slows FPS during combat; auto-pauses & returns immediately if an **interrupt condition** triggers (hostile spotted, dwarf killed, strange mood, starvation, caravan arrival, or `max_seconds`/`max_ticks` reached). |

#### 2. Designations (`act_build.lua`)
- **`dig`** (params: `x1,y1,z1,x2,y2,z2` or list of tiles; `mode`: `mine|channel|upstair|downstair|updownstair|ramp|remove_ramp|smooth|engrave|fortification|chop|gather|remove_construction|clear`; `priority`: 1–7 default 4; `warm=false`, `damp=false`):
  - **Recommended Implementation (Ockham + Vanilla-Safe):** Build an in-memory 3D grid table `{[z-z1]={[y-y1]={[x-x1]=qf_code}}}` and invoke `reqscript('quickfort').apply_blueprint{mode='dig', data=grid, pos={x=x1,y=y1,z=z1}, priority=priority, marker={warm=warm, damp=damp}}`!
  - **Why?** `internal/quickfort/dig.lua` (verified lines 155–570) already handles EVERY DF v53 edge case cleanly: map-edge protection, hidden-tile blind designation, tree chopping via `dfhack.designations.markPlant(plant)`, smoothing/engraving hard-stone checks, `block_square_event_designation_priorityst`, `warmdamp.addTileWarmDig`/`addTileDampDig`, setting `block.flags.designated = true`, and returning exact tile statistics!
  - Immediately follow with `dfhack.job.checkDesignationsNow()` so miners wake up on the next frame!
- **`cancel_dig`**: Calls `apply_blueprint` with `mode='dig', command='run'` using code `'x'` (clears designations & resets priority).

#### 3. Blueprints, Constructions & Buildings (`act_build.lua`)
- **`blueprint`** (params: `mode`: `dig|build|place|zone`, `pos: {x,y,z}`, `rows: list[str]` (2D CSV grid or multi-z dict), `command`: `run|orders|undo`, `dry_run=false`, `auto_orders=false`):
  - Direct wrapper over `reqscript('quickfort').apply_blueprint(...)`! Supports BOTH ad-hoc grids synthesized on the fly by the LLM AND built-in/custom CSV library blueprints (`quickfort run ...`).
- **`build`** (params: `kind` (human-friendly alias table covering all workshops, furnaces, furniture, farm plots, walls, floors, stairs, ramps, fortifications, bridges, trade depot, wells, levers, traps, cages, nest boxes, slabs, statues, bookcases, display cases), `pos: {x,y,z}`, `w`, `h`, `direction`, `do_now=false`, `auto_order=false`, `dry_run=false`):
  - Maps friendly names (`"carpenter"`, `"mason"`, `"still"`, `"kitchen"`, `"craftsdwarf"`, `"mechanic"`, `"butcher"`, `"tanner"`, `"farmer"`, `"smelter"`, `"wood_furnace"`, `"metalsmith"`, `"farm_plot"`, `"trade_depot"`, `"bed"`, `"table"`, `"chair"`, `"door"`, `"coffin"`, `"cabinet"`, `"chest"`, `"statue"`, `"lever"`, `"cage_trap"`, `"wall"`, `"floor"`, `"updown_stair"`, `"bridge_north"`, `"well"`, etc.) directly to `quickfort`'s verified `building_db_raw` codes (`wc`, `wm`, `wl`, `wz`, `wr`, `wt`, `wu`, `wn`, `ww`, `es`, `ew`, `wf`, `p`, `D`, `b`, `t`, `c`, `d`, `n`, `f`, `h`, `s`, `Tl`, `Tc`, `Cw`, `Cf`, `Cx`, `gw`, `l`, etc.)!
  - **Automatically ensures `buildingplan` is enabled** (`require('plugins.buildingplan').setEnabled(true)`) before placing so buildings are cleanly placed in planned mode even before materials are finished, then calls `buildingplan.scheduleCycle()` + `dfhack.job.checkBuildingsNow()`!
  - If `auto_order=true`, also invokes `quickfort.apply_blueprint{..., command='orders'}` to queue missing furniture/blocks in the manager!
  - Returns created building ID(s), coordinates, `planned` status, and any skipped/unsuitable tiles with exact diagnostic reason!
- **`set_farm`** (params: `building_id`, `crops: {spring?, summer?, autumn?, winter?}` plant IDs like `"MUSHROOM_HELMET_PLUMP"` or `"fallow"`):
  - Looks up `df.building.find(id)` (`FarmPlot`), resolves plant IDs in `df.global.world.raws.plants.all`, sets `bld.plant_id[0..3]`, and optionally calls `autofarm_setFarmExcluded(id, true)` so `autofarm` doesn't overwrite a manual choice.
- **`deconstruct`** (params: `building_id`): `dfhack.buildings.deconstruct(bld)` (guards against deconstructing currently selected UI building!).

#### 4. Stockpiles, Activity Zones & Pastures (`act_zones.lua`)
- **`stockpile`** (params: `x1,y1,z1,x2,y2,z2`, `preset` (e.g. `wood`, `stone`, `food`, `refuse`, `furniture`, `finished_goods`, `bars_blocks`, `gems`, `cloth`, `leather`, `weapons`, `armor`, `ammo`, `corpses`, `animals`, or any `library/*.dfstock` preset like `booze`, `seeds`, `metalore`, `preparedmeals`, `blocks`, `custom`), `name`, `max_barrels`, `max_bins`, `max_wheelbarrows`, `give_to`, `take_from`, `logistics` (`melt|trade|dump|train`)):
  - Uses `quickfort.apply_blueprint{mode='place', ...}` OR direct `dfhack.buildings.constructBuilding{type=df.building_type.Stockpile, abstract=true, ...}` + `require('plugins.stockpiles').import_settings(...)` (verified in `internal/quickfort/place.lua:270–311`) + `dfhack.job.checkBuildingsNow()`.
  - Returns `stockpile_id`, `stockpile_number`, tile count, and container settings.
- **`zone`** (params: `x1,y1,z1,x2,y2,z2`, `kind`: `meeting|bedroom|dining|pasture|pit|pond|water|dungeon|fishing|sand|clay|office|dormitory|barracks|archery|dump|training|tomb|gather`, `name`, optional `location`: `{type: 'tavern'|'hospital'|'temple'|'library'|'guildhall', allow: 'citizens'|'residents'|'visitors', profession?}`, `assigned_unit_id`):
  - Uses `quickfort.apply_blueprint{mode='zone', ...}` (verified in `internal/quickfort/zone.lua:104–384`), which cleanly constructs `df.building_type.Civzone` AND instantiates `df.abstract_building_*st` site locations (Tavern/Hospital/Temple/Library/Guildhall) with proper `site.buildings` registration, `BitArray` flags, and `zone:categorize(true)`!
  - Returns created `zone_id` and `location_id`.
- **`assign_pasture`** (params: `zone_id`, `unit_ids` OR `filter`: `"all_grazers"|"all_livestock"|"all_egglayers"|"race:<RACE>"`):
  - Verified directly from `hack/lua/plugins/zone.lua:754–780, 973–982`: detaches any previous `general_ref_building_civzone_assignedst`, allocates `df.new(df.general_ref_building_civzone_assignedst)` with `building_id = zone.id`, inserts into `unit.general_refs`, and inserts `unit.id` into `zone.assigned_units` via `utils.insert_sorted`. Immediately triggers dwarves to visibly lead animals to pasture!

#### 5. Work Orders, Nobles, Levers & Automation (`act_mgmt.lua`)
- **`order_add`** (params: `job` e.g. `"BrewDrink"`, `"PrepareMeal"`, `"ConstructBed"`, `"MakeDoor"`, `"MakeBarrel"`, `"MakeRockPot"`, `"MakeBin"`, `"ConstructMechanisms"`, `amount`, `frequency`: `OneTime|Daily|Monthly|Seasonally|Yearly`, `material`, `item_type`, `item_subtype`, `reaction`, `item_conditions`, `workshop_id`):
  - Calls `reqscript('workorder').create_orders({spec}, true)` (verified in `hack/scripts/workorder.lua:167–385`), which handles `manager_order_next_id`, `dfhack.matinfo.find`, `item_conditions`, and `world.manager_orders.all:insert('#', order)`.
- **`order_import <preset>`**: `dfhack.run_command_silent('orders', 'import', preset)` (e.g. `library/basic`, `library/rockstock`, `library/furnace`, `library/military`), plus `orders sort` / `orders recheck`.
- **`order_cancel <order_id>`**: Finds and erases matching order from `df.global.world.manager_orders.all` and calls `order:delete()`.
- **`appoint_noble`** (params: `role` e.g. `MANAGER`, `BOOKKEEPER`, `BROKER`, `CHIEF_MEDICAL_DWARF`, `MILITIA_COMMANDER`, `SHERIFF`, `CAPTAIN_OF_THE_GUARD`, `unit_id` or `"best"`):
  - Verified pattern (`make-monarch.lua:13–39` & `emigrate-nobles.lua:249`): locates `position` in `df.global.plotinfo.main.fortress_entity.positions.own` matching `code == role`, finds or creates the `entity_position_assignment` in `positions.assignments`, detaches any prior holder's `histfig_entity_link_positionst`, sets `assignment.histfig = unit.hist_figure_id`, and inserts a fresh `df.histfig_entity_link_positionst` on the target dwarf's `historical_figure`!
  - If `unit_id == "best"`, picks the highest-skilled citizen for the role (e.g. Organizer for Manager, Record Keeper for Bookkeeper, Appraiser/Negotiator for Broker, Diagnostician for Chief Medical Dwarf).
- **`pull_lever`** (params: `lever_id`, `urgent=true`): Calls `reqscript('lever').leverPullJob(lever, urgent)` (visibly queues a dwarf job; never uses `instant` unless debugging).
- **`automation`** (params: `preset`: `"starter"|"full_helpers"|"minimal"` OR `plugin`, `enable: bool`, `args`):
  - One-command fortress QoL bootstrap (`starter` preset):
    1. `labormanager enable` (`autolabor mode modern`)
    2. `enable buildingplan`
    3. `enable suspendmanager`
    4. `prioritize -a defaults`
    5. `enable work-now`
    6. `ban-cooking booze tallow seeds`
    7. `enable seedwatch`
    8. `enable nestboxes`
    9. `enable autofarm`
    10. `enable autochop` (target 120)
    11. `enable autobutcher`
    12. `enable autoslab`
    13. `enable tailor`
    14. `enable timestream`
    15. `enable spectate` (optional, for Henri's live viewing!)

#### 6. Military, Squads, Burrows & Civilian Alerts (`act_military.lua`)
- **`burrow_box`** (params: `name`, `x1,y1,z1,x2,y2,z2`, `mode`: `add|remove|clear`):
  - Finds via `dfhack.burrows.findByName(name)` or creates a new `df.burrow` in `df.global.plotinfo.burrows.list`, then paints tiles with `dfhack.burrows.setAssignedTile(burrow, pos, true/false)`.
- **`civ_alert`** (params: `action`: `sound|clear|add_burrow|remove_burrow`, `burrow_name`):
  - Calls public API verified in `hack/scripts/gui/civ-alert.lua:20–49`: `add_civalert_burrow(id)`, `remove_civalert_burrow(id)`, `sound_alarm()`, `clear_alarm()`.
- **`squad_create`** (params: `name`, `leader_unit_id`):
  - Allocates/finds a vacant `MILITIA_CAPTAIN` (or `MILITIA_COMMANDER` for first squad) assignment in `fortress_entity.positions.assignments`, assigns `leader_unit_id`, calls `dfhack.military.makeSquad(assignment.id)` (`Lua API.txt:1979`), and sets `squad.name.nickname = name`.
- **`squad_assign`** (params: `squad_id`, `unit_id`, `action`: `add|remove`):
  - Verified API: `dfhack.military.addToSquad(unit_id, squad_id, -1)` / `dfhack.military.removeFromSquad(unit_id)`.
- **`squad_order`** (params: `squad_id`, `order`: `move|kill|cancel`, `pos: {x,y,z}`, `target_unit_ids: [int]`):
  - Clears previous `squad.orders` safely (deleting replaced order objects), activates squad schedule alert (`squad.cur_alert_idx = 1` for Active/Training when issuing `move`/`kill`, `0` on `cancel`), and pushes `df.squad_order_movest` (`pos = xyz2pos(...)`) or `df.squad_order_kill_listst` (`units` populated after fog-of-war check!).

#### 7. Raw Escape Hatch (`df_agent_bridge.lua`)
- **`lua <expression_or_chunk>`**: Executes arbitrary Lua inside DFHack with `load(...)`, returning serialized result + stdout logs. Essential for rapid debugging and inspecting unfamiliar v53 fields during self-improvement.
- **`cmd <dfhack_command> [args...]`**: Executes any DFHack command via `dfhack.run_command_silent(...)`, returning stdout + `CR_*` status code.

---

## 5. Installation, Autonomous Play Loop & Self-Improvement Ergonomics

### 5.1 Zero-Touch Idempotent Install (`df_cli.py install`)
- Reads `<DF_INSTALL_DIR>\dfhack-config\script-paths.txt` (path configurable via `--df-dir` / `DF_DIR`, auto-detected across common Steam library roots).
- Appends `+<REPO_ROOT>/lua` if not already present (idempotent, never overwrites existing lines; `+` gives priority search order per `script-paths.txt:3`).
- If Dwarf Fortress is **already running** (port `5000` reachable), immediately sends `RunCommand("lua", ["require('script-manager').reload()"])` (`Lua API.txt:6999`) so DFHack discovers `df_agent_bridge.lua` live with **zero game restart required**!
- Verifies connectivity with `df_agent_bridge status` and reports DF version, DFHack version, and loaded fortress status.

### 5.2 Real-Time Autonomous Overseer Loop (Live Viewing Experience for Henri)

```mermaid
flowchart LR
    A["1. Orient<br/>status + map_overview + geology"] --> B["2. Inspect<br/>feed(since_id) + fort + stocks + units"]
    B --> C["3. Decide & Narrate<br/>Log strategic goal in fortress_journal.jsonl"]
    C --> D["4. Act Visibly<br/>dig / build / stockpile / zone / orders / camera"]
    D --> E["5. Live Watch<br/>unpause + spectate/follow + poll feed & threats"]
    E -->|"Alert / Interval Done"| F["6. Reflect & Self-Improve<br/>Auto-pause on crisis, log errors to lessons.json"]
    F --> B
```

1. **Bootstrap Phase (Tick 0 of a new embark):** Run `status` -> `map_overview` -> `geology` -> `units` -> `stocks`. Enable DFHack `starter` helpers (`labormanager`, `buildingplan`, `suspendmanager`, `prioritize`, `work-now`, `ban-cooking`, `seedwatch`, `nestboxes`, `autofarm`, `autochop`, `autobutcher`, `autoslab`, `tailor`, `timestream`). Appoint Manager, Bookkeeper, Broker, Chief Medical Dwarf. Designate surface pasture for grazers, dig entrance + underground soil farm + workshop hall + dormitory/dining hall, place core workshops & stockpiles, import `library/basic` orders, and point the Steam camera at the entrance.
2. **Live Watch Phase:** Unpause and let dwarves work visibly in real time (`df_cli.py watch --seconds 30 --spectate`) while Henri watches! During watch:
   - `spectate` smoothly follows busy dwarves (or switches to combat with `setfps 20`).
   - `watch` drains `feed(since_id)`, appending notable story beats (migrants, artifacts, fights, deaths, moods, trade caravans) to `state/fortress_journal.jsonl`.
   - Any critical trigger (invader/megabeast, dwarf death, strange mood, starvation, stranded dwarf) immediately auto-pauses and wakes the agent!
3. **Self-Improvement Loop (`state/lessons.json`):**
   - Whenever any action returns `ok=false` or fails to produce its expected effect (e.g., a workshop placed on mud/boulder, a pasture lacking grass, an invalid `job_type`, an unhandled v53 struct field), the agent logs a structured entry to `state/lessons.json`:
     ```json
     {
       "timestamp": "2026-12-30T11:15:00Z",
       "fort": "Boatmurdered",
       "year_tick": 14200,
       "action": "build",
       "error_code": "INVALID_ARG",
       "symptom": "FarmPlot rejected on stone floor",
       "root_cause": "Tile at z=142 was diorite, not soil or mud",
       "fix_applied": "Use geology sensor to pick soil z-level before placing farm_plot",
       "bridge_patch_needed": false
     }
     ```
   - Recurring `bridge_patch_needed: true` entries directly drive surgical upgrades to `lua/internal/df_agent/*.lua` (reloaded live in DFHack with zero restart via `script-manager.reload()`!).

---

## 6. Proposed Disjoint Implementation Split

To parallelize cleanly without merge conflicts, implementation splits into **3 strictly disjoint modules**:

| Workstream | Owned Files (Strictly Disjoint) | Core Deliverable |
|---|---|---|
| **Stream 1 — Python RPC Core, Installer & CLI Shell** | `df_agent/__init__.py`, `df_agent/rpc.py`, `df_agent/client.py`, `df_agent/installer.py`, `df_agent/journal.py`, `df_agent/watch.py`, `df_agent/formatters.py`, `df_cli.py` | Zero-dep native DFHack TCP RPC client (`127.0.0.1:5000`, `RunCommand` ID `1`), sentinel JSON decoder, `install` script-path registrar + live reload, `watch` real-time loop, journal/lessons persistence, compact CLI with `--json` and human output. |
| **Stream 2 — DFHack Lua Bridge: Dispatcher & Observation Layer** | `lua/df_agent_bridge.lua`, `lua/internal/df_agent/util.lua`, `lua/internal/df_agent/obs_status.lua`, `lua/internal/df_agent/obs_units.lua`, `lua/internal/df_agent/obs_economy.lua`, `lua/internal/df_agent/obs_terrain.lua` | Top-level Fail-Fast JSON dispatcher + all read sensors (`status`, `feed`, `units`, `unit_detail`, `threats`, `moods`, `stocks`, `fort`, `map_overview`, `geology`, `slice`, `pathable`) + raw `lua`/`cmd` escape hatches. |
| **Stream 3 — DFHack Lua Bridge: Action Layer & Starter Blueprints** | `lua/internal/df_agent/act_sim.lua`, `lua/internal/df_agent/act_build.lua`, `lua/internal/df_agent/act_zones.lua`, `lua/internal/df_agent/act_mgmt.lua`, `lua/internal/df_agent/act_military.lua`, `blueprints/*.csv` | All real-time visible actions (`pause`, `unpause`, `run_ticks`, `camera`, `follow`, `spectate`, `setfps`, `save`, `dig`, `cancel_dig`, `blueprint`, `build`, `set_farm`, `deconstruct`, `stockpile`, `zone`, `assign_pasture`, `order_*`, `appoint_noble`, `pull_lever`, `automation`, `burrow_box`, `civ_alert`, `squad_*`) + starter blueprints. |

**Manual Live Verification Plan (Zero Unit Tests / Zero Mocks):**
1. Run `python df_cli.py install` and verify `script-paths.txt` + live reload against the running Dwarf Fortress Steam window.
2. Execute live smoke checks via `df_cli.py`: `status`, `map-overview`, `geology`, `slice`, `units`, `stocks`, `fort`, `feed` on an active fort.
3. Issue real visible orders (`automation starter`, `dig`, `build`, `stockpile`, `zone`, `order-add`, `camera`, `follow`, `unpause`, `watch`) and visually confirm in the live Steam window that dwarves pick up and perform the work.
