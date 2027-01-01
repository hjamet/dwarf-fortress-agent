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
    else
        util.fail('INVALID_ARG', 'squad_order order must be move|kill|train|cancel')
    end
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
