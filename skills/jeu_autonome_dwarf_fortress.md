# Autonomous Gameplay Skill — Dwarf Fortress Steam Edition

Play **Dwarf Fortress Steam Edition (v53.18+ with DFHack)** in 100% autonomous normal mode via `df_cli.py` (native DFHack TCP RPC `127.0.0.1:5000`, zero MCP context bloat). **Mandatory Permanent Rule:** every autonomous play session MUST launch and run coupled with continuous **`/goal` persistence** (recurring `schedule` daemon heartbeat) so the agent keeps playing indefinitely until the user explicitly says **"stop"** — never exiting silently after one finite turn or leaving the game stalled on a modal announcement popup.

## Strict Fair-Play & Save Safety Invariants

1. **Native-Equivalent Actions Only (Zero Cheating):** Only execute actions a human player can perform through vanilla game menus (designations, buildings/workshops/furniture via `buildingplan`, farms, stockpiles, zones, pastures, manager orders, native Work Details, noble appointments, levers, burrows, squads, civilian alerts). Never invoke cheat/speed/spoiler commands (`reveal`, `dig-now`, `build-now`, `fastdwarf`, `work-now`, `timestream`, `createitem`, `spawnunit`, `teleport`, `full-heal`, `cursecheck`, `showmood`, `prospector`, `locate-ore`, etc. — hard-blocked with `FAIR_PLAY_VIOLATION`).
2. **Strict Fog-of-War & Anti-Spoiler Sensors:** Never expose hidden tiles, unrevealed ores/caverns/aquifers, `hidden_in_ambush` / `isHidden` enemies, or disguised vampire/werebeast/spy identities (`getVisibleName` only).
3. **Save Isolation:** Always run `python df_cli.py backup-saves` before starting a new autonomous world and never overwrite the user's existing personal saves.

## Mandatory Continuous `/goal` Persistence Loop (Until Explicit "Stop")

1. **Arm the `/goal` Heartbeat Immediately:** Whenever starting or resuming a fortress, arm a persistent recurring `schedule` daemon (`CronExpression="*/5 * * * *"`, `IsDaemon=True`, calibrated to 1 DF month = `33,600 ticks ≈ 5.6 min` at 100 FPS) so the agent wakes up automatically without polling loops and never drops supervision until the user explicitly says **"stop"**.
2. **Context-Sober Heartbeat Routine:** On each wakeup, run only compact `df_cli.py status` and `df_cli.py feed --limit 40` (avoid verbose `--json` dumps on routine ticks). Inspect `Popups:` in `status`: if DF auto-paused on a benign popup (artifact, migrants, caravan, season) with zero active threats, respond to the event and immediately restore `spectate on` + `unpause`.
3. **Stop Condition:** Only an explicit "stop" command from the user (or game exit) ends the `/goal` loop (`df_cli.py save`, clean pause if requested, chronicle update, and cancel the recurring schedule).

## Autonomous Turn Loop

1. **Orient:** Run `status`, `feed`, `map-overview`, `geology`, `units --group all`, `stocks`, `fort`, and `slice <z>`.
2. **Survive First:**
   - Create a grassy surface pasture and run `assign-pasture <id> --filter all_grazers` (and re-check after births).
   - Ban cooking booze, tallow, and seeds (`automation --preset starter`), keep empty rock pots/barrels stocked so brewing never stalls, and diversify crops (Plump Helmets, Cave Wheat, Pig Tails).
   - Appoint `MANAGER`, `BOOKKEEPER`, `BROKER`, and `CHIEF_MEDICAL_DWARF`, and assign the Manager's Office (`assign-zone`) before reaching 20 citizens.
   - Probe underground **one z-level at a time** to seal aquifers safely before expanding.
   - **Proactive Strange Mood Protection:** Build all mood-claimable workshops early (Glass Furnace + sand bags, Kiln, Butcher, Tanner, Leatherworks, Clothier, Bowyer alongside Carpenters/Masons/Craftsdwarfs/Jewelers/Forge/Mechanics/Loom) so no dwarf goes insane for lack of a workshop.
   - Build underground Dormitory & private bedrooms, Dining Hall (1 chair per table), Tavern, Temple, Hospital, Tomb, Trade Depot + underground Armory stockpiles, Drawbridge + Lever, Cage Traps, Safe Burrow + `civ-alert`, and active Military Squads.
3. **Continuous Live Real-Time Pacing (No Waiting Pause):** Use `python df_cli.py watch --seconds 120 --leave-running --spectate` during active play and leave the fort running continuously between `/goal` heartbeats. Combat automatically slows to `setfps 20`, and pauses occur only on genuine survival crises (invaders, deaths, strange moods, starvation, dehydration) before unpausing right after mitigation.
4. **Purely Calendar-Driven Monthly Save & Chronicle (Zero Arbitrary Rules):** `watch` and `status` mechanically trigger a quicksave and emit `MONTHLY_CHRONICLE_DUE` on every DF in-game month rollover (every 28 days, zero ad-hoc event thresholds). At each new month, save (`chronicle-mark --save`), update the fortress chronicle note, and keep nominal silence between user-requested reports. Whenever any command fails or behaves unexpectedly, invoke the Self-Improvement Skill before resuming.
