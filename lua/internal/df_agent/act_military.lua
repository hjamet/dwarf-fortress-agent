-- Military squads, burrows, and civilian emergency alerts.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_military cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

function burrow_box(params)
    local name = util.req_str(params, 'name')
    local mode = params.mode or 'add'
    if mode ~= 'add' and mode ~= 'remove' and mode ~= 'clear' then
        util.fail('INVALID_ARG', 'burrow_box mode must be add|remove|clear')
    end

    local burrow = dfhack.burrows.findByName(name)
    local created = false
    if not burrow then
        if mode == 'clear' then
            util.fail('NOT_FOUND', ('Burrow "%s" not found'):format(name))
        end
        burrow = df.burrow:new()
        burrow.id = df.global.plotinfo.burrows.next_id
        df.global.plotinfo.burrows.next_id = df.global.plotinfo.burrows.next_id + 1
        burrow.name = util.df_str(name)
        df.global.plotinfo.burrows.list:insert('#', burrow)
        created = true
    end

    if mode == 'clear' then
        dfhack.burrows.clearTiles(burrow)
        return {burrow_id = burrow.id, name = name, cleared = true}
    end

    local x1, y1, z1, x2, y2, z2 = util.req_box(params)
    local assign = (mode == 'add')
    local count = 0
    for z = z1, z2 do
        for y = y1, y2 do
            for x = x1, x2 do
                dfhack.burrows.setAssignedTile(burrow, xyz2pos(x, y, z), assign)
                count = count + 1
            end
        end
    end

    return {
        burrow_id = burrow.id,
        name = name,
        created = created,
        mode = mode,
        tiles_modified = count,
    }
end

function civ_alert(params)
    local action = util.req_str(params, 'action')
    local ca = reqscript('gui/civ-alert')

    if action == 'add_burrow' or action == 'remove_burrow' then
        local bname = util.req_str(params, 'burrow_name')
        local burrow = dfhack.burrows.findByName(bname)
        if not burrow then
            util.fail('NOT_FOUND', ('Burrow "%s" not found'):format(bname))
        end
        if action == 'add_burrow' then
            ca.add_civalert_burrow(burrow.id)
        else
            ca.remove_civalert_burrow(burrow.id)
        end
    elseif action == 'sound' then
        if not ca.can_sound_alarm() and df.global.plotinfo.alerts.civ_alert_idx == 0 then
            util.fail('BLOCKED', 'Cannot sound civilian alert: add at least one alert burrow first')
        end
        ca.sound_alarm()
    elseif action == 'clear' then
        ca.clear_alarm()
    else
        util.fail('INVALID_ARG', 'civ_alert action must be sound|clear|add_burrow|remove_burrow')
    end

    return {
        action = action,
        civ_alert_active = (df.global.plotinfo.alerts.civ_alert_idx ~= 0),
    }
end

function squad_create(params)
    local name = util.req_str(params, 'name')
    local leader_id = util.req_int(params, 'leader_unit_id')
    local leader = util.resolve_unit(leader_id)
    if leader.hist_figure_id < 0 then
        util.fail('INVALID_ARG', ('Unit #%d has no historical figure ID'):format(leader_id))
    end

    local ent = df.global.plotinfo.main.fortress_entity
    if not ent then util.fail('NO_FORT', 'Fortress entity not found') end

    -- Prefer MILITIA_COMMANDER if vacant, otherwise create/find MILITIA_CAPTAIN
    local cmd_pos, cap_pos = nil, nil
    for _, p in ipairs(ent.positions.own) do
        if p.code == 'MILITIA_COMMANDER' then cmd_pos = p
        elseif p.code == 'MILITIA_CAPTAIN' then cap_pos = p end
    end

    local assignment = nil
    if cmd_pos then
        for _, a in ipairs(ent.positions.assignments) do
            if a.position_id == cmd_pos.id and (a.histfig == leader.hist_figure_id or a.histfig < 0) then
                assignment = a
                break
            end
        end
    end
    if not assignment and cap_pos then
        for _, a in ipairs(ent.positions.assignments) do
            if a.position_id == cap_pos.id and (a.histfig == leader.hist_figure_id or a.histfig < 0) then
                assignment = a
                break
            end
        end
        if not assignment then
            assignment = df.entity_position_assignment:new()
            assignment.id = ent.positions.next_assignment_id
            ent.positions.next_assignment_id = ent.positions.next_assignment_id + 1
            assignment.position_id = cap_pos.id
            assignment.histfig = -1
            assignment.histfig2 = -1
            assignment.squad_id = -1
            assignment.assigned_army_controller_id = -1
            assignment.ab_id = -1
            assignment.st_id = -1
            assignment.vassal_of_entity_id = -1
            assignment.vassal_of_position_profile_id = -1
            ent.positions.assignments:insert('#', assignment)
        end
    end
    if not assignment then
        util.fail('BLOCKED', 'No military leadership position definition found in fortress entity')
    end

    -- Guard against DF v53 zero-initialized army controller ID (0 hijacks the captain off-map to world army #0, Lesson #64)
    if assignment.assigned_army_controller_id == 0 then
        assignment.assigned_army_controller_id = -1
    end

    assignment.histfig = leader.hist_figure_id
    local chosen_pos = (cmd_pos and assignment.position_id == cmd_pos.id) and cmd_pos or cap_pos
    if chosen_pos then
        for resp_id, enabled in ipairs(chosen_pos.responsibilities) do
            if enabled then
                local vec = ent.assignments_by_type[resp_id]
                if vec then
                    local found = false
                    for _, existing in ipairs(vec) do
                        if existing.id == assignment.id then found = true break end
                    end
                    if not found then vec:insert('#', assignment) end
                end
            end
        end
    end
    local hf = df.historical_figure.find(leader.hist_figure_id)
    if hf then
        local link = df.histfig_entity_link_positionst:new()
        link.entity_id = ent.id
        link.assignment_id = assignment.id
        link.start_year = dfhack.world.ReadCurrentYear()
        hf.entity_links:insert('#', link)
    end

    local squad = dfhack.military.makeSquad(assignment.id)
    if not squad then
        util.fail('LUA_ERROR', 'dfhack.military.makeSquad returned nil')
    end
    squad.alias = util.df_str(name)
    squad.name.nickname = ''
    -- DFHack v53 addToSquad() explicitly rejects squad_pos == 0 (Lua API.txt) and leaves
    -- positions[0].occupant == -1, which makes DF's C++ update_ammo() skip the squad (Lesson #65).
    -- Seat the appointed leader directly in slot 0 and sync uniform/equipment flags.
    if #squad.positions == 0 then
        util.fail('BLOCKED', ('Created squad #%d with 0 positions'):format(squad.id))
    end
    if leader.military.squad_id ~= -1 and leader.military.squad_id ~= squad.id then
        dfhack.military.removeFromSquad(leader.id)
    end
    squad.positions[0].occupant = leader.hist_figure_id
    leader.military.squad_id = squad.id
    leader.military.squad_position = 0
    leader.uniform.pickup_flags.update = true
    local eq = df.global.plotinfo.equipment
    eq.update.weapon = true
    eq.update.quiver = true
    eq.update.ammo = true
    squad.ammo.update.ammo = true

    return {
        squad_id = squad.id,
        name = util.utf8(dfhack.military.getSquadName(squad.id)),
        leader_unit_id = leader.id,
        leader_name = util.utf8(dfhack.units.getReadableName(leader)),
    }
end

function squad_assign(params)
    local squad_id = util.req_int(params, 'squad_id')
    local unit_id = util.req_int(params, 'unit_id')
    local action = params.action or 'add'
    local sq = df.squad.find(squad_id)
    if not sq then util.fail('NOT_FOUND', ('Squad #%d not found'):format(squad_id)) end
    local u = util.resolve_unit(unit_id)

    local slot = nil
    if action == 'add' then
        -- DFHack v53 addToSquad requires an explicit non-negative slot index (-1 fails).
        -- Try slot 0 only when vacant and compatible with leader_assignment, else first open slot 1..9.
        local candidate_slots = {}
        if #sq.positions > 0 and sq.positions[0].occupant == -1 then
            local ent = df.global.plotinfo.main.fortress_entity
            if ent and sq.leader_assignment >= 0 then
                for _, a in ipairs(ent.positions.assignments) do
                    if a.id == sq.leader_assignment then
                        if a.histfig < 0 then
                            a.histfig = u.hist_figure_id
                        end
                        if a.histfig == u.hist_figure_id then
                            table.insert(candidate_slots, 0)
                        end
                        break
                    end
                end
            end
        end
        for i = 1, #sq.positions - 1 do
            if sq.positions[i].occupant == -1 then
                table.insert(candidate_slots, i)
            end
        end
        if #candidate_slots == 0 then
            util.fail('BLOCKED', ('Squad #%d has no open slot for unit #%d'):format(squad_id, unit_id))
        end
        local added = false
        for _, cand in ipairs(candidate_slots) do
            if dfhack.military.addToSquad(u.id, sq.id, cand) then
                slot = cand
                added = true
                break
            end
        end
        if not added then
            util.fail('BLOCKED', ('Could not add unit #%d to squad #%d (ineligible)'):format(unit_id, squad_id))
        end
    elseif action == 'remove' then
        local ok = dfhack.military.removeFromSquad(u.id)
        if not ok then
            util.fail('BLOCKED', ('Could not remove unit #%d from squad'):format(unit_id))
        end
    else
        util.fail('INVALID_ARG', 'squad_assign action must be add|remove')
    end

    return {
        squad_id = sq.id,
        unit_id = u.id,
        slot = slot,
        action = action,
        unit_name = util.utf8(dfhack.units.getReadableName(u)),
    }
end

function squad_order(params)
    local squad_id = util.req_int(params, 'squad_id')
    local order = util.req_str(params, 'order')
    local sq = df.squad.find(squad_id)
    if not sq then util.fail('NOT_FOUND', ('Squad #%d not found'):format(squad_id)) end

    -- Clear prior squad orders cleanly
    for i = #sq.orders - 1, 0, -1 do
        local old = sq.orders[i]
        sq.orders:erase(i)
        old:delete()
    end

    if order == 'cancel' then
        sq.cur_routine_idx = 0
        return {squad_id = sq.id, order = 'cancel', routine_idx = 0}
    elseif order == 'train' then
        -- Routine 0 = Off Duty, Routine 1 = Staggered Training (6 months), Routine 2 = Constant Training (12 months)
        sq.cur_routine_idx = 2
        return {squad_id = sq.id, order = 'train', routine_idx = 2}
    elseif order == 'move' then
        local pos = util.req_pos(params, 'pos')
        local mo = df.squad_order_movest:new()
        mo.pos = pos
        sq.orders:insert('#', mo)
        -- Routine 2 = Constant 12-month active duty (Routine 1 is Staggered Training with 6 off-duty months, Lesson #66)
        sq.cur_routine_idx = 2
        local leader_vacant = (#sq.positions > 0 and sq.positions[0].occupant < 0)
        return {squad_id = sq.id, order = 'move', pos = util.pos_tbl(pos), routine_idx = 2, leader_vacant = leader_vacant}
    elseif order == 'kill' then
        local targets = params.target_unit_ids
        if type(targets) ~= 'table' or #targets == 0 then
            util.fail('INVALID_ARG', 'squad_order kill requires non-empty target_unit_ids array')
        end
        local ko = df.squad_order_kill_listst:new()
        local added = 0
        for _, tid in ipairs(targets) do
            local u = util.resolve_unit(math.floor(tonumber(tid)))
            if not dfhack.units.isDead(u) then
                ko.units:insert('#', u.id)
                added = added + 1
            end
        end
        if added == 0 then
            ko:delete()
            util.fail('INVALID_ARG', 'No living targets provided for kill order')
        end
        sq.orders:insert('#', ko)
        -- Routine 2 = Constant 12-month active duty (never Staggered Training Routine 1, Lesson #66)
        sq.cur_routine_idx = 2
        local leader_vacant = (#sq.positions > 0 and sq.positions[0].occupant < 0)
        return {squad_id = sq.id, order = 'kill', targets_count = added, routine_idx = 2, leader_vacant = leader_vacant}
    elseif order == 'patrol' then
        local rid = util.req_int(params, 'route_id')
        local found = nil
        for _, r in ipairs(df.global.plotinfo.waypoints.routes) do
            if r.id == rid then found = r break end
        end
        if not found then
            util.fail('NOT_FOUND', ('Patrol route #%d not found'):format(rid))
        end
        if #found.points == 0 then
            util.fail('BLOCKED', ('Patrol route #%d has no waypoints'):format(rid))
        end
        local po = df.squad_order_patrol_routest:new()
        po.route_id = found.id
        sq.orders:insert('#', po)
        sq.cur_routine_idx = 2
        return {
            squad_id = sq.id,
            order = 'patrol',
            route_id = found.id,
            route_name = util.utf8(found.name),
            routine_idx = 2,
        }
    elseif order == 'defend_burrow' then
        local bname = util.req_str(params, 'burrow_name')
        local burrow = dfhack.burrows.findByName(bname)
        if not burrow then
            util.fail('NOT_FOUND', ('Burrow "%s" not found'):format(bname))
        end
        local bo = df.squad_order_defend_burrowsst:new()
        bo.burrows:insert('#', burrow.id)
        sq.orders:insert('#', bo)
        sq.cur_routine_idx = 2
        return {
            squad_id = sq.id,
            order = 'defend_burrow',
            burrow_id = burrow.id,
            burrow_name = bname,
            routine_idx = 2,
        }
    else
        util.fail('INVALID_ARG', 'squad_order order must be move|kill|patrol|defend_burrow|train|cancel')
    end
end

-- Native Patrol Routes & Waypoints (for watchtowers, rampart guards, and cavern patrols).
function patrol_route(params)
    local action = (params.action or 'list'):lower()
    local wp = df.global.plotinfo.waypoints

    local function point_map()
        local m = {}
        for _, pt in ipairs(wp.points) do m[pt.id] = pt end
        return m
    end

    if action == 'list' then
        local pmap = point_map()
        local routes = {}
        for _, r in ipairs(wp.routes) do
            local pts = {}
            for _, pid in ipairs(r.points) do
                local pt = pmap[pid]
                table.insert(pts, {
                    id = pid,
                    name = pt and util.utf8(pt.name) or '',
                    pos = pt and util.pos_tbl(pt.pos) or nil,
                })
            end
            table.insert(routes, {
                id = r.id,
                name = util.utf8(r.name),
                points = util.arr(pts),
            })
        end
        return {routes = util.arr(routes)}
    end

    if action == 'create' then
        local name = util.req_str(params, 'name')
        local pts = params.points
        if type(pts) ~= 'table' or #pts < 2 then
            util.fail('INVALID_ARG', 'patrol_route create requires "points" array with at least 2 {x,y,z} waypoints')
        end
        local validated = {}
        for i, p in ipairs(pts) do
            local pos = xyz2pos(math.floor(tonumber(p.x)), math.floor(tonumber(p.y)), math.floor(tonumber(p.z)))
            if not dfhack.maps.isValidTilePos(pos) then
                util.fail('INVALID_ARG', ('Waypoint %d (%d,%d,%d) out of map bounds'):format(i, pos.x, pos.y, pos.z))
            end
            local des = dfhack.maps.getTileFlags(pos)
            if des and des.hidden then
                util.fail('BLOCKED', ('Waypoint %d (%d,%d,%d) is hidden (fog of war)'):format(i, pos.x, pos.y, pos.z))
            end
            table.insert(validated, {pos = pos, label = p.name or (name .. ' #' .. tostring(i))})
        end

        local route = df.routest:new()
        route.id = wp.next_route_id
        wp.next_route_id = wp.next_route_id + 1
        route.name = util.df_str(name)

        local created_pts = {}
        for _, v in ipairs(validated) do
            local pt = df.pointst:new()
            pt.id = wp.next_point_id
            wp.next_point_id = wp.next_point_id + 1
            pt.name = util.df_str(v.label)
            pt.pos = v.pos
            pt.tile = 33
            pt.fg_color = 11
            pt.bg_color = 1
            wp.points:insert('#', pt)
            route.points:insert('#', pt.id)
            table.insert(created_pts, {id = pt.id, name = v.label, pos = util.pos_tbl(v.pos)})
        end
        wp.routes:insert('#', route)

        return {
            action = 'create',
            route_id = route.id,
            name = name,
            points = util.arr(created_pts),
        }
    end

    if action == 'delete' then
        local rid = util.req_int(params, 'route_id')
        local ridx, route = nil, nil
        for i, r in ipairs(wp.routes) do
            if r.id == rid then ridx = i; route = r; break end
        end
        if not route then
            util.fail('NOT_FOUND', ('Patrol route #%d not found'):format(rid))
        end
        -- Clear any squad patrol order pointing to this route first
        local group_id = df.global.plotinfo.group_id
        for _, sq in ipairs(df.global.world.squads.all) do
            if sq.entity_id == group_id then
                for i = #sq.orders - 1, 0, -1 do
                    local ord = sq.orders[i]
                    if df.squad_order_patrol_routest:is_instance(ord) and ord.route_id == rid then
                        sq.orders:erase(i)
                        ord:delete()
                    end
                end
            end
        end
        -- Delete waypoints used solely by this route
        local pt_ids = {}
        for _, pid in ipairs(route.points) do pt_ids[pid] = true end
        wp.routes:erase(ridx)
        route:delete()
        for _, other in ipairs(wp.routes) do
            for _, pid in ipairs(other.points) do pt_ids[pid] = nil end
        end
        for i = #wp.points - 1, 0, -1 do
            if pt_ids[wp.points[i].id] then
                local pt = wp.points[i]
                wp.points:erase(i)
                pt:delete()
            end
        end
        return {action = 'delete', route_id = rid, deleted = true}
    end

    util.fail('INVALID_ARG', 'patrol_route action must be list|create|delete')
end

-- Fair-play Off-Map Military Expeditions (World Map Missions: recon, raid, pillage, raze,
-- steal_livestock, demand_tribute, conquer, free_captives, plus recall, status & reports).
local MISSION_SPECS = {
    recon = {intent = 'EXPLORE', flags = {}},
    explore = {intent = 'EXPLORE', flags = {}},
    raid = {intent = 'RAID', flags = {TAKE_ITEMS = true, TAKE_ARTIFACTS = true}},
    pillage = {intent = 'PILLAGE', flags = {TAKE_ITEMS = true, TAKE_ARTIFACTS = true}},
    raze = {intent = 'OBLITERATION', flags = {}},
    steal_livestock = {intent = 'RAID', flags = {STEAL_LIVESTOCK = true}},
    demand_tribute = {intent = 'DEMAND_TRIBUTE', flags = {DEMAND_TRIBUTE_ONE_TIME = true}},
    demand_tribute_ongoing = {intent = 'DEMAND_TRIBUTE', flags = {DEMAND_TRIBUTE_ONGOING = true}},
    conquer = {intent = 'TAKE_OVER_SITE', flags = {}},
    free_captives = {intent = 'RAID', flags = {FREE_OWN_CAPTIVES = true, FREE_OTHER_CAPTIVES = true}},
}

local function site_smm_center(site)
    return math.floor((site.global_min_x + site.global_max_x) / 2) * 3 + 1,
           math.floor((site.global_min_y + site.global_max_y) / 2) * 3 + 1
end

local function site_landmass(site)
    local wd = df.global.world.world_data
    return wd.region_map[site.pos.x]:_displace(site.pos.y).landmass_id
end

local function find_squad_army(sq)
    for _, sp in ipairs(sq.positions) do
        if sp.occupant >= 0 then
            local hf = df.historical_figure.find(sp.occupant)
            local aid = hf and hf.info and hf.info.whereabouts and hf.info.whereabouts.army_id or -1
            if aid >= 0 then
                local army = df.army.find(aid)
                if army then return army end
            end
        end
    end
    return nil
end

function squad_mission(params)
    local utils = require('utils')
    local action = (params.action or 'status'):lower()
    local group_id = df.global.plotinfo.group_id
    local fort_site = dfhack.world.getCurrentSite()
    if not fort_site then
        util.fail('NO_FORT', 'Current fortress site not found')
    end

    if action == 'status' then
        local squads_out = {}
        local ok_ss, ss = pcall(reqscript, 'fix/stuck-squad')
        local stuck_count = 0
        if ok_ss and ss and ss.scan_fort_armies then
            local stuck = ss.scan_fort_armies()
            stuck_count = stuck and #stuck or 0
        end
        for _, sq in ipairs(df.global.world.squads.all) do
            if sq.entity_id == group_id then
                local on_map, off_map, total = 0, 0, 0
                for _, sp in ipairs(sq.positions) do
                    if sp.occupant >= 0 then
                        total = total + 1
                        local hf = df.historical_figure.find(sp.occupant)
                        local aid = hf and hf.info and hf.info.whereabouts and hf.info.whereabouts.army_id or -1
                        if aid >= 0 then off_map = off_map + 1 else on_map = on_map + 1 end
                    end
                end
                local ac = (sq.assigned_army_controller_id >= 0) and df.army_controller.find(sq.assigned_army_controller_id) or nil
                local army = find_squad_army(sq)
                local m_info = nil
                if ac then
                    local ts = (ac.site_id >= 0) and df.world_site.find(ac.site_id) or nil
                    local g = (ac.goal == df.army_controller_goal_type.SITE_INVASION) and ac.data.goal_site_invasion or nil
                    m_info = {
                        controller_id = ac.id,
                        goal = df.army_controller_goal_type[ac.goal] or tostring(ac.goal),
                        target_site_id = ac.site_id,
                        target_site_name = ts and util.readable_name(ts.name, false) or nil,
                        intent = g and (df.invasion_intent_type[g.invasion_intent] or tostring(g.invasion_intent)) or nil,
                        stage = g and (df.invasion_stage_type[g.invasion_stage] or tostring(g.invasion_stage)) or nil,
                        returning_home = g and g.flag.RETURNING_HOME or false,
                        done = ac.flag.done_for_dwarf_mode,
                        army_id = army and army.id or nil,
                        army_pos = army and {x = army.pos.x, y = army.pos.y} or nil,
                    }
                end
                table.insert(squads_out, {
                    squad_id = sq.id,
                    name = util.utf8(dfhack.military.getSquadName(sq.id)),
                    members_total = total,
                    on_map = on_map,
                    off_map = off_map,
                    routine_idx = sq.cur_routine_idx,
                    orders_count = #sq.orders,
                    mission = m_info,
                })
            end
        end
        return {
            fort_site_id = fort_site.id,
            fort_landmass = site_landmass(fort_site),
            stuck_armies_count = stuck_count,
            squads = util.arr(squads_out),
            mission_reports_count = #df.global.world.status.mission_reports,
            spoils_reports_count = #df.global.world.status.spoils_reports,
        }
    end

    if action == 'reports' then
        local limit = util.opt_int(params, 'limit', 15)

        local function tick_date(y, t)
            local yt = tonumber(t) or 0
            if yt < 0 then yt = 0 end
            local doy = math.floor(yt / 1200)
            return {year = tonumber(y) or 0, month = math.floor(doy / 28) + 1, day = (doy % 28) + 1}
        end

        local function hf_label(hf_id)
            if hf_id == nil or hf_id < 0 then return nil end
            local hf = df.historical_figure.find(hf_id)
            if not hf then return ('hf#' .. tostring(hf_id)) end
            local nm = util.readable_name(hf.name, false)
            local cr = df.creature_raw.find(hf.race)
            local race = cr and cr.creature_id or nil
            return race and (nm .. ' (' .. race .. ')') or nm
        end

        local function entity_label(eid)
            if eid == nil or eid < 0 then return nil end
            local ent = df.historical_entity.find(eid)
            if not ent then return ('ent#' .. tostring(eid)) end
            local nm = util.readable_name(ent.name, false)
            local cr = df.creature_raw.find(ent.race)
            local race = cr and cr.creature_id or nil
            return race and (nm .. ' (' .. race .. ')') or nm
        end

        local function describe_site(sid)
            local ts = df.world_site.find(sid)
            if not ts then return {id = sid, name = tostring(sid)} end
            local dx = ts.pos.x - fort_site.pos.x
            local dy = ts.pos.y - fort_site.pos.y
            local dist = math.floor(math.sqrt(dx * dx + dy * dy) * 10 + 0.5) / 10
            local owner_name, owner_race = nil, nil
            if ts.cur_owner_id >= 0 then
                local ent = df.historical_entity.find(ts.cur_owner_id)
                if ent then
                    owner_name = util.readable_name(ent.name, false)
                    local cr = df.creature_raw.find(ent.race)
                    owner_race = cr and cr.creature_id or tostring(ent.race)
                end
            end
            local bld_counts = {}
            for _, ab in ipairs(ts.buildings) do
                local bt = df.abstract_building_type[ab:getType()] or tostring(ab:getType())
                bld_counts[bt] = (bld_counts[bt] or 0) + 1
            end
            return {
                id = ts.id,
                name = util.readable_name(ts.name, false),
                name_en = util.readable_name(ts.name, true),
                type = df.world_site_type[ts.type] or tostring(ts.type),
                dist = dist,
                pos = {x = ts.pos.x, y = ts.pos.y},
                owner = owner_name,
                owner_race = owner_race,
                structures_count = #ts.buildings,
                structures = bld_counts,
            }
        end

        local function resolve_subtype(it_val, sub_val)
            if sub_val == nil or sub_val < 0 then return nil end
            local it_name = df.item_type[it_val]
            if not it_name then return tostring(sub_val) end
            local cls = df['itemdef_' .. string.lower(it_name) .. 'st']
            if not cls then return tostring(sub_val) end
            local vec = cls.get_vector()
            local def = vec and vec[sub_val] or nil
            return def and def.id or tostring(sub_val)
        end

        local function decode_history_event(eid, fallback_y, fallback_t)
            local ev = df.history_event.find(eid)
            if not ev then
                return {event_id = eid, type = 'UNKNOWN', date = tick_date(fallback_y, fallback_t)}
            end
            local etype = df.history_event_type[ev:getType()] or tostring(ev:getType())
            local row = {
                event_id = ev.id,
                type = etype,
                year = ev.year,
                date = tick_date(ev.year, ev.seconds),
                details = {},
            }
            local HF_KEYS = {
                victim_hf = true, slayer_hf = true, wounder_hf = true, woundee_hf = true,
                hfid = true, histfig = true, histfig1 = true, histfig2 = true,
                attacker_hfid = true, defender_hfid = true, thief_hf = true,
                capturer_hf = true, prisoner_hf = true, abductor = true, abductee = true,
                leader = true, speaker = true,
                attacker_general_hf = true, defender_general_hf = true,
                a_tactician_hfid = true, d_tactician_hfid = true,
                a_leader_hfid = true, d_leader_hfid = true,
            }
            local ENT_KEYS = {
                entity = true, civ = true, site_civ = true, attacker_civ = true,
                defender_civ = true, group = true,
            }
            local NUM_KEYS = {
                a_tactics_roll = true, d_tactics_roll = true,
                a_number = true, a_slain = true, d_number = true, d_slain = true,
            }
            local HF_VEC_KEYS = {
                a_hfid = true, d_hfid = true, group1 = true, group2 = true,
            }
            for k, v in pairs(ev) do
                local ks = tostring(k)
                if type(v) == 'number' and v >= 0 then
                    if HF_KEYS[ks] then
                        row.details[ks] = hf_label(v)
                    elseif ENT_KEYS[ks] then
                        row.details[ks] = entity_label(v)
                    elseif NUM_KEYS[ks] then
                        row.details[ks] = v
                    elseif ks == 'site' or ks == 'site_id' or ks == 'source_site' or ks == 'dest_site' then
                        local ts = df.world_site.find(v)
                        row.details[ks] = ts and (util.readable_name(ts.name, false) .. ' (#' .. tostring(v) .. ')') or tostring(v)
                    elseif ks == 'artifact' or ks == 'artifact_id' then
                        local art = df.artifact_record.find(v)
                        row.details[ks] = art and util.readable_name(art.name, false) or tostring(v)
                    elseif (ks == 'cause' or ks == 'death_cause') and df.death_type and df.death_type[v] then
                        row.details[ks] = df.death_type[v]
                    elseif ks == 'slayer_race' or ks == 'race' or ks == 'a_race' or ks == 'd_race' then
                        local cr = df.creature_raw.find(v)
                        row.details[ks] = cr and cr.creature_id or tostring(v)
                    elseif ks == 'item_type' and df.item_type[v] then
                        row.details[ks] = df.item_type[v]
                    elseif ks == 'reason' and df.history_event_reason and df.history_event_reason[v] then
                        row.details[ks] = df.history_event_reason[v]
                    elseif ks == 'subtype' and etype == 'HIST_FIGURE_SIMPLE_BATTLE_EVENT'
                           and df.history_event_simple_battle_subtype and df.history_event_simple_battle_subtype[v] then
                        row.details[ks] = df.history_event_simple_battle_subtype[v]
                    end
                elseif HF_VEC_KEYS[ks] and v and #v > 0 then
                    local names = {}
                    for vi = 0, #v - 1 do
                        table.insert(names, hf_label(v[vi]))
                    end
                    row.details[ks] = util.arr(names)
                end
            end
            return row
        end

        local m_all = df.global.world.status.mission_reports
        local missions = {}
        local m_start = math.max(0, #m_all - limit)
        for i = #m_all - 1, m_start, -1 do
            local r = m_all[i]
            local searched = {}
            local seen_sites = {}
            for _, sid in ipairs(r.searched_site) do
                seen_sites[sid] = true
                table.insert(searched, describe_site(sid))
            end

            local campaigns = {}
            local total_events = 0
            for cidx, camp in ipairs(r.campaigns) do
                local tcnt = camp.travel_count or 0
                local dep_y, dep_t, ret_y, ret_t = nil, nil, nil, nil
                if tcnt > 0 and #camp.travel_year >= tcnt and #camp.travel_year_tick >= tcnt then
                    dep_y = camp.travel_year[0]
                    dep_t = camp.travel_year_tick[0]
                    ret_y = camp.travel_year[tcnt - 1]
                    ret_t = camp.travel_year_tick[tcnt - 1]
                end
                local dur_days = nil
                if dep_y and ret_y then
                    local dticks = (ret_y - dep_y) * 403200 + (ret_t - dep_t)
                    dur_days = math.max(0, math.floor(dticks / 1200 + 0.5))
                end

                local evs = {}
                local ecnt = camp.events_count or 0
                total_events = total_events + ecnt
                for ej = 0, math.min(ecnt, #camp.event_id) - 1 do
                    local eid = camp.event_id[ej]
                    local ey = (ej < #camp.event_year) and camp.event_year[ej] or r.year
                    local et = (ej < #camp.event_year_tick) and camp.event_year_tick[ej] or r.year_tick
                    local dec = decode_history_event(eid, ey, et)
                    table.insert(evs, dec)
                    -- Also collect site info if event references a site not in searched_site
                    local raw_ev = df.history_event.find(eid)
                    if raw_ev then
                        local ok_s, s_val = pcall(function() return raw_ev.site end)
                        if ok_s and type(s_val) == 'number' and s_val >= 0 and not seen_sites[s_val] then
                            seen_sites[s_val] = true
                            table.insert(searched, describe_site(s_val))
                        end
                    end
                end

                table.insert(campaigns, {
                    campaign_index = cidx,
                    travel_steps = tcnt,
                    departure_date = dep_y and tick_date(dep_y, dep_t) or nil,
                    return_date = ret_y and tick_date(ret_y, ret_t) or nil,
                    duration_days = dur_days,
                    events_count = ecnt,
                    events = util.arr(evs),
                })
            end

            table.insert(missions, {
                index = i,
                title = util.utf8(r.title),
                year = r.year,
                year_tick = r.year_tick,
                date = tick_date(r.year, r.year_tick),
                campaigns_count = #r.campaigns,
                events_count = total_events,
                campaigns = util.arr(campaigns),
                searched_sites = util.arr(searched),
            })
        end

        local s_all = df.global.world.status.spoils_reports
        local spoils = {}
        local s_start = math.max(0, #s_all - limit)
        for i = #s_all - 1, s_start, -1 do
            local sr = s_all[i]
            local items = {}
            for j = 0, #sr.item_types - 1 do
                local it_v = sr.item_types[j]
                local sub_v = (j < #sr.item_subtypes) and sr.item_subtypes[j] or -1
                local mt = (j < #sr.mat_types) and sr.mat_types[j] or -1
                local mi = (j < #sr.mat_indices) and sr.mat_indices[j] or -1
                local minfo = (mt >= 0) and dfhack.matinfo.decode(mt, mi) or nil
                table.insert(items, {
                    item_type = df.item_type[it_v] or tostring(it_v),
                    item_subtype = resolve_subtype(it_v, sub_v),
                    material = minfo and minfo:toString() or nil,
                    count = (j < #sr.item_counts) and sr.item_counts[j] or 1,
                })
            end
            local creatures = {}
            for j = 0, #sr.creature_races - 1 do
                local cr = df.creature_raw.find(sr.creature_races[j])
                table.insert(creatures, {
                    race = cr and cr.creature_id or tostring(sr.creature_races[j]),
                    count = (j < #sr.creature_counts) and sr.creature_counts[j] or 1,
                })
            end
            table.insert(spoils, {
                index = i,
                title = util.utf8(sr.title),
                year = sr.year,
                year_tick = sr.year_tick,
                date = tick_date(sr.year, sr.year_tick),
                empty = (#items == 0 and #creatures == 0),
                items = util.arr(items),
                creatures = util.arr(creatures),
            })
        end
        return {
            mission_reports = util.arr(missions),
            spoils_reports = util.arr(spoils),
        }
    end

    if action == 'send' then
        local mtype = util.req_str(params, 'mission'):lower()
        local spec = MISSION_SPECS[mtype]
        if not spec then
            local valid = {}
            for k in pairs(MISSION_SPECS) do table.insert(valid, k) end
            table.sort(valid)
            util.fail('INVALID_ARG', ('Unknown mission "%s". Valid: %s'):format(mtype, table.concat(valid, ', ')))
        end

        local site_id = util.req_int(params, 'site_id')
        local target_site = df.world_site.find(site_id)
        if not target_site then
            util.fail('NOT_FOUND', ('World site #%d not found'):format(site_id))
        end
        if target_site.id == fort_site.id then
            util.fail('INVALID_ARG', 'Cannot send a military mission to your own fortress site')
        end
        local fort_lm = site_landmass(fort_site)
        local target_lm = site_landmass(target_site)
        if target_lm ~= fort_lm then
            util.fail('BLOCKED', ('Site #%d (%s) is on landmass #%d, unreachable from fortress landmass #%d'):format(
                target_site.id, util.readable_name(target_site.name, false), target_lm, fort_lm))
        end

        local raw_ids = params.squad_ids
        if type(raw_ids) ~= 'table' or #raw_ids == 0 then
            raw_ids = {util.req_int(params, 'squad_id')}
        end

        local squads = {}
        for _, raw_sid in ipairs(raw_ids) do
            local sid = math.floor(tonumber(raw_sid))
            local sq = df.squad.find(sid)
            if not sq or sq.entity_id ~= group_id then
                util.fail('NOT_FOUND', ('Fortress squad #%d not found'):format(sid))
            end
            if sq.assigned_army_controller_id >= 0 then
                util.fail('BLOCKED', ('Squad #%d (%s) is already assigned to mission controller #%d'):format(
                    sq.id, util.utf8(dfhack.military.getSquadName(sq.id)), sq.assigned_army_controller_id))
            end
            if #sq.positions == 0 or sq.positions[0].occupant < 0 then
                util.fail('BLOCKED', ('Squad #%d has no leader in slot 0 (Lesson #65)'):format(sq.id))
            end
            local living = 0
            for _, sp in ipairs(sq.positions) do
                if sp.occupant >= 0 then
                    local u = df.unit.find(df.historical_figure.find(sp.occupant) and df.historical_figure.find(sp.occupant).unit_id or -1)
                    if u and not dfhack.units.isDead(u) then living = living + 1 end
                end
            end
            if living == 0 then
                util.fail('BLOCKED', ('Squad #%d has no living on-map soldiers'):format(sq.id))
            end
            table.insert(squads, sq)
        end

        local gov = df.historical_entity.find(group_id)
        if not gov then util.fail('NO_FORT', 'Fortress site government entity not found') end

        local issuer_hf = squads[1].positions[0].occupant
        local tx, ty = site_smm_center(target_site)
        local fx, fy = site_smm_center(fort_site)

        local c = df.army_controller:new()
        c.id = df.global.army_controller_next_id
        df.global.army_controller_next_id = c.id + 1
        c.entity_id = group_id
        c.site_id = target_site.id
        c.subregion_id = -1
        c.pos_x = tx
        c.pos_y = ty
        c.year = df.global.cur_year
        c.year_tick = df.global.cur_year_tick
        c.parent_id = -1
        c.master_id = c.id
        c.master_hf = issuer_hf
        c.commander_hf = -1
        c.pool_id = -1
        c.number_pop = -1
        c.percentage_pop = 0
        c.origin_task_holder_nemesis_id = -1
        c.origin_task_id = -1
        c.origin_plot_holder_nemesis_id = -1
        c.origin_plot_id = -1

        local g = df.army_controller_goal_site_invasionst:new()
        g.source_abs_smm_x = fx
        g.source_abs_smm_y = fy
        g.invasion_intent = df.invasion_intent_type[spec.intent]
        g.invasion_stage = df.invasion_stage_type.ORGANIZE
        for fname, fval in pairs(spec.flags) do
            g.flag[fname] = fval
        end
        if params.steal_livestock then g.flag.STEAL_LIVESTOCK = true end
        if params.free_captives then
            g.flag.FREE_OWN_CAPTIVES = true
            g.flag.FREE_OTHER_CAPTIVES = true
        end
        if params.take_artifacts then g.flag.TAKE_ARTIFACTS = true end

        c.data.goal_site_invasion = g
        c.goal = df.army_controller_goal_type.SITE_INVASION

        for _, sq in ipairs(squads) do
            utils.insert_sorted(c.assigned_squads, sq.id)
        end
        df.global.world.army_controllers.all:insert('#', c)
        gov.army_controllers:insert('#', c)

        local dispatched = {}
        for _, sq in ipairs(squads) do
            for i = #sq.orders - 1, 0, -1 do
                local old = sq.orders[i]
                sq.orders:erase(i)
                old:delete()
            end
            sq.assigned_army_controller_id = c.id
            sq.cur_routine_idx = 2
            local ro = df.squad_order_raid_sitest:new()
            ro.site_id = target_site.id
            ro.origin_army_controller = c.id
            ro.issuer_hf = sq.positions[0].occupant
            ro.year = df.global.cur_year
            ro.year_tick = df.global.cur_year_tick
            sq.orders:insert('#', ro)
            table.insert(dispatched, {
                squad_id = sq.id,
                name = util.utf8(dfhack.military.getSquadName(sq.id)),
            })
        end

        return {
            action = 'send',
            controller_id = c.id,
            mission = mtype,
            intent = spec.intent,
            target_site_id = target_site.id,
            target_site_name = util.readable_name(target_site.name, false),
            landmass = target_lm,
            squads = util.arr(dispatched),
        }
    end

    if action == 'recall' then
        local sid = util.req_int(params, 'squad_id')
        local sq = df.squad.find(sid)
        if not sq or sq.entity_id ~= group_id then
            util.fail('NOT_FOUND', ('Fortress squad #%d not found'):format(sid))
        end
        if sq.assigned_army_controller_id < 0 then
            util.fail('BLOCKED', ('Squad #%d is not currently assigned to an off-map mission'):format(sid))
        end
        local ac = df.army_controller.find(sq.assigned_army_controller_id)
        local army = find_squad_army(sq)
        if army and ac and ac.goal == df.army_controller_goal_type.SITE_INVASION then
            ac.data.goal_site_invasion.flag.RETURNING_HOME = true
            return {
                action = 'recall',
                mode = 'returning_home',
                squad_id = sq.id,
                controller_id = ac.id,
                army_id = army.id,
            }
        end
        -- Still organizing / on-map: cancel cleanly immediately
        local cid = sq.assigned_army_controller_id
        sq.assigned_army_controller_id = -1
        for i = #sq.orders - 1, 0, -1 do
            if df.squad_order_raid_sitest:is_instance(sq.orders[i]) then
                local old = sq.orders[i]
                sq.orders:erase(i)
                old:delete()
            end
        end
        if ac then
            utils.erase_sorted(ac.assigned_squads, sq.id)
            if #ac.assigned_squads == 0 then
                ac.flag.done_for_dwarf_mode = true
                ac.flag.delete_me = true
            end
        end
        return {
            action = 'recall',
            mode = 'cancelled_before_departure',
            squad_id = sq.id,
            controller_id = cid,
        }
    end

    util.fail('INVALID_ARG', 'squad_mission action must be status|reports|send|recall')
end

-- Fair-play World Map reconnaissance: lists visible world sites sorted by concentric distance
-- around our current fortress (equivalent to inspecting the native World Map screen), plus
-- active fortress squad army-controller missions.
function world_sites(params)
    local site = dfhack.world.getCurrentSite()
    if not site then
        util.fail('NO_FORT', 'Current fortress site not found')
    end
    local limit = util.opt_int(params, 'limit', 25)
    local max_dist = params.max_dist and tonumber(params.max_dist) or nil
    local race_filter = params.race and tostring(params.race):upper() or nil

    local LAIR_TYPES = {
        LairShrine = true, LairSimple = true, LairMound = true, LairBurrow = true,
        Camp = true, Cave = true,
    }

    local sites = {}
    for _, s in ipairs(df.global.world.world_data.sites) do
        if s.id ~= site.id then
            local dx = s.pos.x - site.pos.x
            local dy = s.pos.y - site.pos.y
            local dist = math.floor(math.sqrt(dx * dx + dy * dy) * 10 + 0.5) / 10
            if not max_dist or dist <= max_dist then
                local stype = df.world_site_type[s.type] or tostring(s.type)
                local owner_name, owner_race = '', ''
                if s.cur_owner_id >= 0 then
                    local ent = df.historical_entity.find(s.cur_owner_id)
                    if ent then
                        owner_name = util.readable_name(ent.name, false)
                        local cr = df.creature_raw.find(ent.race)
                        owner_race = cr and cr.creature_id or tostring(ent.race)
                    end
                end
                local category = LAIR_TYPES[stype] and 'LAIR' or (owner_race ~= '' and owner_race or 'RUIN')
                if (not race_filter) or (category == race_filter) or (owner_race == race_filter) then
                    table.insert(sites, {
                        id = s.id,
                        dist = dist,
                        x = s.pos.x,
                        y = s.pos.y,
                        type = stype,
                        category = category,
                        name = util.readable_name(s.name, false),
                        owner_id = (s.cur_owner_id >= 0) and s.cur_owner_id or nil,
                        owner = (owner_name ~= '') and owner_name or nil,
                        owner_race = (owner_race ~= '') and owner_race or nil,
                    })
                end
            end
        end
    end
    table.sort(sites, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        return a.id < b.id
    end)
    local trimmed = {}
    for i = 1, math.min(#sites, limit) do
        table.insert(trimmed, sites[i])
    end

    local active_missions = {}
    local group_id = df.global.plotinfo.group_id
    for _, sq in ipairs(df.global.world.squads.all) do
        if sq.entity_id == group_id and sq.assigned_army_controller_id >= 0 then
            local ac = df.army_controller.find(sq.assigned_army_controller_id)
            local target_name = nil
            if ac and ac.site_id >= 0 then
                local ts = df.world_site.find(ac.site_id)
                if ts then target_name = util.readable_name(ts.name, false) end
            end
            table.insert(active_missions, {
                squad_id = sq.id,
                squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
                army_controller_id = sq.assigned_army_controller_id,
                goal = ac and (df.army_controller_goal_type[ac.goal] or tostring(ac.goal)) or nil,
                target_site_id = ac and ac.site_id or nil,
                target_site_name = target_name,
            })
        end
    end

    return {
        fort_site = {
            id = site.id,
            x = site.pos.x,
            y = site.pos.y,
            name = util.readable_name(site.name, false),
        },
        total_matching = #sites,
        sites = util.arr(trimmed),
        active_missions = util.arr(active_missions),
    }
end
