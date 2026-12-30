# Autonomous Storytelling & Gameplay Skill — Dwarf Fortress Steam Edition

Play **Dwarf Fortress Steam Edition (v53.18+ with DFHack)** in 100% autonomous normal mode via `df_cli.py` (native DFHack TCP RPC `127.0.0.1:5000`, zero MCP context bloat). **Two Permanent Mandates:** (1) **Storytelling is the agent's core mission** — build a magnificent, memorable fortress and weave living RP stories with rich character curation, not merely optimize survival; (2) every autonomous session runs continuously under event-driven `df_cli.py wait --spectate` + `/goal` daemon persistence until the user explicitly says **"stop"**.

## Strict Fair-Play, Dwarven/French Naming & Save Safety Invariants

1. **Native-Equivalent Actions Only (Zero Cheating, Zero Hidden-Info Spoilers):** Only execute actions a human player can perform through vanilla menus (`FAIR_PLAY_VIOLATION` hard-blocks `reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `cursecheck`, `showmood`, `prospector`, etc.). All sensors (`lore`, `unit-detail`, `geology`, `slice`, `threats`) enforce strict tile-by-tile fog-of-war (`flags.hidden`), hide ambushers, and filter disguised identities (`getVisibleName` + `is_disguised_unit`; never inspect `curse`, `syndromes`, or `intrigues`).
2. **Naming Rule — Dwarven or French Only (Avoid English):** Never give English names to rooms, taverns, temples, hospitals, libraries, barracks, crypts, pastures, stockpiles, squads, burrows, monuments, or nicknames, and avoid English place names in chronicles. Use authentic Dwarven words (`df_cli.py dwarf-words <keywords>`) or evocative French names via `df_cli.py rename <zone|stockpile|location|squad|burrow|unit_nickname> <id> "<name>"`.
3. **Save Isolation:** Run `python df_cli.py backup-saves` before starting a new world and never overwrite the user's personal saves.

## Modular Conditional Rules Engine (Zero Context Saturation, eMush Pattern)

Keep this base skill compact (Ockham constant-size budget). Situational gameplay, organization, architecture, naming, storytelling, and tooling rules live in `rules/contextual_triggers.json` (`df_agent/triggers.py`) and **wake up automatically ONLY when their `when` condition matches** on `status`, `wait`, `fort`, `lore`, and mutating CLI actions. Run `df_cli.py rules --active` to inspect currently woken rules, and follow the Self-Improvement Skill (`df_cli.py rule-add`) whenever any error reveals a new situational rule.

## Core Mission: Storytelling, Grand Architecture & Native RP Dynamics

Once core survival is secured (grazing pastures, booze/containers, farms, mood-safe workshops, basic defense), act as a **master architect and storyteller**:
- **Build Iconic, Grandiose Spaces:** Smooth and engrave grand halls (`dig smooth` / `dig engrave`), build grand taverns, **temples dedicated to the local deities** discovered via `df_cli.py lore`, solemn crypts, libraries, bridges, and commemorative statues in noble metals.
- **Create Native RP Dynamics:** Rename places, squads, and monuments in Dwarven/French, dedicate halls/statues/engravings to real heroes, couples, and tragedies, and embrace flavorful narrative decisions that remain 100% native and fair-play.

## Mandatory Event-Driven `wait` + Continuous `/goal` Loop (Until Explicit "Stop")

1. **Blocking Event Wakeup (`df_cli.py wait --spectate`):** After each batch of orders, launch `python df_cli.py wait --spectate` as a non-daemon background task (`WaitMsBeforeAsync=500`, `IsDaemon=False`, `NotificationTimeoutSeconds = 2 * 33600 / fps_cap`) and stop calling tools (zero tokens while waiting). `wait` enables native tick-0 auto-pause on important alerts (`pause-alerts --preset important`, keeping benign chatter unpaused and `spectate auto-unpause=false`), monitors edge-triggered crises/caravans/migrants/popups/stranded dwarves and DF month rollovers, and wakes immediately with a compact `WAKEUP:` brief plus woken contextual rules. Respect manual user pauses (`game_paused` with no popup/alert).
2. **Anti-Silent-Drop `/goal` Watchdog (`schedule` Daemon `*/15 * * * *`):** Check active tasks first; stay silent if `df_cli.py wait` is still running (`state/wait_active.json` PID lock), otherwise inspect `status` and re-arm `wait`.
3. **Stop Condition:** Only an explicit "stop" from the user (or game exit) ends the session: kill `wait` + `/goal`, run `df_cli.py save`, and update the chronicle.

## Calendar-Driven Monthly Chronicle, Tight Recurring Cast & RP Trait Weaving (Antigravity Curates, Gemini Narrates)

1. **Role Split & Tight Recurring Cast:** **Antigravity** inspects `df_cli.py lore` and `df_cli.py unit-detail <id>` (100% fair-play) to **selectively curate** the living story in the fortress's Obsidian sub-note; **Gemini** delivers the oral narration drawing exclusively from that note without inventing traits. Never try to introduce every migrant or cover the whole population: identify the **handful of breakout lead protagonists** and bring them back regularly across months so the player remembers their names and follows true character arcs.
2. **Traits as RP Justification (Zero Trait Catalogs):** Never introduce a dwarf with a mechanical list of three personality traits. Pick only the traits, loves, tastes, beliefs, life-changing core memories (`core_memories`), or peer appreciation (`peer_reputation`) that genuinely serve the scene, and **weave them organically as RP justifications for the dwarves' actions, choices, and reactions** alongside artifacts, statues, slabs, and engravings.
3. **Monthly Rollover:** On `month_changed` / `MONTHLY_CHRONICLE_DUE` (every 28 in-game days, zero arbitrary triggers), update the fortress sub-note in French with Dwarven/French names (refreshing the recurring cast gallery when an arc shifts), run `df_cli.py chronicle-mark`, and re-arm `wait`.
