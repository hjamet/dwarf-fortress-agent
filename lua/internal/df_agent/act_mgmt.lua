-- Work orders, noble appointments, levers, and DFHack automation helpers.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_mgmt cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local ROLE_SKILL_HINTS = {
    MANAGER = df.job_skill.ORGANIZATION,
    BOOKKEEPER = df.job_skill.RECORD_KEEPING,
    BROKER = df.job_skill.APPRAISAL,
    CHIEF_MEDICAL_DWARF = df.job_skill.DIAGNOSE,
    MILITIA_COMMANDER = df.job_skill.LEADERSHIP,
    MILITIA_CAPTAIN = df.job_skill.LEADERSHIP,
    SHERIFF = df.job_skill.INTIMIDATION,
    CAPTAIN_OF_THE_GUARD = df.job_skill.LEADERSHIP,
}

local ORDER_ALIASES = {
    brew_plant = {job = 'CustomReaction', reaction = 'BREW_DRINK_FROM_PLANT'},
    brew_fruit = {job = 'CustomReaction', reaction = 'BREW_DRINK_FROM_PLANT_GROWTH'},
    brew_drink = {job = 'CustomReaction', reaction = 'BREW_DRINK_FROM_PLANT'},
    prepare_meal = {job = 'PrepareMeal', meal_ingredients = 2},
    lavish_meal = {job = 'PrepareMeal', meal_ingredients = 4},
    bed = {job = 'ConstructBed', material_category = {'wood'}},
    barrel = {job = 'MakeBarrel', material_category = {'wood'}},
    bin = {job = 'ConstructBin', material_category = {'wood'}},
    bucket = {job = 'MakeBucket', material_category = {'wood'}},
    cage = {job = 'MakeCage', material_category = {'wood'}},
    wheelbarrow = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_WHEELBARROW', material_category = {'wood'}},
    nest_box = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_NEST_BOX', material_category = {'wood'}},
    traction_bench = {job = 'ConstructTractionBench'},
    splint = {job = 'ConstructSplint', material_category = {'wood'}},
    crutch = {job = 'ConstructCrutch', material_category = {'wood'}},
    table = {job = 'ConstructTable', material = 'INORGANIC'},
    chair = {job = 'ConstructThrone', material = 'INORGANIC'},
    door = {job = 'ConstructDoor', material = 'INORGANIC'},
    coffin = {job = 'ConstructCoffin', material = 'INORGANIC'},
    cabinet = {job = 'ConstructCabinet', material = 'INORGANIC'},
    chest = {job = 'ConstructChest', material = 'INORGANIC'},
    statue = {job = 'ConstructStatue', material = 'INORGANIC'},
    slab = {job = 'ConstructSlab', material = 'INORGANIC'},
    blocks = {job = 'ConstructBlocks', material = 'INORGANIC'},
    mechanisms = {job = 'ConstructMechanisms', material = 'INORGANIC'},
    rock_pot = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_LARGE_POT', material = 'INORGANIC'},
    bookcase = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_BOOKCASE', material = 'INORGANIC'},
    wood_bookcase = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_BOOKCASE', material_category = {'wood'}},
    pedestal = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_PEDESTAL', material = 'INORGANIC'},
    altar = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_ALTAR', material = 'INORGANIC'},
    display_case = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_DISPLAY_CASE', material = 'INORGANIC'},
    mug = {job = 'MakeGoblet', material = 'INORGANIC'},
    charcoal = {job = 'MakeCharcoal'},
    ash = {job = 'MakeAsh'},
    rock_craft = {job = 'MakeCrafts', material = 'INORGANIC'},
    wood_craft = {job = 'MakeCrafts', material_category = {'wood'}},
    wood_blocks = {job = 'ConstructBlocks', material_category = {'wood'}},
    wood_table = {job = 'ConstructTable', material_category = {'wood'}},
    wood_chair = {job = 'ConstructThrone', material_category = {'wood'}},
    wood_door = {job = 'ConstructDoor', material_category = {'wood'}},
    wood_cabinet = {job = 'ConstructCabinet', material_category = {'wood'}},
    wood_chest = {job = 'ConstructChest', material_category = {'wood'}},
    wood_coffin = {job = 'ConstructCoffin', material_category = {'wood'}},
    wood_mug = {job = 'MakeGoblet', material_category = {'wood'}},
    helm = {job = 'MakeHelm', item_subtype = 'ITEM_HELM_HELM'},
    breastplate = {job = 'MakeArmor', item_subtype = 'ITEM_ARMOR_BREASTPLATE'},
    mail_shirt = {job = 'MakeArmor', item_subtype = 'ITEM_ARMOR_MAIL_SHIRT'},
    greaves = {job = 'MakePants', item_subtype = 'ITEM_PANTS_GREAVES'},
    gauntlets = {job = 'MakeGloves', item_subtype = 'ITEM_GLOVES_GAUNTLETS'},
    high_boots = {job = 'MakeShoes', item_subtype = 'ITEM_SHOES_BOOTS'},
    shield = {job = 'MakeShield', item_subtype = 'ITEM_SHIELD_SHIELD'},
    buckler = {job = 'MakeShield', item_subtype = 'ITEM_SHIELD_BUCKLER'},
    battle_axe = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_AXE_BATTLE'},
    war_hammer = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_HAMMER_WAR'},
    short_sword = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_SWORD_SHORT'},
    spear = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_SPEAR'},
    crossbow = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_CROSSBOW', material_category = {'wood'}},
    metal_crossbow = {job = 'MakeWeapon', item_subtype = 'ITEM_WEAPON_CROSSBOW'},
    bolts = {job = 'MakeAmmo', item_subtype = 'ITEM_AMMO_BOLTS', material_category = {'wood'}},
    metal_bolts = {job = 'MakeAmmo', item_subtype = 'ITEM_AMMO_BOLTS'},
    quiver = {job = 'MakeQuiver', material_category = {'leather'}},
    serrated_disc = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_LARGESERRATEDDISC'},
    spiked_ball = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_SPIKEDBALL'},
    giant_axe_blade = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_GIANTAXEBLADE'},
    menacing_spike = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_MENACINGSPIKE'},
}

function order_add(params)
    local workorder = reqscript('workorder')
    local raw_job = util.req_str(params, 'job')
    local alias = ORDER_ALIASES[raw_job:lower()]
    local amount = util.opt_int(params, 'amount', 5)
    local freq = params.frequency or 'OneTime'

    local spec = {
        id = 1,
        job = alias and alias.job or raw_job,
        amount_total = amount,
        amount_left = amount,
        frequency = freq,
    }
    if alias then
        if alias.reaction then spec.reaction = alias.reaction end
        if alias.item_type then spec.item_type = alias.item_type end
        if alias.item_subtype then spec.item_subtype = alias.item_subtype end
        if alias.material then spec.material = alias.material end
        if alias.material_category then spec.material_category = alias.material_category end
        if alias.meal_ingredients then spec.meal_ingredients = alias.meal_ingredients end
    end
    if params.reaction then spec.reaction = params.reaction end
    if params.item_type then spec.item_type = params.item_type end
    if params.item_subtype then spec.item_subtype = params.item_subtype end
    if params.material then spec.material = params.material end
    if params.material_category then spec.material_category = params.material_category end
    if params.item_category then spec.item_category = params.item_category end
    if params.meal_ingredients then spec.meal_ingredients = params.meal_ingredients end
    if params.workshop_id then spec.workshop_id = params.workshop_id end
    if params.max_workshops then spec.max_workshops = params.max_workshops end
    if params.item_conditions then spec.item_conditions = params.item_conditions end

    -- Fail-Fast guard (Lesson #42): validate job_type AND require item_subtype for every
    -- subtype-bearing itemdef_*st (MakeHelm/MakeArmor/MakeWeapon/MakeShield/MakeTool/etc.).
    -- Passing item_subtype = -1 crashes DF C++ inside dfhack.job.getManagerOrderName (0xc0000005).
    local jt = df.job_type[spec.job]
    if jt == nil then
        util.fail('INVALID_ARG', ('Unknown job_type "%s" (use a valid df.job_type or alias like helm/breastplate/shield)'):format(tostring(spec.job)))
    end
    local resolved_it = (spec.item_type and df.item_type[spec.item_type]) or df.job_type.attrs[jt].item
    if resolved_it and resolved_it ~= df.item_type.NONE and spec.job ~= 'PrepareMeal' then
        local it_name = df.item_type[resolved_it]
        local def = it_name and df['itemdef_' .. string.lower(it_name) .. 'st'] or nil
        if def and (spec.item_subtype == nil or spec.item_subtype == '' or tonumber(spec.item_subtype) == -1) then
            local samples = {}
            for _, v in ipairs(def.get_vector()) do
                if #samples < 8 then table.insert(samples, v.id) end
            end
            util.fail('INVALID_ARG', ('Job "%s" (%s) requires --item-subtype to prevent DF crash. Examples: %s'):format(
                tostring(spec.job), tostring(it_name), table.concat(samples, ', ')))
        end
    end

    local before = #df.global.world.manager_orders.all
    workorder.create_orders({spec}, true)
    local after = #df.global.world.manager_orders.all
    if after <= before then
        util.fail('LUA_ERROR', 'Order was not added to manager_orders')
    end
    local created = df.global.world.manager_orders.all[after - 1]
    -- Exact vanilla DF rule: forts with < 20 citizens auto-validate orders of <= 10 items
    -- (identical to the native Work Orders UI). Larger forts/orders require a Manager + Office.
    if #dfhack.units.getCitizens(false, true) < 20 and created.amount_total <= 10 then
        created.status.validated = true
        if #created.item_conditions == 0 and #created.order_conditions == 0 then
            created.status.active = true
        end
    end
    return {
        order_id = created.id,
        name = util.utf8(dfhack.job.getManagerOrderName(created)),
        job_type = df.job_type[created.job_type] or tostring(created.job_type),
        amount_total = created.amount_total,
        frequency = df.workquota_frequency_type[created.frequency] or tostring(created.frequency),
        validated = created.status.validated,
    }
end

function work_detail(params)
    local utils = require('utils')
    local wds = df.global.plotinfo.labor_info.work_details
    local action = (params.action or 'list'):lower()
    if action == 'list' then
        local out = {}
        for i, wd in ipairs(wds) do
            local assigned = {}
            for _, uid in ipairs(wd.assigned_units) do
                local u = df.unit.find(uid)
                table.insert(assigned, {id = uid, name = u and util.visible_unit_name(u) or tostring(uid)})
            end
            table.insert(out, {
                index = i,
                name = util.utf8(wd.name),
                mode = wd.flags.mode,
                assigned = util.arr(assigned),
            })
        end
        return {work_details = util.arr(out)}
    end

    local target_name = util.req_str(params, 'name'):lower()
    local wd = nil
    for _, cand in ipairs(wds) do
        if util.utf8(cand.name):lower() == target_name then
            wd = cand
            break
        end
    end
    if not wd then
        local names = {}
        for _, cand in ipairs(wds) do table.insert(names, util.utf8(cand.name)) end
        util.fail('NOT_FOUND', ('Work detail "%s" not found. Available: %s'):format(params.name, table.concat(names, ', ')))
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if action == 'assign' then
        utils.insert_sorted(wd.assigned_units, u.id)
        for labor_id, allowed in ipairs(wd.allowed_labors) do
            if allowed then
                u.status.labors[labor_id] = true
            end
        end
        dfhack.units.setAutomaticProfessions(u)
        if u.uniform and u.uniform.pickup_flags then
            u.uniform.pickup_flags.update = true
        end
        if df.global.plotinfo.equipment and df.global.plotinfo.equipment.update then
            df.global.plotinfo.equipment.update.weapon = true
        end
    elseif action == 'unassign' then
        utils.erase_sorted(wd.assigned_units, u.id)
        for labor_id, allowed in ipairs(wd.allowed_labors) do
            if allowed then
                u.status.labors[labor_id] = false
            end
        end
        dfhack.units.setAutomaticProfessions(u)
        if u.uniform and u.uniform.pickup_flags then
            u.uniform.pickup_flags.update = true
        end
        if df.global.plotinfo.equipment and df.global.plotinfo.equipment.update then
            df.global.plotinfo.equipment.update.weapon = true
        end
    else
        util.fail('INVALID_ARG', 'work_detail action must be list|assign|unassign')
    end

    return {
        action = action,
        work_detail = util.utf8(wd.name),
        unit_id = u.id,
        unit_name = util.visible_unit_name(u),
        assigned_count = #wd.assigned_units,
    }
end

-- Route direct workshop tasks through DF's native manager order engine bound to workshop_id
-- so DF's C++ engine populates exact job_items for every recipe/reaction (Ockham's Razor).
function workshop_job(params)
    local wid = util.req_int(params, 'workshop_id')
    util.resolve_building(wid)
    local p = {}
    for k, v in pairs(params) do p[k] = v end
    p.amount = util.opt_int(params, 'count', 1)
    p.frequency = params['repeat'] and 'Daily' or 'OneTime'
    p.workshop_id = wid
    return order_add(p)
end

function order_import(params)
    local preset = util.req_str(params, 'preset')
    local before = #df.global.world.manager_orders.all
    local out, st = dfhack.run_command_silent('orders', 'import', preset)
    if st ~= CR_OK then
        util.fail('INVALID_ARG', ('orders import "%s" failed: %s'):format(preset, util.utf8(out or '')))
    end
    dfhack.run_command_silent('orders', 'sort')
    return {
        preset = preset,
        orders_before = before,
        orders_after = #df.global.world.manager_orders.all,
        output = util.utf8(out or ''),
    }
end

function order_cancel(params)
    local oid = util.req_int(params, 'order_id')
    local orders = df.global.world.manager_orders.all
    for i = 0, #orders - 1 do
        local o = orders[i]
        if o.id == oid then
            local name = util.utf8(dfhack.job.getManagerOrderName(o))
            orders:erase(i)
            o:delete()
            return {cancelled = true, order_id = oid, name = name}
        end
    end
    util.fail('NOT_FOUND', ('Manager order #%d not found'):format(oid))
end

local function detach_hf_position_link(histfig_id, entity_id, assignment_id)
    if histfig_id < 0 then return end
    local hf = df.historical_figure.find(histfig_id)
    if not hf then return end
    for i = #hf.entity_links - 1, 0, -1 do
        local link = hf.entity_links[i]
        if df.histfig_entity_link_positionst:is_instance(link) and
           link.entity_id == entity_id and link.assignment_id == assignment_id then
            hf.entity_links:erase(i)
            link:delete()
        end
    end
end

local BROKER_TRADE_SKILLS = {
    df.job_skill.APPRAISAL,
    df.job_skill.NEGOTIATION,
    df.job_skill.JUDGING_INTENT,
    df.job_skill.PERSUASION,
}

local function pick_best_citizen_for_role(role_code)
    local skill = ROLE_SKILL_HINTS[role_code]
    local citizens = dfhack.units.getCitizens(false, true)
    local best_u, best_key = nil, nil
    for _, u in ipairs(citizens) do
        if dfhack.units.isAdult(u) and u.hist_figure_id >= 0 then
            local existing = dfhack.units.getNoblePositions(u) or {}
            local key
            if role_code == 'BROKER' then
                -- Lexicographic selection with zero arbitrary weights:
                -- (1) avoid Mayor (prevents DF Outpost Liaison meeting deadlock) and active military squads;
                -- (2) maximize Appraiser + sum of official DF trade skills (Appraisal, Negotiation, Judging Intent, Persuasion);
                -- (3) prefer citizens with fewer existing noble roles.
                local is_mayor = 0
                for _, np in ipairs(existing) do
                    if np.position and np.position.code == 'MAYOR' then is_mayor = 1 break end
                end
                local in_squad = (u.military.squad_id >= 0) and 1 or 0
                local app = dfhack.units.getNominalSkill(u, df.job_skill.APPRAISAL, true)
                local trade_sum = 0
                for _, sk in ipairs(BROKER_TRADE_SKILLS) do
                    trade_sum = trade_sum + dfhack.units.getNominalSkill(u, sk, true)
                end
                key = {1 - is_mayor, 1 - in_squad, app, trade_sum, -#existing}
            else
                local sk_val = skill and dfhack.units.getNominalSkill(u, skill, true) or 0
                key = {sk_val, -#existing}
            end
            local better = (best_key == nil)
            if not better then
                for i = 1, #key do
                    if key[i] ~= best_key[i] then
                        better = (key[i] > best_key[i])
                        break
                    end
                end
            end
            if better then
                best_key = key
                best_u = u
            end
        end
    end
    if not best_u then
        util.fail('NOT_FOUND', 'No eligible adult citizen found for role ' .. role_code)
    end
    return best_u
end

function appoint_noble(params)
    local role = util.req_str(params, 'role'):upper()
    local ent = df.global.plotinfo.main.fortress_entity
    if not ent then
        util.fail('NO_FORT', 'Fortress entity not found')
    end

    local pos_def = nil
    for _, p in ipairs(ent.positions.own) do
        if p.code == role then
            pos_def = p
            break
        end
    end
    if not pos_def then
        local valid = {}
        for _, p in ipairs(ent.positions.own) do table.insert(valid, p.code) end
        util.fail('NOT_FOUND', ('Unknown noble role "%s". Available: %s'):format(role, table.concat(valid, ', ')))
    end

    local target_u
    if params.unit_id == nil or params.unit_id == 'best' then
        target_u = pick_best_citizen_for_role(role)
    else
        target_u = util.resolve_unit(util.req_int(params, 'unit_id'))
    end
    if target_u.hist_figure_id < 0 then
        util.fail('INVALID_ARG', ('Unit #%d has no historical figure ID'):format(target_u.id))
    end

    local assignment = nil
    for _, a in ipairs(ent.positions.assignments) do
        if a.position_id == pos_def.id then
            assignment = a
            break
        end
    end
    if not assignment then
        assignment = df.entity_position_assignment:new()
        assignment.id = ent.positions.next_assignment_id
        ent.positions.next_assignment_id = ent.positions.next_assignment_id + 1
        assignment.position_id = pos_def.id
        assignment.histfig = -1
        assignment.squad_id = -1
        ent.positions.assignments:insert('#', assignment)
    end

    if assignment.histfig >= 0 and assignment.histfig ~= target_u.hist_figure_id then
        detach_hf_position_link(assignment.histfig, ent.id, assignment.id)
    end

    assignment.histfig = target_u.hist_figure_id
    -- Register assignment in fortress_entity.assignments_by_type responsibility index
    -- (required by DF's C++ engine to recognize Manager, Bookkeeper, Broker, Chief Medical Dwarf, etc.)
    for resp_id, enabled in ipairs(pos_def.responsibilities) do
        if enabled then
            local vec = ent.assignments_by_type[resp_id]
            if vec then
                local found = false
                for _, existing in ipairs(vec) do
                    if existing.id == assignment.id then
                        found = true
                        break
                    end
                end
                if not found then
                    vec:insert('#', assignment)
                end
            end
        end
    end
    local hf = df.historical_figure.find(target_u.hist_figure_id)
    if hf then
        local already = false
        for _, link in ipairs(hf.entity_links) do
            if df.histfig_entity_link_positionst:is_instance(link) and
               link.entity_id == ent.id and link.assignment_id == assignment.id then
                already = true
                break
            end
        end
        if not already then
            local link = df.histfig_entity_link_positionst:new()
            link.entity_id = ent.id
            link.assignment_id = assignment.id
            link.start_year = dfhack.world.ReadCurrentYear()
            hf.entity_links:insert('#', link)
        end
    end

    return {
        role = role,
        assignment_id = assignment.id,
        unit_id = target_u.id,
        name = util.utf8(dfhack.units.getReadableName(target_u)),
    }
end

function pull_lever(params)
    local lid = util.req_int(params, 'lever_id')
    local b = util.resolve_building(lid)
    if not (df.building_trapst:is_instance(b) and b.trap_type == df.trap_type.Lever) then
        util.fail('INVALID_ARG', ('Building #%d is not a lever'):format(lid))
    end
    local urgent = (params.urgent == nil) and true or (not not params.urgent)
    reqscript('lever').leverPullJob(b, urgent)
    return {
        queued = true,
        lever_id = lid,
        urgent = urgent,
        pos = {x = b.centerx, y = b.centery, z = b.z},
    }
end

function link_lever(params)
    local lid = util.req_int(params, 'lever_id')
    local tid = util.req_int(params, 'target_id')
    local lever = util.resolve_building(lid)
    local target = util.resolve_building(tid)
    if not (df.building_trapst:is_instance(lever) and lever.trap_type == df.trap_type.Lever) then
        util.fail('INVALID_ARG', ('Building #%d is not a lever'):format(lid))
    end
    local lever_pos = xyz2pos(lever.centerx, lever.centery, lever.z)
    local mechs = {}
    for _, it in ipairs(df.global.world.items.other.TRAPPARTS) do
        local f = it.flags
        if not (f.in_job or f.in_building or f.in_inventory or f.forbid or f.dump or
                f.melt or f.trader or f.garbage_collect or f.construction) then
            local ipos = xyz2pos(dfhack.items.getPosition(it))
            if dfhack.maps.isValidTilePos(ipos) and dfhack.maps.canWalkBetween(lever_pos, ipos) then
                table.insert(mechs, it)
                if #mechs >= 2 then break end
            end
        end
    end
    if #mechs < 2 then
        util.fail('BLOCKED', ('link_lever requires 2 free accessible mechanisms (TRAPPARTS); found %d'):format(#mechs))
    end

    local job = df.job:new()
    job.job_type = df.job_type.LinkBuildingToTrigger
    job.pos = lever_pos
    job.flags.do_now = not not params.urgent

    local ref_lever = df.general_ref_building_holderst:new()
    ref_lever.building_id = lever.id
    job.general_refs:insert('#', ref_lever)

    local ref_target = df.general_ref_building_triggertargetst:new()
    ref_target.building_id = target.id
    job.general_refs:insert('#', ref_target)

    if not dfhack.job.attachJobItem(job, mechs[1], df.job_role_type.LinkToTrigger, -1, -1) or
       not dfhack.job.attachJobItem(job, mechs[2], df.job_role_type.LinkToTarget, -1, -1) then
        job:delete()
        util.fail('LUA_ERROR', 'Failed to attach mechanisms to LinkBuildingToTrigger job')
    end

    lever.jobs:insert('#', job)
    dfhack.job.linkIntoWorld(job, true)
    dfhack.job.checkBuildingsNow()
    return {
        queued = true,
        lever_id = lid,
        target_id = tid,
        job_id = job.id,
        mechanisms = {mechs[1].id, mechs[2].id},
    }
end

-- Fair-play native-equivalent kitchen & UI presets only (zero speed/cheat hacks).
local FAIR_PLAY_STARTER_COMMANDS = {
    {'ban-cooking', 'booze', 'tallow', 'seeds'},
    {'enable', 'buildingplan'},
    {'enable', 'suspendmanager'},
}

local FORBIDDEN_PLUGINS = {
    ['work-now'] = true, timestream = true, fastdwarf = true,
    reveal = true, ['dig-now'] = true, ['build-now'] = true,
}

function automation(params)
    local results = {}
    if params.preset then
        local preset = tostring(params.preset)
        if preset ~= 'starter' and preset ~= 'starter_spectate' then
            util.fail('INVALID_ARG', 'Unknown automation preset: ' .. preset)
        end
        for _, cmd in ipairs(FAIR_PLAY_STARTER_COMMANDS) do
            local out, st = dfhack.run_command_silent(cmd)
            table.insert(results, {
                command = table.concat(cmd, ' '),
                ok = (st == CR_OK),
                output = util.utf8(out or ''),
            })
        end
        if preset == 'starter_spectate' then
            local out, st = dfhack.run_command_silent('enable', 'spectate')
            table.insert(results, {
                command = 'enable spectate',
                ok = (st == CR_OK),
                output = util.utf8(out or ''),
            })
        end
        return {preset = preset, results = results}
    end

    local plugin = util.req_str(params, 'plugin')
    if FORBIDDEN_PLUGINS[plugin:lower()] then
        util.fail('FAIR_PLAY_VIOLATION',
            ('Plugin "%s" is forbidden under strict fair-play rules.'):format(plugin))
    end
    local enable = params.enable
    if enable == nil then
        util.fail('INVALID_ARG', 'automation requires either "preset" or ("plugin" + boolean "enable")')
    end
    local cmd = {enable and 'enable' or 'disable', plugin}
    local out, st = dfhack.run_command_silent(cmd)
    return {
        plugin = plugin,
        enable = not not enable,
        ok = (st == CR_OK),
        output = util.utf8(out or ''),
    }
end
