"""Typed high-level Python client over DFHackRPC + df_agent_bridge.lua."""

from __future__ import annotations

from typing import Any

from .rpc import DFHackRPC


class DFAgentClient:
    """High-level interface to observe and command a live Dwarf Fortress session."""

    def __init__(
        self,
        host: str | None = None,
        port: int | None = None,
        timeout: float = 15.0,
    ) -> None:
        self.rpc = DFHackRPC(host=host, port=port, timeout=timeout)

    def __enter__(self) -> "DFAgentClient":
        self.rpc.connect()
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        self.rpc.close()

    def close(self) -> None:
        self.rpc.close()

    def call(self, action: str, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.rpc.call_bridge(action, params)

    # --- Observation (strict fair-play fog-of-war enforced unconditionally) ---
    def status(self) -> dict[str, Any]:
        return self.call("status", {})

    def feed(
        self,
        since_id: int = -1,
        limit: int = 50,
        include_combat: bool = True,
        include_cancellations: bool = True,
    ) -> dict[str, Any]:
        return self.call(
            "feed",
            {
                "since_id": since_id,
                "limit": limit,
                "include_combat": include_combat,
                "include_cancellations": include_cancellations,
            },
        )

    def alerts(self) -> dict[str, Any]:
        return self.call("alerts", {})

    def combat_log(
        self,
        *,
        action: str = "log",
        unit_id: int | None = None,
        since_id: int = -1,
        since_year: int | None = None,
        since_month: int | None = None,
        limit: int = 200,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action, "since_id": since_id, "limit": limit}
        if unit_id is not None:
            p["unit_id"] = unit_id
        if since_year is not None:
            p["since_year"] = since_year
        if since_month is not None:
            p["since_month"] = since_month
        return self.call("combat_log", p)

    def units(self, group: str = "citizens") -> dict[str, Any]:
        return self.call("units", {"group": group})

    def unit_detail(self, unit_id: int) -> dict[str, Any]:
        return self.call("unit_detail", {"unit_id": unit_id})

    def lore(self, top: int = 8) -> dict[str, Any]:
        return self.call("lore", {"top": top})

    def threats(self) -> dict[str, Any]:
        return self.call("threats", {})

    def moods(self) -> dict[str, Any]:
        return self.call("moods", {})

    def stocks(self) -> dict[str, Any]:
        return self.call("stocks", {})

    def fort(self) -> dict[str, Any]:
        return self.call("fort", {})

    def map_overview(self) -> dict[str, Any]:
        return self.call("map_overview", {})

    def geology(
        self,
        x: int | None = None,
        y: int | None = None,
        z: int | None = None,
        radius: int = 16,
        z_span: int = 20,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"radius": radius, "z_span": z_span}
        if x is not None:
            p["x"] = x
        if y is not None:
            p["y"] = y
        if z is not None:
            p["z"] = z
        return self.call("geology", p)

    def slice(
        self,
        z: int,
        *,
        cx: int | None = None,
        cy: int | None = None,
        w: int = 50,
        h: int = 30,
        x1: int | None = None,
        y1: int | None = None,
        x2: int | None = None,
        y2: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"z": z}
        if x1 is not None and y1 is not None:
            p.update({"x1": x1, "y1": y1})
            if x2 is not None:
                p["x2"] = x2
            if y2 is not None:
                p["y2"] = y2
        else:
            p.update({"w": w, "h": h})
            if cx is not None:
                p["cx"] = cx
            if cy is not None:
                p["cy"] = cy
        return self.call("slice", p)

    def pathable(self, x1: int, y1: int, z1: int, x2: int, y2: int, z2: int) -> dict[str, Any]:
        return self.call(
            "pathable",
            {"from": {"x": x1, "y": y1, "z": z1}, "to": {"x": x2, "y": y2, "z": z2}},
        )

    # --- Simulation & Spectator ---
    def pause(self) -> dict[str, Any]:
        return self.call("pause", {})

    def unpause(self) -> dict[str, Any]:
        return self.call("unpause", {})

    def run_ticks(self, ticks: int) -> dict[str, Any]:
        return self.call("run_ticks", {"ticks": ticks})

    def camera(self, x: int, y: int, z: int, highlight: bool = False) -> dict[str, Any]:
        return self.call("camera", {"x": x, "y": y, "z": z, "highlight": highlight})

    def follow(self, unit_id: int | None = None, off: bool = False) -> dict[str, Any]:
        return self.call("follow", {"unit_id": unit_id, "off": off})

    def spectate(self, enable: bool, auto_unpause: bool | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {"enable": enable}
        if auto_unpause is not None:
            p["auto_unpause"] = auto_unpause
        return self.call("spectate", p)

    def setfps(self, fps: int) -> dict[str, Any]:
        return self.call("setfps", {"fps": fps})

    def save(self) -> dict[str, Any]:
        return self.call("save", {})

    def pause_alerts(self, preset: str = "status") -> dict[str, Any]:
        return self.call("pause_alerts", {"preset": preset})

    # --- Digging & Construction ---
    def dig(
        self,
        mode: str,
        x1: int,
        y1: int,
        z1: int,
        x2: int,
        y2: int,
        z2: int,
        *,
        priority: int = 4,
        warm: bool = False,
        damp: bool = False,
        dry_run: bool = False,
    ) -> dict[str, Any]:
        return self.call(
            "dig",
            {
                "mode": mode,
                "x1": x1,
                "y1": y1,
                "z1": z1,
                "x2": x2,
                "y2": y2,
                "z2": z2,
                "priority": priority,
                "warm": warm,
                "damp": damp,
                "dry_run": dry_run,
            },
        )

    def cancel_dig(self, x1: int, y1: int, z1: int, x2: int, y2: int, z2: int) -> dict[str, Any]:
        return self.call("cancel_dig", {"x1": x1, "y1": y1, "z1": z1, "x2": x2, "y2": y2, "z2": z2})

    def build(
        self,
        kind: str,
        x: int,
        y: int,
        z: int,
        *,
        w: int | None = None,
        h: int | None = None,
        do_now: bool = False,
        auto_order: bool = False,
        dry_run: bool = False,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {
            "kind": kind,
            "x": x,
            "y": y,
            "z": z,
            "do_now": do_now,
            "auto_order": auto_order,
            "dry_run": dry_run,
        }
        if w is not None:
            p["w"] = w
        if h is not None:
            p["h"] = h
        return self.call("build", p)

    def blueprint(
        self,
        mode: str,
        x: int,
        y: int,
        z: int,
        rows: list[str],
        *,
        command: str = "run",
        dry_run: bool = False,
    ) -> dict[str, Any]:
        return self.call(
            "blueprint",
            {"mode": mode, "x": x, "y": y, "z": z, "rows": rows, "command": command, "dry_run": dry_run},
        )

    def set_farm(self, building_id: int, crops: dict[str, str], exclude_autofarm: bool = False) -> dict[str, Any]:
        return self.call(
            "set_farm",
            {"building_id": building_id, "crops": crops, "exclude_autofarm": exclude_autofarm},
        )

    def deconstruct(self, building_id: int) -> dict[str, Any]:
        return self.call("deconstruct", {"building_id": building_id})

    def carve_track(
        self,
        z: int,
        *,
        x1: int | None = None,
        y1: int | None = None,
        x2: int | None = None,
        y2: int | None = None,
        corner: str = "xy",
        points: list[dict[str, int]] | None = None,
        clear: bool = False,
        dry_run: bool = False,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"z": z, "corner": corner, "clear": clear, "dry_run": dry_run}
        if points is not None:
            p["points"] = points
        else:
            p.update({"x1": x1, "y1": y1, "x2": x2, "y2": y2})
        return self.call("carve_track", p)

    def display_assign(self, building_id: int, item_id: int, *, unassign: bool = False) -> dict[str, Any]:
        return self.call("display_assign", {"building_id": building_id, "item_id": item_id, "unassign": unassign})

    # --- Stockpiles & Zones ---
    def stockpile(
        self,
        preset: str,
        x1: int,
        y1: int,
        z1: int,
        x2: int,
        y2: int,
        *,
        name: str | None = None,
        max_barrels: int | None = None,
        max_bins: int | None = None,
        max_wheelbarrows: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"preset": preset, "x1": x1, "y1": y1, "z1": z1, "x2": x2, "y2": y2, "z2": z1}
        if name is not None:
            p["name"] = name
        if max_barrels is not None:
            p["max_barrels"] = max_barrels
        if max_bins is not None:
            p["max_bins"] = max_bins
        if max_wheelbarrows is not None:
            p["max_wheelbarrows"] = max_wheelbarrows
        return self.call("stockpile", p)

    def stockpile_config(
        self,
        building_id: int,
        *,
        name: str | None = None,
        max_barrels: int | None = None,
        max_bins: int | None = None,
        max_wheelbarrows: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"building_id": building_id}
        if name is not None:
            p["name"] = name
        if max_barrels is not None:
            p["max_barrels"] = max_barrels
        if max_bins is not None:
            p["max_bins"] = max_bins
        if max_wheelbarrows is not None:
            p["max_wheelbarrows"] = max_wheelbarrows
        return self.call("stockpile_config", p)

    def zone(
        self,
        kind: str,
        x1: int,
        y1: int,
        z1: int,
        x2: int,
        y2: int,
        *,
        name: str | None = None,
        location: dict[str, Any] | str | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"kind": kind, "x1": x1, "y1": y1, "z1": z1, "x2": x2, "y2": y2, "z2": z1}
        if name is not None:
            p["name"] = name
        if location is not None:
            p["location"] = location
        return self.call("zone", p)

    def assign_pasture(
        self,
        zone_id: int,
        *,
        filter_mode: str = "all_grazers",
        unit_ids: list[int] | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"zone_id": zone_id}
        if unit_ids is not None:
            p["unit_ids"] = unit_ids
        else:
            p["filter"] = filter_mode
        return self.call("assign_pasture", p)

    def assign_zone(self, zone_id: int, unit_id: int) -> dict[str, Any]:
        return self.call("assign_zone", {"zone_id": zone_id, "unit_id": unit_id})

    def rename(self, target_type: str, target_id: int, name: str) -> dict[str, Any]:
        return self.call("rename", {"target_type": target_type, "id": target_id, "name": name})

    def dwarf_words(self, words: list[str]) -> dict[str, Any]:
        return self.call("dwarf_words", {"words": words})

    # --- Management & Military ---
    def order_add(
        self,
        job: str,
        amount: int = 5,
        *,
        frequency: str = "OneTime",
        material: str | None = None,
        item_type: str | None = None,
        item_subtype: str | None = None,
        reaction: str | None = None,
        item_conditions: list[dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"job": job, "amount": amount, "frequency": frequency}
        if material:
            p["material"] = material
        if item_type:
            p["item_type"] = item_type
        if item_subtype:
            p["item_subtype"] = item_subtype
        if reaction:
            p["reaction"] = reaction
        if item_conditions:
            p["item_conditions"] = item_conditions
        return self.call("order_add", p)

    def order_import(self, preset: str) -> dict[str, Any]:
        return self.call("order_import", {"preset": preset})

    def order_cancel(self, order_id: int) -> dict[str, Any]:
        return self.call("order_cancel", {"order_id": order_id})

    def work_detail(
        self,
        action: str = "list",
        *,
        name: str | None = None,
        unit_id: int | None = None,
        mode: str | None = None,
        labors: list[str] | None = None,
        icon: int | None = None,
        unit_ids: list[int] | None = None,
        min_adults: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if name is not None:
            p["name"] = name
        if unit_id is not None:
            p["unit_id"] = unit_id
        if mode is not None:
            p["mode"] = mode
        if labors is not None:
            p["labors"] = labors
        if icon is not None:
            p["icon"] = icon
        if unit_ids is not None:
            p["unit_ids"] = unit_ids
        if min_adults is not None:
            p["min_adults"] = min_adults
        return self.call("work_detail", p)

    def workshop_job(
        self,
        workshop_id: int,
        job: str,
        *,
        count: int = 1,
        repeat: bool = False,
        do_now: bool = False,
    ) -> dict[str, Any]:
        return self.call(
            "workshop_job",
            {"workshop_id": workshop_id, "job": job, "count": count, "repeat": repeat, "do_now": do_now},
        )

    def appoint_noble(self, role: str, unit_id: int | str = "best") -> dict[str, Any]:
        return self.call("appoint_noble", {"role": role, "unit_id": unit_id})

    def pull_lever(self, lever_id: int, urgent: bool = True) -> dict[str, Any]:
        return self.call("pull_lever", {"lever_id": lever_id, "urgent": urgent})

    def link_lever(self, lever_id: int, target_id: int, urgent: bool = False) -> dict[str, Any]:
        return self.call("link_lever", {"lever_id": lever_id, "target_id": target_id, "urgent": urgent})

    def building_config(self, building_id: int, **kwargs: Any) -> dict[str, Any]:
        p: dict[str, Any] = {"building_id": building_id}
        for k, v in kwargs.items():
            if v is not None:
                p[k] = v
        return self.call("building_config", p)

    def animal_train(
        self,
        action: str = "list",
        *,
        unit_id: int | None = None,
        trainer_id: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if unit_id is not None:
            p["unit_id"] = unit_id
        if trainer_id is not None:
            p["trainer_id"] = trainer_id
        return self.call("animal_train", p)

    def minecart_route(
        self,
        action: str = "list",
        *,
        route_id: int | None = None,
        name: str | None = None,
        x: int | None = None,
        y: int | None = None,
        z: int | None = None,
        stop_id: int | None = None,
        stockpile_id: int | None = None,
        mode: str | None = None,
        vehicle_id: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        for k, v in (
            ("route_id", route_id),
            ("name", name),
            ("x", x),
            ("y", y),
            ("z", z),
            ("stop_id", stop_id),
            ("stockpile_id", stockpile_id),
            ("mode", mode),
            ("vehicle_id", vehicle_id),
        ):
            if v is not None:
                p[k] = v
        return self.call("minecart_route", p)

    def automation(self, *, preset: str | None = None, plugin: str | None = None, enable: bool | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {}
        if preset:
            p["preset"] = preset
        else:
            p["plugin"] = plugin
            p["enable"] = enable
        return self.call("automation", p)

    def burrow_box(
        self,
        name: str,
        x1: int,
        y1: int,
        z1: int,
        x2: int,
        y2: int,
        z2: int,
        mode: str = "add",
    ) -> dict[str, Any]:
        return self.call(
            "burrow_box",
            {"name": name, "x1": x1, "y1": y1, "z1": z1, "x2": x2, "y2": y2, "z2": z2, "mode": mode},
        )

    def civ_alert(self, action: str, burrow_name: str | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if burrow_name:
            p["burrow_name"] = burrow_name
        return self.call("civ_alert", p)

    def squad_create(self, name: str, leader_unit_id: int) -> dict[str, Any]:
        return self.call("squad_create", {"name": name, "leader_unit_id": leader_unit_id})

    def squad_assign(self, squad_id: int, unit_id: int, action: str = "add") -> dict[str, Any]:
        return self.call("squad_assign", {"squad_id": squad_id, "unit_id": unit_id, "action": action})

    def squad_order(
        self,
        squad_id: int,
        order: str,
        *,
        pos: dict[str, int] | None = None,
        target_unit_ids: list[int] | None = None,
        route_id: int | None = None,
        burrow_name: str | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"squad_id": squad_id, "order": order}
        if pos:
            p["pos"] = pos
        if target_unit_ids:
            p["target_unit_ids"] = target_unit_ids
        if route_id is not None:
            p["route_id"] = route_id
        if burrow_name is not None:
            p["burrow_name"] = burrow_name
        return self.call("squad_order", p)

    def patrol_route(
        self,
        action: str = "list",
        *,
        name: str | None = None,
        points: list[dict[str, Any]] | None = None,
        route_id: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if name is not None:
            p["name"] = name
        if points is not None:
            p["points"] = points
        if route_id is not None:
            p["route_id"] = route_id
        return self.call("patrol_route", p)

    def squad_mission(
        self,
        action: str = "status",
        *,
        squad_id: int | None = None,
        squad_ids: list[int] | None = None,
        site_id: int | None = None,
        mission: str | None = None,
        steal_livestock: bool = False,
        free_captives: bool = False,
        take_artifacts: bool = False,
        limit: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if squad_id is not None:
            p["squad_id"] = squad_id
        if squad_ids:
            p["squad_ids"] = squad_ids
        if site_id is not None:
            p["site_id"] = site_id
        if mission is not None:
            p["mission"] = mission
        if steal_livestock:
            p["steal_livestock"] = True
        if free_captives:
            p["free_captives"] = True
        if take_artifacts:
            p["take_artifacts"] = True
        if limit is not None:
            p["limit"] = limit
        return self.call("squad_mission", p)

    def world_sites(
        self,
        *,
        race: str | None = None,
        max_dist: float | None = None,
        limit: int = 25,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"limit": limit}
        if race:
            p["race"] = race
        if max_dist is not None:
            p["max_dist"] = max_dist
        return self.call("world_sites", p)

    # --- Trade Depot & Caravans ---
    def trade_status(self) -> dict[str, Any]:
        return self.call("trade_status", {})

    def trade_broker(self, *, request: bool = True, anyone: bool | None = None, depot_id: int | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {"request": request}
        if anyone is not None:
            p["anyone"] = anyone
        if depot_id is not None:
            p["depot_id"] = depot_id
        return self.call("trade_broker", p)

    def trade_bring(
        self,
        *,
        filter_mode: str = "crafts",
        limit: int = 20,
        item_ids: list[int] | None = None,
        request_broker: bool = True,
        depot_id: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"filter": filter_mode, "limit": limit, "request_broker": request_broker}
        if item_ids:
            p["item_ids"] = item_ids
        if depot_id is not None:
            p["depot_id"] = depot_id
        return self.call("trade_bring", p)

    def trade_execute(self, buy_ids: list[int], sell_ids: list[int], *, depot_id: int | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {"buy_ids": buy_ids, "sell_ids": sell_ids}
        if depot_id is not None:
            p["depot_id"] = depot_id
        return self.call("trade_execute", p)

    # --- Governance: Petitions, Diplomacy, Nobles/Mandates & Justice ---
    def petitions(self, action: str = "list", *, agreement_id: int | None = None) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if agreement_id is not None:
            p["agreement_id"] = agreement_id
        return self.call("petitions", p)

    def diplomacy(self) -> dict[str, Any]:
        return self.call("diplomacy", {})

    def nobles(self) -> dict[str, Any]:
        return self.call("nobles", {})

    def justice(
        self,
        action: str = "status",
        *,
        crime_id: int | None = None,
        unit_id: int | None = None,
    ) -> dict[str, Any]:
        p: dict[str, Any] = {"action": action}
        if crime_id is not None:
            p["crime_id"] = crime_id
        if unit_id is not None:
            p["unit_id"] = unit_id
        return self.call("justice", p)

    # --- Full DF v53.18 Extended Completeness (Military, Economy, Society & Governance) ---
    def barracks_assign(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("barracks_assign", params or {"action": "list"})

    def squad_uniform(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("squad_uniform", params or {"action": "get"})

    def squad_ammo(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("squad_ammo", params or {"action": "get"})

    def squad_schedule(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("squad_schedule", params or {"action": "get"})

    def squad_set_leader(self, squad_id: int, unit_id: int, *, keep_old_leader: bool = True) -> dict[str, Any]:
        return self.call("squad_set_leader", {"squad_id": squad_id, "unit_id": unit_id, "keep_old_leader": keep_old_leader})

    def squad_disband(self, squad_id: int, *, vacate_captain: bool = True) -> dict[str, Any]:
        return self.call("squad_disband", {"squad_id": squad_id, "vacate_captain": vacate_captain})

    def archery_target_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("archery_target_config", params or {"action": "list"})

    def siege_link(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("siege_link", params or {"action": "list"})

    def burrow_manage(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("burrow_manage", params or {"action": "list"})

    def door_lock(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("door_lock", params or {"action": "list"})

    def war_animal_assign(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("war_animal_assign", params or {"action": "list"})

    def military_overview(self) -> dict[str, Any]:
        return self.call("military_overview", {})

    def standing_orders(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("standing_orders", params or {"action": "get"})

    def workshop_config(self, params: dict[str, Any]) -> dict[str, Any]:
        return self.call("workshop_config", params)

    def workshop_jobs(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("workshop_jobs", params or {"action": "list"})

    def stockpile_link(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("stockpile_link", params or {"action": "list"})

    def stockpile_filter(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("stockpile_filter", params or {"action": "list_presets"})

    def kitchen_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("kitchen_config", params or {"action": "list"})

    def stone_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("stone_config", params or {"action": "list"})

    def item_action(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("item_action", params or {"action": "search"})

    def animal_action(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("animal_action", params or {"action": "list"})

    def power_status(self) -> dict[str, Any]:
        return self.call("power_status", {})

    def machine_control(self, params: dict[str, Any]) -> dict[str, Any]:
        return self.call("machine_control", params)

    def order_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("order_config", params or {"action": "list"})

    def bookkeeper_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("bookkeeper_config", params or {"action": "get"})

    def cage_assign(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("cage_assign", params or {"action": "list"})

    def location_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("location_config", params or {"action": "list"})

    def assign_pit(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("assign_pit", params or {"action": "list"})

    def zone_config(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("zone_config", params or {"action": "list"})

    def hospital_status(self) -> dict[str, Any]:
        return self.call("hospital_status", {})

    def justice_ext(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("justice_ext", params or {"action": "noble_demands"})

    def diplomacy_ext(self, params: dict[str, Any] | None = None) -> dict[str, Any]:
        return self.call("diplomacy_ext", params or {"action": "status"})

    # --- Raw escape hatches ---
    def lua(self, code: str) -> dict[str, Any]:
        return self.call("lua", {"code": code})

    def cmd(self, command: str, args: list[str] | None = None) -> dict[str, Any]:
        return self.call("cmd", {"command": command, "args": args or []})

    def reload(self) -> dict[str, Any]:
        return self.call("reload", {})
