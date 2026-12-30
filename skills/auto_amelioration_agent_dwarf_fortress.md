# Continuous Self-Improvement Skill — Dwarf Fortress Agent

Continuously harden and extend `dwarf-fortress-agent` whenever live gameplay reveals a DF v53 quirk, bridge bug, or missing native capability.

## Protocol

1. **Fail-Fast Root-Cause Diagnosis:** Never swallow errors or work around broken commands silently. Inspect live DF memory structs directly with `python df_cli.py lua "..."` and verify against DFHack's local Lua/plugin sources.
2. **Structured Lesson Logging:** Record every incident via:
   ```powershell
   python df_cli.py lesson-add --action <action> --error-code <code> --symptom "..." --root-cause "..." --fix "..." --fort "<fort>" --bridge-patch
   ```
3. **Mandatory Fair-Play Audit Before Any Patch:**
   - Confirm zero hidden-tile leaks (check `flags.hidden` tile-by-tile, never block-corner shortcuts).
   - Confirm zero ambusher or disguised-identity leaks (`flags1.hidden_in_ambush`, `dfhack.units.isHidden`, `dfhack.units.getVisibleName`).
   - Confirm zero cheat/speed/instant-action shortcuts.
4. **Ockham Patch + Live Hot-Reload + Real Verification:**
   - Implement the simplest root fix in `lua/internal/df_agent/*.lua` or `df_agent/*.py`.
   - Hot-reload live without restarting Dwarf Fortress: `python df_cli.py reload`.
   - Verify the exact command manually against the live running fortress (zero mocks, zero unit test suites).
5. **Commit & Push:** Push verified fixes directly to `main` on GitHub so every lesson permanently strengthens future fortresses.
