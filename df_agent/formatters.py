"""Compact human/LLM-readable terminal renderers for df_cli.py."""

from __future__ import annotations

from typing import Any

from .journal import fortress_key, is_chronicle_due
from .triggers import build_context, detect_english_names, format_triggers_block, match_triggers


def format_status(env: dict[str, Any]) -> str:
    d = env["data"]
    m = env.get("meta", {})
    lines = [
        f"DF {d['df_version']} | DFHack {d['dfhack_version']} | focus={','.join(d.get('focus', []))}",
    ]
    if not d.get("fortress_mode"):
        lines.append(f"world_loaded={d['world_loaded']} map_loaded={d['map_loaded']} fortress_mode=False")
        return "\n".join(lines)

    state = "PAUSED" if m.get("paused") else "RUNNING"
    name = d.get("site_name") or d.get("site_name_en") or "(unnamed)"
    lines.append(
        f"Fort: {name} [{d.get('save_folder')}] | Year {m.get('year')} {m.get('season')} "
        f"M{m.get('month')}/D{m.get('day')} (tick {m.get('frame_counter')}) | {state} | "
        f"FPS cap {d.get('fps_cap')} | weather={d.get('weather')}"
    )
    k = d.get("kpis", {})
    lines.append(
        f"KPIs: {k.get('citizens')} citizens ({k.get('adults')} adults, {k.get('idle_adults')} idle) | "
        f"drink={k.get('drinks')} food={k.get('food')} wood={k.get('wood')} | "
        f"cam=({d['camera']['x']},{d['camera']['y']},{d['camera']['z']}) spectate={d.get('spectate_enabled')}"
    )
    a = d.get("alerts", {})
    alert_bits = []
    if a.get("invaders_count"):
        alert_bits.append(f"INVADERS={a['invaders_count']}")
    if a.get("hostiles_count"):
        alert_bits.append(f"hostiles={a['hostiles_count']}")
    if a.get("starving"):
        alert_bits.append(f"starving={len(a['starving'])}")
    if a.get("dehydrated"):
        alert_bits.append(f"dehydrated={len(a['dehydrated'])}")
    if a.get("injured"):
        alert_bits.append(f"injured={len(a['injured'])} (hospital={a.get('has_hospital')})")
    if a.get("moody"):
        alert_bits.append(f"moody={len(a['moody'])}")
    if a.get("ghosts"):
        alert_bits.append(f"ghosts={len(a['ghosts'])}")
    if a.get("stranded_groups"):
        alert_bits.append(f"stranded_groups={a['stranded_groups']}")
    if a.get("traders_present"):
        alert_bits.append(f"traders={a['traders_present']}")
    if a.get("starving_jobs"):
        alert_bits.append(f"starving_jobs={','.join(a['starving_jobs'][:5])}")
    lines.append("Alerts: " + (" | ".join(alert_bits) if alert_bits else "none"))
    if d.get("popups"):
        lines.append("Popups: " + " | ".join(str(p) for p in d["popups"]))
    chronicle_due = False
    fkey = fortress_key(d)
    if m.get("year") is not None and m.get("month") is not None:
        due, prev_ym = is_chronicle_due(fkey, int(m["year"]), int(m["month"]))
        chronicle_due = due
        if due:
            prev_s = f"Y{prev_ym[0]} M{prev_ym[1]}" if prev_ym else "never"
            lines.append(
                f"Chronicle Reminder: MONTHLY DUE for Year {m.get('year')} {m.get('season')} M{m.get('month')} "
                f"(last: {prev_s}) -> save & update Obsidian chronicle, then run 'df_cli.py chronicle-mark'"
            )
    ctx = build_context(action="status", status_data=d, meta=m, chronicle_due=chronicle_due)
    triggered = match_triggers(ctx)
    if triggered:
        lines.append(format_triggers_block(triggered))
    return "\n".join(lines)


def format_feed(env: dict[str, Any]) -> str:
    d = env["data"]
    lines = [
        f"Feed: {d['returned']} events (since_id={d['since_id']} -> next_since_id={d['next_since_id']})"
    ]
    for it in d.get("items", []):
        pos = f" @({it['pos']['x']},{it['pos']['y']},{it['pos']['z']})" if it.get("pos") else ""
        rep = f" x{it['repeat_count'] + 1}" if it.get("repeat_count", 0) > 0 else ""
        lines.append(f"  #{it['id']} [{it['category']}] {it['text']}{rep}{pos}")
    return "\n".join(lines)


def format_units(env: dict[str, Any]) -> str:
    d = env["data"]
    lines: list[str] = []
    if "citizens_summary" in d:
        cs = d["citizens_summary"]
        lines.append(
            f"Citizens: {cs['total']} total ({cs['adults']} adults: {cs['working_adults']} working, "
            f"{cs['idle_adults']} idle | {cs['children']} children, {cs['babies']} babies)"
        )
        for u in d.get("citizens", []):
            sk = ",".join(f"{s['skill']}:{s['rating']}" for s in u.get("top_skills", []))
            nb = f" [{','.join(u['nobles'])}]" if u.get("nobles") else ""
            nd = f" NEEDS:{','.join(u['needs'])}" if u.get("needs") else ""
            md = f" MOOD:{u['mood']}" if u.get("mood") else ""
            p = u.get("pos") or {}
            lines.append(
                f"  #{u['id']} {u['name']} ({u['profession']}){nb} @({p.get('x')},{p.get('y')},{p.get('z')}) "
                f"stress={u['stress_cat']} job={u['job']}{nd}{md} skills=[{sk}]"
            )
    if "livestock" in d:
        lines.append(f"Livestock: {len(d['livestock'])} (unpastured grazers: {d.get('unpastured_grazers', 0)})")
        for a in d["livestock"]:
            flags = []
            if a.get("grazer"):
                flags.append("grazer")
            if a.get("egg_layer"):
                flags.append("eggs")
            if a.get("milkable"):
                flags.append("milk")
            if a.get("pasture_zone_id"):
                flags.append(f"pasture=#{a['pasture_zone_id']}")
            lines.append(f"  #{a['id']} {a['race']} ({a['name']}) {' '.join(flags)}")
    if "threats" in d:
        lines.append(f"Threats: {len(d['threats'])}")
        for t in d["threats"]:
            p = t.get("pos") or {}
            lines.append(
                f"  !#{t['id']} {t['race']} {t['name']} @({p.get('x')},{p.get('y')},{p.get('z')}) "
                f"traits={','.join(t.get('traits', []))}"
            )
    return "\n".join(lines) if lines else "No units in group."


def format_stocks(env: dict[str, Any]) -> str:
    s = env["data"]
    f = s["food"]
    r = s["raw"]
    u = s["furniture"]
    m = s["military_and_clothing"]
    med = s["medical"]
    lines = [
        f"Drinks: {s['drink_total']} | Food: {f['total']} (meals={f['prepared_meals']}, plants={f['plants']}, "
        f"meat={f['meat']}, fish={f['fish']}, eggs={f['eggs']}, cheese={f['cheese']}) | Seeds: {s['seeds_total']}",
        f"Raw: wood={r['wood']} stone={r['stone']} blocks={r['blocks']} ores={r['ores_total']} "
        f"bars={r['metal_bars_total']} fuel={r['fuel_bars']} leather={r['leather']} cloth={r['cloth']} thread={r['thread']}",
        f"Furniture: beds={u['beds']} tables={u['tables']} chairs={u['chairs']} doors={u['doors']} "
        f"barrels={u['barrels']}(empty={u.get('empty_barrels', 0)}) pots={u['pots']}(empty={u.get('empty_pots', 0)}) "
        f"bins={u['bins']} buckets={u['buckets']} "
        f"mech={u['mechanisms']} coffins={u['coffins']} cages={u['cages']} anvils={u['anvils']} nestboxes={u['nestboxes']}",
        f"Gear/Med: picks={m['picks']} axes={m['axes']} weapons={m['weapons']} armor={m['armor']} "
        f"shields={m['shields']} clothes={m['unowned_clothes']} | soap={med['soap']} splints={med['splints']} crutches={med['crutches']}",
    ]
    if s.get("seeds_by_plant"):
        top_seeds = ", ".join(f"{k}:{v}" for k, v in sorted(s["seeds_by_plant"].items(), key=lambda kv: -kv[1])[:8])
        lines.append(f"Top seeds: {top_seeds}")
    if s.get("bars_by_mat"):
        bars = ", ".join(f"{k}:{v}" for k, v in sorted(s["bars_by_mat"].items(), key=lambda kv: -kv[1])[:8])
        lines.append(f"Metal bars: {bars}")
    return "\n".join(lines)


def format_fort(env: dict[str, Any]) -> str:
    d = env["data"]
    lines = [
        f"Workshops/Furnaces ({len(d['workshops'])}): "
        + (", ".join(f"#{w['id']}:{w['subtype']}{'(plan)' if w.get('planned') else ''}" for w in d["workshops"]) or "none"),
        f"Farms ({len(d['farms'])}): "
        + (", ".join(f"#{f['id']}@z{f['pos']['z']}({f['w']}x{f['h']}:{f['crops']['spring']})" for f in d["farms"]) or "none"),
        f"Stockpiles ({len(d['stockpiles'])}): "
        + (", ".join(f"#{sp['id']}:{sp['name'] or sp['number']}({sp['item_count']})" for sp in d["stockpiles"]) or "none"),
        f"Zones ({len(d['zones'])}): "
        + (", ".join(f"#{z['id']}:{z['type']}({z['name'] or z['w']}x{z['h']},u={z['assigned_units']})" for z in d["zones"]) or "none"),
        f"Built furniture: " + ", ".join(f"{k}={v}" for k, v in d["built_furniture"].items() if v > 0),
        f"TradeDepots={len(d['trade_depots'])} Wells={len(d['wells'])} Bridges={len(d['bridges'])} Levers={len(d['levers'])} Burrows={len(d['burrows'])} CivAlert={d['civ_alert_active']}",
        f"Orders ({len(d['orders'])}): "
        + (", ".join(f"#{o['id']}:{o['name']}({o['amount_left']}/{o['amount_total']}{',unval' if not o.get('validated') else ''})" for o in d["orders"][:10]) or "none"),
        "Nobles: "
        + (", ".join(f"{n['code']}={n['holder']}" for n in d["nobles"] if n["holder"] != "vacant") or "none appointed"),
        "Plugins ON: " + (", ".join(k for k, v in sorted(d["plugins"].items()) if v) or "none"),
    ]
    ctx = build_context(action="fort", fort_data=d)
    triggered = match_triggers(ctx)
    if triggered:
        lines.append(format_triggers_block(triggered, english_names=ctx.get("english_names")))
    return "\n".join(lines)


def format_map_overview(env: dict[str, Any]) -> str:
    d = env["data"]
    ms = d["map_size"]
    c = d["fort_centroid"]
    s = d["sampled_surface"]
    sr = d.get("surface_z_range") or {}
    lines = [
        f"Map: {ms['x']}x{ms['y']}x{ms['z']} | Fort centroid: ({c['x']},{c['y']},{c['z']}) | Wagon: {d.get('wagon_pos')}",
        f"Active Z-levels: {d.get('active_z_levels')} | Surface Z range: {sr.get('min')}..{sr.get('max')}",
        f"Surface sample (step {s['grid_step']}): trees={s['tree_hits']} soil/grass={s['soil_grass_hits']} "
        f"water={s['water_hits']} water_center={s.get('water_centroid')}",
    ]
    return "\n".join(lines)


def format_geology(env: dict[str, Any]) -> str:
    d = env["data"]
    b = d["sampled_box"]
    lines = [f"Geology box ({b['x1']},{b['y1']})..({b['x2']},{b['y2']}) z={b['z2']}..{b['z1']}:"]
    for L in d["layers"]:
        aq = ""
        if L["heavy_aquifer"]:
            aq += f" HEAVY_AQ={L['heavy_aquifer']}"
        if L["light_aquifer"]:
            aq += f" light_aq={L['light_aquifer']}"
        lines.append(
            f"  z={L['z']:3d} | soil_wall={L['wall_soil']:3d} stone_wall={L['wall_stone']:3d} "
            f"soil_flr={L['floor_soil']:3d}(sub={L['subterranean_soil_floor']:2d}) stone_flr={L['floor_stone']:3d} "
            f"trees={L['trees']:2d} water={L['water']:2d} hidden={L['hidden']:3d}{aq}"
        )
    if d.get("visible_ores"):
        ores = ", ".join(f"{o['ore']}@z{o['z']}({o['sample_pos']['x']},{o['sample_pos']['y']})" for o in d["visible_ores"][:12])
        lines.append(f"Visible ores: {ores}")
    return "\n".join(lines)


def format_slice(env: dict[str, Any]) -> str:
    d = env["data"]
    b = d["box"]
    lines = [
        f"Slice z={d['z']} x=[{b['x1']}..{b['x2']}] y=[{b['y1']}..{b['y2']}]",
        f"Legend: {d['legend']}",
    ]
    for i, row in enumerate(d["rows"]):
        lines.append(f"{b['y1'] + i:3d} | {row}")
    return "\n".join(lines)


def format_wait(res: dict[str, Any]) -> str:
    state = "PAUSED" if res.get("paused") else "RUNNING"
    lines = [
        f"WAKEUP: {res.get('wake_reason')} | elapsed={res.get('elapsed_seconds')}s | "
        f"ticks=+{res.get('ticks_advanced', 0)} | {state}"
    ]
    dt = res.get("date")
    if dt:
        lines.append(
            f"Fort: {res.get('fort') or '(unnamed)'} [{res.get('save_folder')}] | "
            f"Year {dt.get('year')} {dt.get('season')} M{dt.get('month')}/D{dt.get('day')} | "
            f"FPS cap {res.get('fps_cap')}"
        )
    if res.get("triggers"):
        lines.append("Triggers: " + " | ".join(str(t) for t in res["triggers"][:8]))
    if res.get("popups"):
        lines.append("Popups: " + " | ".join(str(p) for p in res["popups"]))
    k = res.get("kpis") or {}
    if k:
        lines.append(
            f"KPIs: {k.get('citizens')} citizens ({k.get('adults')} adults, {k.get('idle_adults')} idle) | "
            f"drink={k.get('drinks')} food={k.get('food')} wood={k.get('wood')}"
        )
    a = res.get("alerts") or {}
    alert_bits = []
    if a.get("invaders_count"):
        alert_bits.append(f"INVADERS={a['invaders_count']}")
    if a.get("hostiles_count"):
        alert_bits.append(f"hostiles={a['hostiles_count']}")
    if a.get("starving"):
        alert_bits.append(f"starving={len(a['starving'])}")
    if a.get("dehydrated"):
        alert_bits.append(f"dehydrated={len(a['dehydrated'])}")
    if a.get("injured"):
        alert_bits.append(f"injured={len(a['injured'])}")
    if a.get("moody"):
        alert_bits.append(f"moody={len(a['moody'])}")
    if a.get("ghosts"):
        alert_bits.append(f"ghosts={len(a['ghosts'])}")
    if a.get("stranded_groups"):
        alert_bits.append(f"stranded_groups={a['stranded_groups']}")
    if a.get("traders_present"):
        alert_bits.append(f"traders={a['traders_present']}")
    lines.append("Alerts: " + (" | ".join(alert_bits) if alert_bits else "none"))
    if res.get("chronicle_reminder"):
        lines.append(f"Chronicle Reminder: {res['chronicle_reminder']}")
    shown = res.get("important_events") or res.get("recent_events") or []
    if shown:
        lines.append(f"Events ({res.get('events_count', len(shown))} new, showing {len(shown)}):")
        for it in shown[:10]:
            pos = f" @({it['pos']['x']},{it['pos']['y']},{it['pos']['z']})" if it.get("pos") else ""
            lines.append(f"  #{it['id']} [{it['category']}] {it['text']}{pos}")
    ctx = build_context(action="wait", wait_res=res)
    triggered = match_triggers(ctx)
    if triggered:
        lines.append(format_triggers_block(triggered))
    return "\n".join(lines)


def format_lore(env: dict[str, Any]) -> str:
    d = env["data"]
    f = d.get("fortress", {})
    lines = [
        f"Lore Dossier: {f.get('site_name_native') or '(unnamed)'} ({f.get('fort_entity_native') or ''}) | "
        f"{f.get('citizens_count', 0)} citizens",
    ]
    pan = d.get("pantheon") or []
    if pan:
        top_gods = ", ".join(
            f"{g['name']} ({'/'.join(g.get('spheres', []))}, {g['worshippers']} fidèles)"
            for g in pan[:5]
        )
        lines.append(f"Pantheon: {top_gods}")
    couples = d.get("couples") or []
    if couples:
        lines.append(
            "Couples: " + "; ".join(f"{c['a']} <-> {c['b']} ({c['kind']})" for c in couples)
        )
    fams = d.get("families") or []
    if fams:
        lines.append(
            "Families: " + "; ".join(f"{r['a']} ({r['kind']}) {r['b']}" for r in fams[:6])
        )
    rivals = d.get("rivalries") or []
    if rivals:
        lines.append(
            "Rivalries: " + "; ".join(f"{r['a']} vs {r['b']}" for r in rivals[:6])
        )
    friends = d.get("friendships") or []
    if friends:
        lines.append(
            "Friendships: " + "; ".join(f"{r['a']} & {r['b']}" for r in friends[:6])
        )
    pets = d.get("pet_bonds") or []
    if pets:
        lines.append(
            f"Pet bonds ({len(pets)}): "
            + "; ".join(f"{p['owner']} -> {p['pet_race']} {p['pet_name']}".strip() for p in pets[:6])
        )
    stars = d.get("peer_stars") or []
    if stars:
        lines.append(
            "Peer Reputation Stars: "
            + "; ".join(
                f"{s['name']} (connu de {s['known_by']}, amour={s['avg_love']}, respect={s['avg_respect']}, confiance={s['avg_trust']})"
                for s in stars[:5]
            )
        )
    art = d.get("artworks") or {}
    art_bits = []
    if art.get("artifacts"):
        art_bits.append("Artifacts: " + "; ".join(f"{a['name_native']} ({a['description']})" for a in art["artifacts"]))
    if art.get("statues"):
        art_bits.append("Statues: " + "; ".join(f"#{s['building_id']} {s['description']}" for s in art["statues"][:6]))
    if art.get("slabs"):
        art_bits.append("Slabs: " + "; ".join(f"#{s['building_id']} {s['description']}" for s in art["slabs"][:4]))
    art_bits.append(f"Engravings={art.get('engravings_count', 0)}")
    lines.append("Artworks: " + " | ".join(art_bits))

    spots = d.get("spotlights") or []
    if spots:
        lines.append(f"Spotlight Citizens ({len(spots)}):")
        for sc in spots:
            tr = ", ".join(f"{t['trait']}:{t['score']}" for t in (sc.get("salient_traits") or [])[:3])
            vl = ", ".join(f"{v['value']}:{v['strength']:+d}" for v in (sc.get("salient_values") or [])[:2])
            pr = ", ".join(f"{p['type']}={p['value']}" for p in (sc.get("preferences") or [])[:2])
            rep = sc.get("peer_reputation") or {}
            rep_s = f" pairs={rep.get('known_by', 0)}(warmth={rep.get('warmth_score', 0)})" if rep else ""
            lines.append(
                f"  #{sc['id']} {sc['name']} ({sc['profession']}, {sc['age']}a, stress={sc['stress_cat']}{rep_s})"
                f" | traits=[{tr}] | vals=[{vl}] | prefs=[{pr}]"
            )
            for cm in sc.get("life_changing_memories") or []:
                ch = ""
                if cm.get("changed_facet"):
                    ch = f" {cm['changed_facet']} {cm['facet_old']}->{cm['facet_new']}"
                elif cm.get("changed_value"):
                    ch = f" {cm['changed_value']} {cm['value_old']}->{cm['value_new']}"
                lines.append(f"      core_memory Y{cm.get('year')}: {cm.get('emotion')}/{cm.get('thought')}{ch}")

    english = detect_english_names(named_places=d.get("named_places"))
    ctx = build_context(action="lore", lore_data=d)
    triggered = match_triggers(ctx)
    if triggered:
        lines.append(format_triggers_block(triggered, english_names=english))
    return "\n".join(lines)
