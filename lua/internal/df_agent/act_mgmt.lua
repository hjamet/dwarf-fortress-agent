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
    -- Minecarts, Hydraulics & Power
    minecart = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_MINECART', material_category = {'wood'}},
    metal_minecart = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_MINECART'},
    pipe_section = {job = 'MakePipeSection', material_category = {'wood'}},
    metal_pipe_section = {job = 'MakePipeSection'},
    corkscrew = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_ENORMOUSCORKSCREW', material_category = {'wood'}},
    metal_corkscrew = {job = 'MakeTrapComponent', item_subtype = 'ITEM_TRAPCOMP_ENORMOUSCORKSCREW'},
    millstone = {job = 'ConstructMillstone', material = 'INORGANIC'},
    quern = {job = 'ConstructQuern', material = 'INORGANIC'},
    -- Siege Engines & Ammo (including DF v53 Bolt Thrower)
    ballista_parts = {job = 'ConstructBallistaParts', material_category = {'wood'}},
    catapult_parts = {job = 'ConstructCatapultParts', material_category = {'wood'}},
    bolt_thrower_parts = {job = 'ConstructBoltThrowerParts', material_category = {'wood'}},
    ballista_arrow = {job = 'MakeAmmo', item_type = 'SIEGEAMMO', item_subtype = 'ITEM_SIEGEAMMO_BALLISTA', material_category = {'wood'}},
    ballista_arrowhead = {job = 'MakeBallistaArrowHead'},
    assemble_ballista_arrow = {job = 'AssembleSiegeAmmo'},
    animal_trap = {job = 'MakeAnimalTrap', material_category = {'wood'}},
    -- Glass, Chains, Rope, Beekeeping, Paper/Library, Soap & Architecture
    raw_glass = {job = 'MakeRawGlass'},
    glass_window = {job = 'MakeWindow', material = 'GLASS_GREEN'},
    chain = {job = 'MakeChain'},
    rope = {job = 'MakeChain', material_category = {'cloth'}},
    hive = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_HIVE', material = 'INORGANIC'},
    wood_hive = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_HIVE', material_category = {'wood'}},
    quire = {job = 'CustomReaction', reaction = 'MAKE_QUIRE'},
    paper_slurry = {job = 'CustomReaction', reaction = 'MAKE_SLURRY_FROM_PLANT'},
    paper_sheet = {job = 'CustomReaction', reaction = 'PRESS_PLANT_PAPER'},
    scroll_rollers = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_SCROLL_ROLLERS', material_category = {'wood'}},
    book_binding = {job = 'MakeTool', item_subtype = 'ITEM_TOOL_BOOK_BINDING', material_category = {'wood'}},
    lye = {job = 'MakeLye'},
    potash = {job = 'MakePotashFromAsh'},
    soap = {job = 'CustomReaction', reaction = 'MAKE_SOAP_FROM_TALLOW'},
    oil_soap = {job = 'CustomReaction', reaction = 'MAKE_SOAP_FROM_OIL'},
    press_honeycomb = {job = 'CustomReaction', reaction = 'PRESS_HONEYCOMB'},
    mead = {job = 'CustomReaction', reaction = 'MAKE_MEAD'},
    floodgate = {job = 'ConstructFloodgate', material = 'INORGANIC'},
    hatch = {job = 'ConstructHatchCover', material = 'INORGANIC'},
    grate = {job = 'ConstructGrate', material = 'INORGANIC'},
    bag = {job = 'ConstructBag', material_category = {'cloth'}},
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

local WORK_DETAIL_MODES = {
    everybody = df.work_detail_mode.EverybodyDoesThis,
    nobody = df.work_detail_mode.NobodyDoesThis,
    selected = df.work_detail_mode.OnlySelectedDoesThis,
}

local MILITARY_EXCLUDED_LABORS = {
    [df.unit_labor.MINE] = true,
    [df.unit_labor.CUTWOOD] = true,
    [df.unit_labor.HUNT] = true,
}

local function sync_labors_from_work_details()
    local utils = require('utils')
    local wds = df.global.plotinfo.labor_info.work_details
    local citizens = dfhack.units.getCitizens(false, true)
    local living_adults = {}
    for _, u in ipairs(citizens) do
        if not dfhack.units.isDead(u) and dfhack.units.isAdult(u) then
            living_adults[u.id] = u
        end
    end

    -- Purge dead, non-citizen, or non-adult IDs from all work details and collect coverage
    local covered = {}
    local everybody = {}
    local selected = {}
    local purged = 0
    for _, wd in ipairs(wds) do
        for i = #wd.assigned_units - 1, 0, -1 do
            local uid = wd.assigned_units[i]
            if not living_adults[uid] then
                wd.assigned_units:erase(i)
                purged = purged + 1
            end
        end
        local m = wd.flags.mode
        for lid, allowed in ipairs(wd.allowed_labors) do
            if allowed and df.unit_labor[lid] then
                covered[lid] = true
                if m == df.work_detail_mode.EverybodyDoesThis then
                    everybody[lid] = true
                elseif m == df.work_detail_mode.OnlySelectedDoesThis then
                    selected[lid] = selected[lid] or {}
                    for _, uid in ipairs(wd.assigned_units) do
                        selected[lid][uid] = true
                    end
                end
            end
        end
    end

    -- Synchronize every living adult's u.status.labors strictly from work_details
    -- (DF v53 only refreshes unit labors on UI clicks / migrations unless synced here).
    -- Respects Red Hammer (u.flags4.only_do_assigned_jobs): selected-only specialists skip
    -- hauling/uncovered chores so priority jobs start instantly while free adults haul/build.
    local all_valid_labors = {}
    local max_lid = -1
    for _, u in pairs(living_adults) do
        max_lid = #u.status.labors - 1
        break
    end
    for lid = 0, max_lid do
        local lname = df.unit_labor[lid]
        if lname and lname ~= 'NONE' and not lname:find('^UNUSED_') then
            all_valid_labors[lid] = true
        end
    end
    local equip_dirty = false
    for uid, u in pairs(living_adults) do
        local in_squad = (u.military.squad_id >= 0)
        local red_hammer = not not u.flags4.only_do_assigned_jobs
        local unit_equip_changed = false
        for lid in pairs(all_valid_labors) do
            local want
            if covered[lid] then
                want = false
                if everybody[lid] and not red_hammer then
                    want = true
                end
                if selected[lid] and selected[lid][uid] then
                    want = true
                end
            else
                -- Labors outside any Work Detail (construction, levers, cleaning, healthcare, etc.)
                want = not red_hammer
            end
            if in_squad and MILITARY_EXCLUDED_LABORS[lid] then
                want = false
            end
            if u.status.labors[lid] ~= want then
                u.status.labors[lid] = want
                if MILITARY_EXCLUDED_LABORS[lid] then
                    unit_equip_changed = true
                end
            end
        end
        dfhack.units.setAutomaticProfessions(u)
        if unit_equip_changed then
            equip_dirty = true
            if u.uniform and u.uniform.pickup_flags then
                u.uniform.pickup_flags.update = true
            end
        end
    end
    if equip_dirty and df.global.plotinfo.equipment and df.global.plotinfo.equipment.update then
        df.global.plotinfo.equipment.update.weapon = true
    end
    return {synced_adults = #citizens, purged_invalid = purged}
end

local function find_work_detail(wds, name)
    local target = name:lower()
    for i, cand in ipairs(wds) do
        if util.utf8(cand.name):lower() == target then
            return cand, i
        end
    end
    return nil, nil
end

local function resolve_labor_id(lname)
    local lid = df.unit_labor[lname:upper()]
    if lid == nil then
        util.fail('INVALID_ARG', ('Unknown unit_labor "%s"'):format(tostring(lname)))
    end
    return lid
end

local function count_built_workshops()
    local ws, furn = {}, {}
    for _, b in ipairs(df.global.world.buildings.other.WORKSHOP_ANY) do
        if b:getBuildStage() == b:getMaxBuildStage() then
            local st = df.workshop_type[b:getSubtype()] or tostring(b:getSubtype())
            ws[st] = (ws[st] or 0) + 1
        end
    end
    for _, b in ipairs(df.global.world.buildings.other.FURNACE_ANY) do
        if b:getBuildStage() == b:getMaxBuildStage() then
            local st = df.furnace_type[b:getSubtype()] or tostring(b:getSubtype())
            furn[st] = (furn[st] or 0) + 1
        end
    end
    local farms = 0
    for _, b in ipairs(df.global.world.buildings.other.FARM_PLOT) do
        if b:getBuildStage() == b:getMaxBuildStage() then
            farms = farms + 1
        end
    end
    local picks = 0
    for _, it in ipairs(df.global.world.items.other.WEAPON) do
        local f = it.flags
        if not (f.dump or f.forbid or f.trader or f.garbage_collect)
           and it.subtype and it.subtype.id == 'ITEM_WEAPON_PICK' then
            picks = picks + 1
        end
    end
    return ws, furn, farms, picks
end

local BUSY_NOBLE_ROLES = {
    MAYOR = true,
    CHIEF_MEDICAL_DWARF = true,
    MANAGER = true,
    BOOKKEEPER = true,
    BROKER = true,
}

local function specialize_work_details(params)
    local utils = require('utils')
    local min_adults = util.opt_int(params, 'min_adults', 20)
    local citizens = dfhack.units.getCitizens(false, true)
    -- Identify the main walkable fortress component (mode of living adult walkable groups)
    -- so walled-off/quarantined citizens (e.g. sealed werebeasts) never occupy specialist slots.
    local group_counts = {}
    local main_group, main_count = -1, 0
    for _, u in ipairs(citizens) do
        if not dfhack.units.isDead(u) and dfhack.units.isAdult(u) then
            local pos = xyz2pos(dfhack.units.getPosition(u))
            local wg = dfhack.maps.isValidTilePos(pos) and dfhack.maps.getWalkableGroup(pos) or 0
            if wg and wg > 0 then
                group_counts[wg] = (group_counts[wg] or 0) + 1
                if group_counts[wg] > main_count then
                    main_count = group_counts[wg]
                    main_group = wg
                end
            end
        end
    end

    local adults = {}
    local excluded_unreachable = 0
    local noble_busy = {}
    local hospital_doctors = {}
    local site = dfhack.world.getCurrentSite()
    if site then
        for _, ab in ipairs(site.buildings) do
            if df.abstract_building_hospitalst:is_instance(ab) and not ab.flags.DOES_NOT_EXIST then
                for _, occ in ipairs(ab.occupations) do
                    if occ.unit_id >= 0 then
                        hospital_doctors[occ.unit_id] = true
                    end
                end
            end
        end
    end
    for _, u in ipairs(citizens) do
        if not dfhack.units.isDead(u) and dfhack.units.isAdult(u) then
            local pos = xyz2pos(dfhack.units.getPosition(u))
            local wg = dfhack.maps.isValidTilePos(pos) and dfhack.maps.getWalkableGroup(pos) or 0
            if main_group > 0 and wg ~= main_group then
                excluded_unreachable = excluded_unreachable + 1
            else
                table.insert(adults, u)
                local nps = dfhack.units.getNoblePositions(u) or {}
                for _, np in ipairs(nps) do
                    if np.position and BUSY_NOBLE_ROLES[np.position.code] then
                        noble_busy[u.id] = np.position.code
                        if np.position.code == 'CHIEF_MEDICAL_DWARF' then
                            hospital_doctors[u.id] = true
                        end
                        break
                    end
                end
            end
        end
    end
    if #adults < min_adults then
        util.fail('BLOCKED', ('Fortress has only %d adult citizens (< min_adults=%d); keep EverybodyDoesThis until population grows.'):format(#adults, min_adults))
    end

    local ws, furn, farms, picks = count_built_workshops()
    local wds = df.global.plotinfo.labor_info.work_details

    -- All specialist guild capacities derive directly from physical infrastructure
    -- (2 rotating specialists per built workstation = 1 active + 1 eating/sleeping/socializing,
    -- miners capped to actual fortress picks, engravers scaled to adult population).
    local n_forge = ws.MetalsmithsForge or 0
    local n_smelt_wood = (furn.Smelter or 0) + (furn.WoodFurnace or 0)
    local n_carp = ws.Carpenters or 0
    local n_mason = ws.Masons or 0
    local n_craft = ws.Craftsdwarfs or 0
    local n_jewel = ws.Jewelers or 0
    local n_mech = ws.Mechanics or 0
    local n_kitchen = ws.Kitchen or 0
    local n_still = ws.Still or 0
    local n_textile = math.max(ws.Loom or 0, ws.Clothiers or 0)
    local n_leather = ws.Leatherworks or 0
    local n_bowyer = ws.Bowyers or 0
    local n_fishery = ws.Fishery or 0

    local guilds = {
        -- Custom French Specialist Guilds ranked FIRST so legendary artisans (e.g. Brewer/Carpenter)
        -- claim their primary craft before outdoor utility details (Woodcutters/Fisherdwarves).
        {
            name = "Forgerons d'Armes", icon = 5,
            labors = {'FORGE_WEAPON'}, skills = {'FORGE_WEAPON'},
            slots = (n_forge > 0) and (2 * n_forge) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Armuriers', icon = 5,
            labors = {'FORGE_ARMOR'}, skills = {'FORGE_ARMOR'},
            slots = (n_forge > 0) and (2 * n_forge) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Orfèvres de Forge', icon = 5,
            labors = {'FORGE_FURNITURE', 'METAL_CRAFT'}, skills = {'METALCRAFT', 'FORGE_FURNITURE'},
            slots = (n_forge > 0) and (2 * n_forge) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Charpentiers', icon = 1,
            labors = {'CARPENTER'}, skills = {'CARPENTRY'},
            slots = (n_carp > 0) and (2 * n_carp) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Maçons et Sculpteurs', icon = 5,
            labors = {'MASON', 'STONE_CARVER'}, skills = {'MASONRY', 'STONE_CARVING'},
            slots = (n_mason > 0) and (2 * n_mason) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Artisans de Pierre', icon = 5,
            labors = {'STONE_CRAFT'}, skills = {'STONECRAFT'},
            slots = (n_craft > 0) and (2 * n_craft) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Artisans Bois et Os', icon = 1,
            labors = {'WOOD_CRAFT', 'BONE_CARVE'}, skills = {'WOODCRAFT', 'BONECARVE'},
            slots = (n_craft > 0) and (2 * n_craft) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Tailleurs de Gemmes', icon = 6,
            labors = {'CUT_GEM'}, skills = {'CUTGEM'},
            slots = (n_jewel > 0) and (2 * n_jewel) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Sertisseurs', icon = 6,
            labors = {'ENCRUST_GEM'}, skills = {'ENCRUSTGEM'},
            slots = (n_jewel > 0) and (2 * n_jewel) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Mécaniciens', icon = 18,
            labors = {'MECHANIC'}, skills = {'MECHANICS'},
            slots = (n_mech > 0) and (2 * n_mech) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Cuisiniers', icon = 3,
            labors = {'COOK'}, skills = {'COOK'},
            slots = (n_kitchen > 0) and (2 * n_kitchen) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Brasseurs', icon = 3,
            labors = {'BREWER'}, skills = {'BREWING'},
            slots = (n_still > 0) and (2 * n_still) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Tisserands et Couturiers', icon = 7,
            labors = {'WEAVER', 'CLOTHESMAKER'}, skills = {'WEAVING', 'CLOTHESMAKING'},
            slots = (n_textile > 0) and (2 * n_textile) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Maroquiniers et Tanneurs', icon = 7,
            labors = {'LEATHER', 'TANNER'}, skills = {'LEATHERWORK', 'TANNER'},
            slots = (n_leather > 0) and (2 * n_leather) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = "Facteurs d'Arcs", icon = 1,
            labors = {'BOWYER'}, skills = {'BOWYER'},
            slots = (n_bowyer > 0) and (2 * n_bowyer) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Fondeurs et Charbonniers', icon = 0,
            labors = {'SMELT', 'BURN_WOOD'}, skills = {'SMELT', 'WOOD_BURNING'},
            slots = (n_smelt_wood > 0) and (2 * n_smelt_wood) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Préparateurs de Poissons', icon = 4,
            labors = {'CLEAN_FISH'}, skills = {'PROCESSFISH'},
            slots = (n_fishery > 0) and (2 * n_fishery) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Dresseurs', icon = 7,
            labors = {'ANIMALTRAIN'}, skills = {'ANIMALTRAIN'},
            slots = 2,
            exclude_military = true, avoid_nobles = true,
        },
        -- Built-in DF v53 Work Details (matched by built-in name, mode set to OnlySelectedDoesThis)
        {
            name = 'Engravers', builtin = true, icon = 6,
            labors = {'ENGRAVER'}, skills = {'ENGRAVE_STONE'},
            slots = math.max(2, math.floor(#adults / 40)),
            exclude_military = true, avoid_nobles = false,
        },
        {
            name = 'Miners', builtin = true, icon = 0,
            labors = {'MINE'}, skills = {'MINING'},
            slots = math.max(2, picks),
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Woodcutters', builtin = true, icon = 1,
            labors = {'CUTWOOD'}, skills = {'WOODCUTTING'},
            slots = math.max(2, n_carp + (furn.WoodFurnace or 0)),
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Fisherdwarves', builtin = true, icon = 4,
            labors = {'FISH'}, skills = {'FISH'},
            slots = (n_fishery > 0) and (2 * n_fishery) or 0,
            exclude_military = true, avoid_nobles = true,
        },
        {
            name = 'Planters', builtin = true, icon = 3,
            labors = {'PLANT'}, skills = {'PLANT'},
            slots = (farms > 0) and math.max(2, math.ceil(farms * 0.75)) or 0,
            exclude_military = true, avoid_nobles = false,
        },
    }

    local assigned_guild_count = {}
    local report = {}

    for _, g in ipairs(guilds) do
        if g.slots > 0 then
            local wd = find_work_detail(wds, g.name)
            local created = false
            if not wd then
                if g.builtin then
                    util.fail('NOT_FOUND', ('Built-in work detail "%s" not found'):format(g.name))
                end
                wd = df.work_detail:new()
                wd.name = util.df_str(g.name)
                wd.icon = g.icon or 0
                wd.flags.no_modify = false
                wd.flags.cannot_be_everybody = false
                wds:insert('#', wd)
                created = true
            end
            wd.flags.mode = df.work_detail_mode.OnlySelectedDoesThis
            if not wd.flags.no_modify then
                for i = 0, #wd.allowed_labors - 1 do
                    wd.allowed_labors[i] = false
                end
                for _, lname in ipairs(g.labors) do
                    wd.allowed_labors[resolve_labor_id(lname)] = true
                end
            end

            -- Rank eligible living adult citizens lexicographically (no arbitrary weights):
            -- (1) non-military first; (2) if avoid_nobles, non-busy-noble first;
            -- (3) avoid piling untrained peasants across guilds while still letting true masters (lv>=10) shine;
            -- (4) highest skill level in this guild; (5) fewest guilds already assigned.
            local cands = {}
            for _, u in ipairs(adults) do
                local in_sq = (u.military.squad_id >= 0)
                if not (g.exclude_military and in_sq) and not hospital_doctors[u.id] then
                    local best_lv = 0
                    for _, skn in ipairs(g.skills) do
                        local sk = df.job_skill[skn]
                        if sk then
                            local lv = dfhack.units.getNominalSkill(u, sk, false)
                            if lv > best_lv then best_lv = lv end
                        end
                    end
                    local load = assigned_guild_count[u.id] or 0
                    local busy_n = (g.avoid_nobles and noble_busy[u.id]) and 1 or 0
                    -- Strong priority to unassigned citizens unless candidate already has real mastery (lv >= 10)
                    local free_slot_ok = (load == 0 or best_lv >= 10) and 1 or 0
                    table.insert(cands, {
                        u = u,
                        lv = best_lv,
                        key = {1 - busy_n, free_slot_ok, best_lv, -load, -u.id},
                    })
                end
            end
            table.sort(cands, function(a, b)
                for i = 1, #a.key do
                    if a.key[i] ~= b.key[i] then
                        return a.key[i] > b.key[i]
                    end
                end
                return false
            end)

            wd.assigned_units:resize(0)
            local picked = {}
            for i = 1, math.min(g.slots, #cands) do
                local c = cands[i]
                utils.insert_sorted(wd.assigned_units, c.u.id)
                assigned_guild_count[c.u.id] = (assigned_guild_count[c.u.id] or 0) + 1
                table.insert(picked, {
                    id = c.u.id,
                    name = util.visible_unit_name(c.u),
                    skill = c.lv,
                })
            end

            table.insert(report, {
                name = util.utf8(wd.name),
                builtin = not not g.builtin,
                created = created,
                mode = 'OnlySelectedDoesThis',
                labors = util.arr(g.labors),
                slots = g.slots,
                assigned = util.arr(picked),
            })
        end
    end

    local unique_specialists = 0
    for _ in pairs(assigned_guild_count) do unique_specialists = unique_specialists + 1 end
    local free_haulers = #adults - unique_specialists

    -- DF v53 Red Hammer (only_do_assigned_jobs): lock pure civilian specialists out of hauling/chores
    -- ONLY when >= 50% of walkable adults remain free as dedicated haulers/builders/orderlies
    -- (zero arbitrary constants; nobles and military always stay Green Hammer).
    local enable_red_hammer = (free_haulers >= unique_specialists)
    local red_hammer_count = 0
    for _, u in ipairs(adults) do
        local is_pure_specialist = (assigned_guild_count[u.id] ~= nil)
            and (not noble_busy[u.id])
            and (u.military.squad_id < 0)
        local want_red = enable_red_hammer and is_pure_specialist
        u.flags4.only_do_assigned_jobs = want_red
        if want_red then red_hammer_count = red_hammer_count + 1 end
    end

    local sync_res = sync_labors_from_work_details()
    return {
        adults = #adults,
        excluded_unreachable_adults = excluded_unreachable,
        guilds_configured = #report,
        unique_specialists = unique_specialists,
        red_hammer_specialists = red_hammer_count,
        free_haulers_and_builders = free_haulers,
        purged_invalid_assignments = sync_res.purged_invalid,
        guilds = util.arr(report),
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
            local invalid = 0
            for _, uid in ipairs(wd.assigned_units) do
                local u = df.unit.find(uid)
                local alive = (u ~= nil) and (not dfhack.units.isDead(u))
                local adult = alive and dfhack.units.isAdult(u)
                local cit = alive and dfhack.units.isCitizen(u)
                if not (alive and adult and cit) then invalid = invalid + 1 end
                table.insert(assigned, {
                    id = uid,
                    name = u and util.visible_unit_name(u) or tostring(uid),
                    alive = alive,
                    adult = adult,
                    squad = (u and u.military.squad_id >= 0) or false,
                })
            end
            local labs = {}
            for lid, on in ipairs(wd.allowed_labors) do
                if on and df.unit_labor[lid] then
                    table.insert(labs, df.unit_labor[lid])
                end
            end
            table.insert(out, {
                index = i,
                name = util.utf8(wd.name),
                icon = wd.icon,
                mode = wd.flags.mode,
                mode_name = (df.work_detail_mode and df.work_detail_mode[wd.flags.mode]) or tostring(wd.flags.mode),
                no_modify = wd.flags.no_modify,
                labors = util.arr(labs),
                assigned_count = #assigned,
                invalid_assigned_count = invalid,
                assigned = util.arr(assigned),
            })
        end
        return {work_details = util.arr(out)}
    end

    if action == 'specialize' then
        return specialize_work_details(params)
    end

    if action == 'configure' then
        local raw_name = util.req_str(params, 'name')
        local wd = find_work_detail(wds, raw_name)
        local created = false
        if not wd then
            wd = df.work_detail:new()
            wd.name = util.df_str(raw_name)
            wd.icon = util.opt_int(params, 'icon', 0)
            wd.flags.no_modify = false
            wd.flags.cannot_be_everybody = false
            wd.flags.mode = df.work_detail_mode.OnlySelectedDoesThis
            wds:insert('#', wd)
            created = true
        end
        if params.mode ~= nil then
            local m = WORK_DETAIL_MODES[tostring(params.mode):lower()]
            if m == nil then
                util.fail('INVALID_ARG', 'mode must be everybody|nobody|selected')
            end
            if m == df.work_detail_mode.EverybodyDoesThis and wd.flags.cannot_be_everybody then
                util.fail('INVALID_ARG', ('Work detail "%s" cannot be set to EverybodyDoesThis'):format(raw_name))
            end
            wd.flags.mode = m
        end
        if params.icon ~= nil and not wd.flags.no_modify then
            wd.icon = util.req_int(params, 'icon')
        end
        if params.labors ~= nil then
            if wd.flags.no_modify then
                util.fail('INVALID_ARG', ('Built-in work detail "%s" labors cannot be modified'):format(raw_name))
            end
            if type(params.labors) ~= 'table' or #params.labors == 0 then
                util.fail('INVALID_ARG', 'labors must be a non-empty array of df.unit_labor names')
            end
            for i = 0, #wd.allowed_labors - 1 do
                wd.allowed_labors[i] = false
            end
            for _, lname in ipairs(params.labors) do
                wd.allowed_labors[resolve_labor_id(lname)] = true
            end
        end
        if params.unit_ids ~= nil then
            if type(params.unit_ids) ~= 'table' then
                util.fail('INVALID_ARG', 'unit_ids must be an array of integer unit IDs')
            end
            wd.assigned_units:resize(0)
            for _, uid_raw in ipairs(params.unit_ids) do
                local u = util.resolve_unit(math.floor(tonumber(uid_raw)))
                if dfhack.units.isDead(u) or not dfhack.units.isAdult(u) or not dfhack.units.isCitizen(u) then
                    util.fail('INVALID_ARG', ('Unit #%d is not a living adult citizen'):format(u.id))
                end
                utils.insert_sorted(wd.assigned_units, u.id)
            end
        end
        local sync_res = sync_labors_from_work_details()
        return {
            action = 'configure',
            created = created,
            work_detail = util.utf8(wd.name),
            mode = (df.work_detail_mode and df.work_detail_mode[wd.flags.mode]) or tostring(wd.flags.mode),
            assigned_count = #wd.assigned_units,
            purged_invalid = sync_res.purged_invalid,
        }
    end

    local target_name = util.req_str(params, 'name')
    local wd = find_work_detail(wds, target_name)
    if not wd then
        local names = {}
        for _, cand in ipairs(wds) do table.insert(names, util.utf8(cand.name)) end
        util.fail('NOT_FOUND', ('Work detail "%s" not found. Available: %s'):format(params.name, table.concat(names, ', ')))
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if action == 'assign' then
        if dfhack.units.isDead(u) or not dfhack.units.isAdult(u) or not dfhack.units.isCitizen(u) then
            util.fail('INVALID_ARG', ('Unit #%d (%s) is not a living adult citizen'):format(u.id, util.visible_unit_name(u)))
        end
        if u.military.squad_id >= 0 then
            for lid in pairs(MILITARY_EXCLUDED_LABORS) do
                if wd.allowed_labors[lid] then
                    util.fail('INVALID_ARG', ('Cannot assign active squad soldier #%d to %s (uniform conflict, Lesson #65)'):format(u.id, util.utf8(wd.name)))
                end
            end
        end
        utils.insert_sorted(wd.assigned_units, u.id)
    elseif action == 'unassign' then
        utils.erase_sorted(wd.assigned_units, u.id)
    else
        util.fail('INVALID_ARG', 'work_detail action must be list|assign|unassign|configure|specialize')
    end

    sync_labors_from_work_details()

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
    local is_trigger = df.building_trapst:is_instance(lever)
        and (lever.trap_type == df.trap_type.Lever or lever.trap_type == df.trap_type.PressurePlate)
    if not is_trigger then
        util.fail('INVALID_ARG', ('Building #%d is neither a Lever nor a PressurePlate'):format(lid))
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
        trigger_type = df.trap_type[lever.trap_type] or tostring(lever.trap_type),
        target_id = tid,
        job_id = job.id,
        mechanisms = {mechs[1].id, mechs[2].id},
    }
end

-- Unified native configuration for PressurePlate, SiegeEngine (BoltThrower/Ballista/Catapult),
-- Hive, and TrackStop buildings (matches vanilla DF building property sheets).
local SIEGE_ACTIONS = {
    not_in_use = df.siegeengine_action.NotInUse,
    keep_loaded = df.siegeengine_action.KeepLoaded,
    prepare_to_fire = df.siegeengine_action.PrepareToFire,
    fire_at_will = df.siegeengine_action.FireAtWill,
    practice_fire = df.siegeengine_action.PracticeFire,
}

local SIEGE_FACINGS = {
    north = df.siegeengine_orientation.North,
    northeast = df.siegeengine_orientation.Northeast,
    east = df.siegeengine_orientation.East,
    southeast = df.siegeengine_orientation.Southeast,
    south = df.siegeengine_orientation.South,
    southwest = df.siegeengine_orientation.Southwest,
    west = df.siegeengine_orientation.West,
    northwest = df.siegeengine_orientation.Northwest,
}

function building_config(params)
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)

    if df.building_trapst:is_instance(b) and b.trap_type == df.trap_type.PressurePlate then
        local pi = b.plate_info
        for _, flag_name in ipairs({'citizens', 'units', 'water', 'magma', 'track', 'resets'}) do
            if params[flag_name] ~= nil then
                pi.flags[flag_name] = not not params[flag_name]
            end
        end
        for _, num_field in ipairs({'unit_min', 'unit_max', 'water_min', 'water_max', 'magma_min', 'magma_max', 'track_min', 'track_max'}) do
            if params[num_field] ~= nil then
                pi[num_field] = util.req_int(params, num_field)
            end
        end
        return {
            building_id = b.id,
            kind = 'PressurePlate',
            flags = {
                citizens = pi.flags.citizens,
                units = pi.flags.units,
                water = pi.flags.water,
                magma = pi.flags.magma,
                track = pi.flags.track,
                resets = pi.flags.resets,
            },
            unit_min = pi.unit_min, unit_max = pi.unit_max,
            water_min = pi.water_min, water_max = pi.water_max,
            magma_min = pi.magma_min, magma_max = pi.magma_max,
            track_min = pi.track_min, track_max = pi.track_max,
        }
    end

    if df.building_trapst:is_instance(b) and b.trap_type == df.trap_type.TrackStop then
        local tsi = b.track_stop_info
        if params.friction ~= nil then
            tsi.friction = util.req_int(params, 'friction')
        end
        if params.dump_dir ~= nil then
            local d = tostring(params.dump_dir):lower()
            if d == 'none' then
                tsi.track_flags.use_dump = false
                tsi.dump_x_shift = 0
                tsi.dump_y_shift = 0
            elseif d == 'n' or d == 'north' then
                tsi.track_flags.use_dump = true; tsi.dump_x_shift = 0; tsi.dump_y_shift = -1
            elseif d == 's' or d == 'south' then
                tsi.track_flags.use_dump = true; tsi.dump_x_shift = 0; tsi.dump_y_shift = 1
            elseif d == 'e' or d == 'east' then
                tsi.track_flags.use_dump = true; tsi.dump_x_shift = 1; tsi.dump_y_shift = 0
            elseif d == 'w' or d == 'west' then
                tsi.track_flags.use_dump = true; tsi.dump_x_shift = -1; tsi.dump_y_shift = 0
            else
                util.fail('INVALID_ARG', 'dump_dir must be none|north|south|east|west')
            end
        end
        return {
            building_id = b.id,
            kind = 'TrackStop',
            friction = tsi.friction,
            use_dump = tsi.track_flags.use_dump,
            dump_x_shift = tsi.dump_x_shift,
            dump_y_shift = tsi.dump_y_shift,
        }
    end

    if df.building_siegeenginest:is_instance(b) then
        if params.siege_action ~= nil then
            local a = SIEGE_ACTIONS[tostring(params.siege_action):lower()]
            if a == nil then
                util.fail('INVALID_ARG', 'siege_action must be not_in_use|keep_loaded|prepare_to_fire|fire_at_will|practice_fire')
            end
            b.action = a
        end
        if params.facing ~= nil then
            local f = SIEGE_FACINGS[tostring(params.facing):lower()]
            if f == nil then
                util.fail('INVALID_ARG', 'facing must be north|northeast|east|southeast|south|southwest|west|northwest')
            end
            b.facing = f
            b.resting_orientation = f
        end
        return {
            building_id = b.id,
            kind = 'SiegeEngine',
            siege_type = df.siegeengine_type[b.type] or tostring(b.type),
            action = df.siegeengine_action[b.action] or tostring(b.action),
            facing = df.siegeengine_orientation[b.facing] or tostring(b.facing),
        }
    end

    if df.building_hivest:is_instance(b) then
        if params.do_install ~= nil then b.hive_flags.do_install = not not params.do_install end
        if params.do_gather ~= nil then b.hive_flags.do_gather = not not params.do_gather end
        return {
            building_id = b.id,
            kind = 'Hive',
            do_install = b.hive_flags.do_install,
            do_gather = b.hive_flags.do_gather,
        }
    end

    util.fail('INVALID_ARG', ('Building #%d (%s) is not a PressurePlate, TrackStop, SiegeEngine, or Hive'):format(
        bid, df.building_type[b:getType()] or tostring(b:getType())))
end

-- Native Animal Training (tame caged/wild animals, or train war / hunting animals).
function animal_train(params)
    local action = (params.action or 'list'):lower()
    local assigns = df.global.plotinfo.training.training_assignments
    local by_animal = {}
    for idx, ta in ipairs(assigns) do
        by_animal[ta.animal_id] = {idx = idx, ta = ta}
    end

    local function caste_flags(u)
        local cr = df.creature_raw.find(u.race)
        local ca = cr and cr.caste[u.caste] or nil
        if not ca then return false, false, false end
        return not not ca.flags.TRAINABLE_WAR,
               not not ca.flags.TRAINABLE_HUNTING,
               not not ca.flags.PET_EXOTIC
    end

    if action == 'list' then
        local out = {}
        local my_civ = df.global.plotinfo.civ_id
        for _, u in ipairs(df.global.world.units.active) do
            if not dfhack.units.isDead(u) and not dfhack.units.isCitizen(u)
               and not u.flags1.merchant and not u.flags1.diplomat and not u.flags1.active_invader then
                local owned = (u.civ_id == my_civ and u.flags1.tame)
                local caged = u.flags1.caged and (u.civ_id == -1 or u.civ_id == my_civ)
                if owned or caged then
                    local war_ok, hunt_ok, exotic = caste_flags(u)
                    local rec = by_animal[u.id]
                    if war_ok or hunt_ok or caged or rec then
                        local cr = df.creature_raw.find(u.race)
                        table.insert(out, {
                            id = u.id,
                            race = cr and cr.creature_id or tostring(u.race),
                            name = util.visible_unit_name(u),
                            tame = u.flags1.tame,
                            caged = u.flags1.caged,
                            training_level = df.animal_training_level[u.training_level] or tostring(u.training_level),
                            profession = df.profession[u.profession] or tostring(u.profession),
                            war_trainable = war_ok,
                            hunt_trainable = hunt_ok,
                            exotic = exotic,
                            assigned = rec and {
                                trainer_id = rec.ta.trainer_id,
                                any_trainer = rec.ta.flags.any_trainer,
                                train_war = rec.ta.flags.train_war,
                                train_hunt = rec.ta.flags.train_hunt,
                            } or nil,
                        })
                    end
                end
            end
        end
        return {count = #out, animals = util.arr(out)}
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if dfhack.units.isDead(u) then
        util.fail('INVALID_ARG', ('Unit #%d is dead'):format(uid))
    end
    local existing = by_animal[uid]

    if action == 'clear' then
        if not existing then
            return {action = 'clear', unit_id = uid, removed = false}
        end
        local ta = existing.ta
        assigns:erase(existing.idx)
        ta:delete()
        return {action = 'clear', unit_id = uid, removed = true}
    end

    if action ~= 'tame' and action ~= 'war' and action ~= 'hunting' then
        util.fail('INVALID_ARG', 'animal_train action must be list|tame|war|hunting|clear')
    end

    local war_ok, hunt_ok = caste_flags(u)
    if action == 'war' and not war_ok then
        util.fail('BLOCKED', ('Unit #%d (%s) is not war-trainable (no TRAINABLE_WAR caste flag)'):format(uid, util.visible_unit_name(u)))
    end
    if action == 'hunting' and not hunt_ok then
        util.fail('BLOCKED', ('Unit #%d (%s) is not hunting-trainable (no TRAINABLE_HUNTING caste flag)'):format(uid, util.visible_unit_name(u)))
    end
    if (action == 'war' or action == 'hunting') and not u.flags1.tame then
        util.fail('BLOCKED', ('Unit #%d must be tame before %s training'):format(uid, action))
    end
    if action == 'tame' and u.civ_id >= 0 and u.civ_id ~= df.global.plotinfo.civ_id then
        util.fail('BLOCKED', ('Unit #%d belongs to foreign civilization #%d and cannot be tamed in vanilla DF'):format(uid, u.civ_id))
    end

    local trainer_id = params.trainer_id and util.req_int(params, 'trainer_id') or -1
    if trainer_id >= 0 then
        util.resolve_unit(trainer_id)
    end

    local ta = existing and existing.ta or nil
    if not ta then
        ta = df.training_assignment:new()
        ta.animal_id = uid
        assigns:insert('#', ta)
    end
    ta.trainer_id = trainer_id
    ta.flags.any_trainer = (trainer_id < 0)
    ta.flags.any_unassigned_trainer = false
    ta.flags.train_war = (action == 'war')
    ta.flags.train_hunt = (action == 'hunting')

    return {
        action = action,
        unit_id = uid,
        name = util.visible_unit_name(u),
        trainer_id = ta.trainer_id,
        any_trainer = ta.flags.any_trainer,
        train_war = ta.flags.train_war,
        train_hunt = ta.flags.train_hunt,
    }
end

-- Native Minecart Hauling Routes (create/list/add_stop/link_stockpile/assign_vehicle/delete).
function minecart_route(params)
    local utils = require('utils')
    local action = (params.action or 'list'):lower()
    local hauling = df.global.plotinfo.hauling

    local function find_route(rid)
        for i, r in ipairs(hauling.routes) do
            if r.id == rid then return r, i end
        end
        return nil, nil
    end

    if action == 'list' then
        local routes = {}
        for _, r in ipairs(hauling.routes) do
            local stops = {}
            for _, st in ipairs(r.stops) do
                local links = {}
                for _, lk in ipairs(st.stockpiles) do
                    table.insert(links, {
                        building_id = lk.building_id,
                        take = lk.mode.take,
                        give = lk.mode.give,
                    })
                end
                table.insert(stops, {
                    id = st.id,
                    name = util.utf8(st.name),
                    pos = util.pos_tbl(st.pos),
                    stockpiles = util.arr(links),
                })
            end
            local vids = {}
            for _, vid in ipairs(r.vehicle_ids) do table.insert(vids, vid) end
            table.insert(routes, {
                id = r.id,
                name = util.utf8(r.name),
                vehicle_ids = util.arr(vids),
                stops = util.arr(stops),
            })
        end
        local free_vehicles = {}
        for _, v in ipairs(df.global.world.vehicles.active) do
            if v and v.route_id == -1 then
                table.insert(free_vehicles, {vehicle_id = v.id, item_id = v.item_id})
            end
        end
        return {
            routes = util.arr(routes),
            free_vehicles = util.arr(free_vehicles),
        }
    end

    if action == 'create' then
        local name = util.req_str(params, 'name')
        local r = df.hauling_route:new()
        r.id = hauling.next_id
        hauling.next_id = hauling.next_id + 1
        r.name = util.df_str(name)
        hauling.routes:insert('#', r)
        return {action = 'create', route_id = r.id, name = name}
    end

    local rid = util.req_int(params, 'route_id')
    local route, ridx = find_route(rid)
    if not route then
        util.fail('NOT_FOUND', ('Hauling route #%d not found'):format(rid))
    end

    if action == 'add_stop' then
        local pos = util.req_pos(params)
        local sname = params.name or ('Arrêt ' .. tostring(#route.stops + 1))
        local next_sid = 1
        for _, st in ipairs(route.stops) do
            if st.id >= next_sid then next_sid = st.id + 1 end
        end
        local st = df.hauling_stop:new()
        st.id = next_sid
        st.name = util.df_str(sname)
        st.pos = pos
        st.cart_id = -1
        route.stops:insert('#', st)
        return {
            action = 'add_stop',
            route_id = route.id,
            stop_id = st.id,
            name = sname,
            pos = util.pos_tbl(pos),
        }
    elseif action == 'link_stockpile' then
        local stop_id = util.req_int(params, 'stop_id')
        local sp_id = util.req_int(params, 'stockpile_id')
        local mode = (params.mode or 'take'):lower()
        if mode ~= 'take' and mode ~= 'give' then
            util.fail('INVALID_ARG', 'link_stockpile mode must be take|give')
        end
        local sp = util.resolve_building(sp_id)
        if not df.building_stockpilest:is_instance(sp) then
            util.fail('INVALID_ARG', ('Building #%d is not a stockpile'):format(sp_id))
        end
        local target_stop = nil
        for _, st in ipairs(route.stops) do
            if st.id == stop_id then target_stop = st break end
        end
        if not target_stop then
            util.fail('NOT_FOUND', ('Stop #%d not found on route #%d'):format(stop_id, route.id))
        end
        local lk = df.route_stockpile_link:new()
        lk.building_id = sp.id
        lk.mode.take = (mode == 'take')
        lk.mode.give = (mode == 'give')
        target_stop.stockpiles:insert('#', lk)
        return {
            action = 'link_stockpile',
            route_id = route.id,
            stop_id = stop_id,
            stockpile_id = sp.id,
            mode = mode,
        }
    elseif action == 'assign_vehicle' then
        if #route.stops == 0 then
            util.fail('BLOCKED', ('Route #%d has no stops defined; add at least one stop first'):format(route.id))
        end
        local chosen = nil
        if params.vehicle_id ~= nil then
            local vid = util.req_int(params, 'vehicle_id')
            chosen = utils.binsearch(df.global.world.vehicles.active, vid, 'id')
            if not chosen then
                util.fail('NOT_FOUND', ('Active vehicle #%d not found'):format(vid))
            end
        else
            for _, v in ipairs(df.global.world.vehicles.active) do
                if v and v.route_id == -1 then chosen = v break end
            end
            if not chosen then
                util.fail('BLOCKED', 'No unassigned minecart available; craft a minecart first (order-add minecart)')
            end
        end
        for _, old_vid in ipairs(route.vehicle_ids) do
            local ov = utils.binsearch(df.global.world.vehicles.all, old_vid, 'id')
            if ov then ov.route_id = -1 end
        end
        route.vehicle_ids:resize(0)
        route.vehicle_stops:resize(0)
        route.vehicle_ids:insert('#', chosen.id)
        route.vehicle_stops:insert('#', 0)
        chosen.route_id = route.id
        return {
            action = 'assign_vehicle',
            route_id = route.id,
            vehicle_id = chosen.id,
            item_id = chosen.item_id,
        }
    elseif action == 'delete' then
        for _, vid in ipairs(route.vehicle_ids) do
            local v = utils.binsearch(df.global.world.vehicles.all, vid, 'id')
            if v then v.route_id = -1 end
        end
        hauling.routes:erase(ridx)
        route:delete()
        return {action = 'delete', route_id = rid, deleted = true}
    else
        util.fail('INVALID_ARG', 'minecart_route action must be list|create|add_stop|link_stockpile|assign_vehicle|delete')
    end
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
