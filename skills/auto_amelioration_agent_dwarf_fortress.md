# Continuous Self-Improvement & Modular Rules Skill — Dwarf Fortress Agent

Continuously improve gameplay, fortress organization, storytelling, and the DFHack bridge (`dwarf-fortress-agent`) from every real mistake — **without ever saturating the main context window** (eMush modular conditional-rules pattern).

## Protocol

1. **Fail-Fast Root-Cause Diagnosis & DF Wiki Reflex:** Never swallow errors or silently work around broken commands or gameplay blunders (missing workshops during moods, labor dilution, unvalidated orders at pop 20, lingering English names, DF v53 struct changes). Inspect live DF memory (`python df_cli.py lua "..."`, `fort`, `lore`), local DFHack sources, AND proactively consult the official Dwarf Fortress Wiki (`dwarffortresswiki.org`) and classic strategic best practices — deciding autonomously what fits v53.18+.
2. **Dual Capitalization — Structured Lesson + Conditional Rule:**
   - Record technical/gameplay lessons in `state/lessons.json`:
     ```powershell
     python df_cli.py lesson-add --action <action> --error-code <code> --symptom "..." --root-cause "..." --fix "..." --fort "<fort>" --bridge-patch
     ```
   - **Encode Situational Rules Modularly (`rules/contextual_triggers.json`):** Instead of bloating the base skill, add or update a conditional rule that wakes up ONLY when its situation or action occurs:
     ```powershell
     python df_cli.py rule-add --id "<slug>" --category "<category>" --when '{"<key>": <val>}' --rule "<concise rule>"
     ```
3. **Mandatory Fair-Play Audit Before Any Patch:**
   - Confirm zero hidden-tile leaks (`flags.hidden` tile-by-tile), zero ambusher leaks (`hidden_in_ambush`/`isHidden`), and zero disguised-identity leaks (`getVisibleName` + `is_disguised_unit`; never inspect `curse`, `syndromes`, or `intrigues`).
   - Confirm zero cheat/speed/instant-action shortcuts.
4. **Ockham Patch + Live Hot-Reload + Real Manual Verification:**
   - Implement the simplest root fix (using `util.df_str` / `util.utf8` for clean French/Dwarven encoding).
   - Hot-reload live without restarting Dwarf Fortress: `python df_cli.py reload`.
   - Verify directly against the live running fortress (zero mocks, zero unit test suites).
5. **Commit & Push + Constant-Size Skills:** Push verified improvements directly to `main` on GitHub and keep base `skills/*.md` concise by condensing/merging rather than appending.
