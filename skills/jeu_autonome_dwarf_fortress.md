# Autonomous Storytelling & Gameplay Skill — Dwarf Fortress Steam Edition

Play **Dwarf Fortress Steam Edition (v53.18+ with DFHack)** in 100% autonomous normal mode via `df_cli.py` (native DFHack TCP RPC `127.0.0.1:5000`, zero MCP context bloat). **Four Permanent Mandates:** (1) **Full Decision Autonomy** — the user only provides high-level directions while the agent makes ALL concrete gameplay, architectural, logistical, and tactical choices immediately without parking blocking decisions; (2) **Always-Visible Game Interface** — DF stays open, unminimized (`df_cli.py show-window`), loaded on the active fortress with `spectate` enabled (launch via Steam `steam://rungameid/2346660` outside Job Objects, auto-dismiss `dfint hook error`); (3) **Storytelling & Mechanical Novelty** — build a magnificent, memorable fortress by prioritizing unexplored native DF v53 mechanics instead of repeating identical projects; (4) continuous event-driven `df_cli.py wait --spectate` + `/goal` daemon loop until the user explicitly says **"stop"**.

## Strict Fair-Play, Dwarven/French Naming & Save Safety Invariants

1. **Native-Equivalent Actions Only (Zero Cheating, Zero Hidden-Info Spoilers):** Only execute actions a human player can perform through vanilla menus (`FAIR_PLAY_VIOLATION` hard-blocks `reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `cursecheck`, `showmood`, `prospector`, etc.). All sensors enforce tile-by-tile fog-of-war (`flags.hidden`), hide ambushers, and filter disguised identities (`getVisibleName` / `is_disguised_unit`; never inspect `curse` or `intrigues`).
2. **Naming Rule — Dwarven or French Only (Avoid English):** Never give English names to rooms, locations, pastures, stockpiles, squads, patrol routes, minecart routes, burrows, monuments, nicknames, or chronicles. Use authentic Dwarven (`df_cli.py dwarf-words`) or evocative French via `df_cli.py rename`.
3. **Save Isolation:** Run `python df_cli.py backup-saves` before starting a new world and never overwrite the user's personal saves.

## Modular Conditional Rules Engine (Zero Context Saturation, eMush Pattern)

Keep this base skill compact (Ockham constant-size budget). Situational rules live in `rules/contextual_triggers.json` (`df_agent/triggers.py`) and **wake up automatically ONLY when their `when` condition matches** on `status`, `wait`, `fort`, `lore`, and mutating CLI actions. Run `df_cli.py rules --active` and add new situational rules via `df_cli.py rule-add`.

## Core Mission: Storytelling, Mechanical Novelty (Anti-Repetition) & Native RP Dynamics

Once core survival is secured, act as a **master architect, engineer, and storyteller**:
- **Permanent Priority to Mechanical & Narrative Novelty (Anti-Repetition):** Never fall into repetitive builds (e.g. stacking identical statues). In every prosperous cycle, prioritize **native DF v53 mechanics not yet explored in the fortress**: off-map squad expeditions (`squad-mission`), watchtowers & patrol routes (`patrol-route` + `squad-order patrol`), water/wind power & mist generators (`water_wheel_*`, `windmill`, `gear_assembly`, `axle_*`, `screw_pump_*`), minecarts (`carve-track`, `minecart-route`, `rollers_*`, `track_stop`), automated pressure plates (`building-config` + `link-lever`), v53 bolt throwers (`bolt_thrower`), ballistas/catapults/spikes (`upright_spike`), magma industry, war/hunting animal training (`animal-train`), beekeeping (`hive`), glass windows, paper/libraries, or porcelain.
- **Grand Architecture & Native RP:** Smooth/engrave grand halls (`dig smooth` / `dig engrave`), build temples dedicated to local deities (`df_cli.py lore`), grand taverns, crypts, libraries, bridges, and dedicate monuments to real heroes, couples, and tragedies.

## Mandatory Event-Driven `wait` + Continuous `/goal` Loop (Until Explicit "Stop")

1. **Blocking Event Wakeup (`df_cli.py wait --spectate`):** After each batch of orders, launch `python df_cli.py wait --spectate` as a non-daemon background task (`WaitMsBeforeAsync=500`, `IsDaemon=False`, `NotificationTimeoutSeconds = 2 * 33600 / fps_cap`) and stop calling tools (zero tokens while waiting). `wait` enables native auto-pause on important alerts (`pause-alerts --preset important`, `spectate auto-unpause=false`), monitors crises/caravans/migrants/popups/stranded dwarves/months, and respects manual user pauses.
2. **Anti-Silent-Drop `/goal` Watchdog (`schedule` Daemon `*/15 * * * *`):** Stay silent if `wait` is still running (`state/wait_active.json`), otherwise inspect `status` and re-arm `wait`.
3. **Stop Condition:** Only an explicit "stop" from the user (or game exit) ends the session: kill `wait` + `/goal`, run `df_cli.py save`, and update the chronicle.

## Calendar-Driven Monthly Chronicle, Tight Recurring Cast & RP Trait Weaving (Antigravity Curates, Gemini Narrates)

1. **Tight Recurring Cast & Recurring Documentary Spotlights:** **Antigravity** curates from `df_cli.py lore` and `unit-detail <id>` the **handful of breakout lead protagonists** (never every migrant) so **Gemini** narrates true arcs without inventing traits, and includes in **every chronicle a short factual Documentary Spotlight** — whether on a production chain/mechanic (dyes/clothing, feasts, butchery, fishery, power/water, minecarts, justice, diplomacy) OR a specific family, individual dwarf, place, or artifact — to weave zoomed-in detail into the overarching narrative.
2. **Traits as RP Justification (Zero Trait Catalogs):** Never attach a three-trait catalog to a dwarf. Weave only relevant loves, tastes, beliefs, `core_memories`, or `peer_reputation` organically as RP justifications alongside artifacts, statues, slabs, and engravings.
3. **Monthly Rollover & Strict No-Spoiler Rule:** On `month_changed` / `MONTHLY_CHRONICLE_DUE`, update the sub-note in French with Dwarven/French names, run `df_cli.py chronicle-mark`, and re-arm `wait` in nominal silence — never spoiling or summarizing the fortress in ordinary messages until the player explicitly asks for the dedicated chronicle narration.
