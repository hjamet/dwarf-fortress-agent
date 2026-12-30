# Autonomous Gameplay Skill — Dwarf Fortress Steam Edition

Play **Dwarf Fortress Steam Edition (v53.18+ with DFHack)** in 100% autonomous normal mode via `df_cli.py` (native DFHack TCP RPC `127.0.0.1:5000`, zero MCP context bloat).

## Strict Fair-Play & Save Safety Invariants

1. **Native-Equivalent Actions Only (Zero Cheating):** Only execute actions a human player can perform through vanilla game menus (designations, buildings/workshops/furniture via `buildingplan`, farms, stockpiles, zones, pastures, manager orders, native Work Details, noble appointments, levers, burrows, squads, civilian alerts). Never invoke cheat/speed/spoiler commands (`reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `spawnunit`, `teleport`, `full-heal`, `cursecheck`, `showmood`, `prospector`, `locate-ore`, etc. — hard-blocked with `FAIR_PLAY_VIOLATION`).
2. **Strict Fog-of-War & Anti-Spoiler Sensors:** Never expose hidden tiles, unrevealed ores/caverns/aquifers, `hidden_in_ambush` / `isHidden` enemies, or disguised vampire/werebeast/spy identities (`getVisibleName` only).
3. **Save Isolation:** Always run `python df_cli.py backup-saves` before starting a new autonomous world and never overwrite the user's existing personal saves.

## Autonomous Turn Loop

1. **Orient:** Run `status`, `feed`, `map-overview`, `geology`, `units --group all`, `stocks`, `fort`, and `slice <z>`.
2. **Survive First:**
   - Create a grassy surface pasture and run `assign-pasture <id> --filter all_grazers`.
   - Ban cooking booze, tallow, and seeds (`automation --preset starter`).
   - Appoint `MANAGER`, `BOOKKEEPER`, `BROKER`, and `CHIEF_MEDICAL_DWARF`.
   - Probe underground **one z-level at a time** to detect aquifers safely before expanding.
   - Build underground Plump Helmet & Pig Tail farms, indoor Dormitory (1 bed/dwarf), Dining Hall (1 chair per table), Overseer Office, indoor workshops, Trade Depot, and keep drinks stocked (`> 40` per 10 dwarves).
   - Prepare defenses (drawbridge + lever, safe civilian burrow + `civ-alert`, cage traps, hospital, military squad) as migrant waves grow the fort.
3. **Continuous Live Real-Time Pacing (No Waiting Pause):** Run `python df_cli.py watch --seconds 120 --leave-running --spectate` so dwarves keep working continuously in the visible Steam window without pausing to wait for human approval. Combat automatically slows to `setfps 20`, and pauses occur only on genuine survival crises (invaders, deaths, strange moods, starvation, dehydration) before unpausing right after mitigation.
4. **Purely Calendar-Driven Monthly Save & Chronicle (Zero Arbitrary Rules):** `watch` and `status` mechanically trigger a quicksave and emit `MONTHLY_CHRONICLE_DUE` on every DF in-game month rollover (every 28 days, zero ad-hoc event thresholds). At each new month, update the fortress chronicle note and run `python df_cli.py chronicle-mark` to reset the monthly reminder. Whenever any command fails or behaves unexpectedly, invoke the Self-Improvement Skill before resuming.
