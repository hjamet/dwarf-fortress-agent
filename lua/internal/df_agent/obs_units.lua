-- Citizens, detailed unit dossiers, livestock, threats, and strange moods.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/obs_units cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local function top_skills(unit, max_n)
    max_n = max_n or 3
    if not unit.status.current_soul then return {} end
    local list = {}
    for _, sk in ipairs(unit.status.current_soul.skills) do
        if sk.rating > 0 then
            table.insert(list, {
                skill = df.job_skill[sk.id] or tostring(sk.id),
                rating = sk.rating,
            })
        end
    end
    table.sort(list, function(a, b) return a.rating > b.rating end)
    local out = {}
    for i = 1, math.min(#list, max_n) do
        table.insert(out, list[i])
    end
    return out
end

local function noble_codes(unit)
    local positions = dfhack.units.getNoblePositions(unit)
    if not positions then return {} end
    local out = {}
    for _, np in ipairs(positions) do
        if np.position and np.position.code then
            table.insert(out, np.position.code)
        end
    end
    return out
end

local function summarize_citizen(u)
    local pos = xyz2pos(dfhack.units.getPosition(u))
    local job_name = nil
    if u.job.current_job then
        job_name = util.utf8(dfhack.job.getName(u.job.current_job))
    end
    local c2 = u.counters2
    local needs_flags = {}
    if c2.hunger_timer > 50000 then table.insert(needs_flags, 'hungry') end
    if c2.thirst_timer > 35000 then table.insert(needs_flags, 'thirsty') end
    if c2.sleepiness_timer > 120000 then table.insert(needs_flags, 'drowsy') end

    return {
        id = u.id,
        name = util.visible_unit_name(u),
        profession = util.utf8(dfhack.units.getProfessionName(u)),
        pos = util.pos_tbl(pos),
        age = math.floor(dfhack.units.getAge(u)),
        is_adult = dfhack.units.isAdult(u),
        stress_cat = dfhack.units.getStressCategory(u),
        stress_val = u.status.current_soul and u.status.current_soul.personality.stress or 0,
        job = job_name or 'idle',
        mood = (u.mood ~= df.mood_type.None) and (df.mood_type[u.mood] or tostring(u.mood)) or nil,
        needs = needs_flags,
        injured = (u.health and u.health.flags.needs_healthcare) or false,
        squad_id = (u.military.squad_id >= 0) and u.military.squad_id or nil,
        nobles = noble_codes(u),
        top_skills = top_skills(u, 3),
    }
end

local function summarize_animal(u)
    local pos = xyz2pos(dfhack.units.getPosition(u))
    local race_raw = df.creature_raw.find(u.race)
    local race_id = race_raw and race_raw.creature_id or tostring(u.race)
    local assigned_ref = dfhack.units.getGeneralRef(u, df.general_ref_type.BUILDING_CIVZONE_ASSIGNED)
    return {
        id = u.id,
        race = race_id,
        name = util.visible_unit_name(u),
        pos = util.pos_tbl(pos),
        tame = dfhack.units.isTame(u),
        pet = dfhack.units.isPet(u),
        grazer = dfhack.units.isGrazer(u),
        egg_layer = dfhack.units.isEggLayer(u),
        milkable = dfhack.units.isMilkable(u),
        caged = u.flags1.caged,
        marked_slaughter = u.flags2.slaughter,
        pasture_zone_id = assigned_ref and assigned_ref.building_id or nil,
    }
end

function units(params)
    local group = params.group or 'citizens'
    local out = {}

    if group == 'citizens' or group == 'all' then
        local cits = dfhack.units.getCitizens(false, true)
        local list = {}
        local hist = {[0]=0,[1]=0,[2]=0,[3]=0,[4]=0,[5]=0,[6]=0}
        local adults, children, babies, working, idle = 0, 0, 0, 0, 0
        for _, u in ipairs(cits) do
            local entry = summarize_citizen(u)
            table.insert(list, entry)
            local sc = entry.stress_cat
            if hist[sc] ~= nil then hist[sc] = hist[sc] + 1 end
            if dfhack.units.isBaby(u) then
                babies = babies + 1
            elseif dfhack.units.isChild(u) then
                children = children + 1
            else
                adults = adults + 1
                if entry.job ~= 'idle' then working = working + 1 else idle = idle + 1 end
            end
        end
        out.citizens_summary = {
            total = #list,
            adults = adults,
            children = children,
            babies = babies,
            working_adults = working,
            idle_adults = idle,
            stress_histogram = hist,
        }
        out.citizens = util.arr(list)
    end

    if group == 'livestock' or group == 'all' then
        local list = {}
        local unpastured_grazers = 0
        for _, u in ipairs(df.global.world.units.active) do
            if not dfhack.units.isDead(u) and dfhack.units.isFortControlled(u) and dfhack.units.isAnimal(u) then
                local a = summarize_animal(u)
                table.insert(list, a)
                if a.grazer and (not a.pasture_zone_id) and (not a.caged) then
                    unpastured_grazers = unpastured_grazers + 1
                end
            end
        end
        out.livestock = util.arr(list)
        out.unpastured_grazers = unpastured_grazers
    end

    if group == 'visitors' or group == 'wildlife' or group == 'ghosts' or group == 'all' then
        local visitors, wildlife, ghosts = {}, {}, {}
        for _, u in ipairs(df.global.world.units.active) do
            if dfhack.units.isGhost(u) then
                table.insert(ghosts, {
                    id = u.id,
                    name = util.visible_unit_name(u),
                    pos = util.pos_tbl(xyz2pos(dfhack.units.getPosition(u))),
                })
            elseif not dfhack.units.isDead(u) and not dfhack.units.isCitizen(u) and
                   not dfhack.units.isFortControlled(u) and util.unit_visible(u) then
                local pos = xyz2pos(dfhack.units.getPosition(u))
                local race_raw = df.creature_raw.find(u.race)
                local entry = {
                    id = u.id,
                    race = race_raw and race_raw.creature_id or tostring(u.race),
                    name = util.visible_unit_name(u),
                    pos = util.pos_tbl(pos),
                    danger = dfhack.units.isDanger(u),
                    invader = dfhack.units.isInvader(u),
                    agitated = dfhack.units.isAgitated(u),
                }
                if dfhack.units.isVisitor(u) or dfhack.units.isMerchant(u) or dfhack.units.isDiplomat(u) then
                    entry.role = dfhack.units.isMerchant(u) and 'merchant'
                        or (dfhack.units.isDiplomat(u) and 'diplomat' or 'visitor')
                    table.insert(visitors, entry)
                elseif dfhack.units.isWildlife(u) or dfhack.units.isAnimal(u) then
                    table.insert(wildlife, entry)
                end
            end
        end
        if group == 'visitors' or group == 'all' then out.visitors = util.arr(visitors) end
        if group == 'wildlife' or group == 'all' then out.wildlife = util.arr(wildlife) end
        if group == 'ghosts' or group == 'all' then out.ghosts = util.arr(ghosts) end
    end

    if group == 'hostiles' or group == 'all' then
        out.threats = threats(params).threats
    end

    return out
end

function unit_detail(params)
    local unit_id = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(unit_id)
    if not dfhack.units.isCitizen(u) and not util.unit_visible(u) then
        util.fail('NOT_FOUND', ('Unit #%d is not currently visible'):format(unit_id))
    end
    local base = summarize_citizen(u)
    local ok_vn, vname = pcall(dfhack.units.getVisibleName, u)
    local name_ref = (ok_vn and vname and vname.has_name) and vname or u.name
    base.name_native = util.readable_name(name_ref, false)
    base.name_en = util.readable_name(name_ref, true)
    base.kills = dfhack.units.getKillCount(u)
    base.top_skills = top_skills(u, 10)

    local soul = u.status.current_soul
    if soul then
        local pers = soul.personality
        local unmet_needs = {}
        for _, nd in ipairs(pers.needs) do
            if nd.focus_level < 0 then
                table.insert(unmet_needs, {
                    need = df.need_type[nd.id] or tostring(nd.id),
                    focus_level = nd.focus_level,
                    need_level = nd.need_level,
                })
            end
        end
        table.sort(unmet_needs, function(a, b) return a.focus_level < b.focus_level end)
        base.unmet_needs = unmet_needs

        local dreams = {}
        for _, d in ipairs(pers.dreams) do
            local ok_g, gname = pcall(dfhack.units.getGoalName, u, d.type)
            table.insert(dreams, {
                goal = ok_g and util.utf8(gname) or tostring(d.type),
                achieved = d.flags.accomplished,
            })
        end
        base.dreams = dreams

        local emotions = {}
        local start_i = math.max(0, #pers.emotions - 10)
        for i = #pers.emotions - 1, start_i, -1 do
            local em = pers.emotions[i]
            table.insert(emotions, {
                emotion = df.emotion_type[em.type] or tostring(em.type),
                thought = df.unit_thought_type[em.thought] or tostring(em.thought),
                strength = em.strength,
                year = em.year,
            })
        end
        base.recent_emotions = emotions
    end

    local equipped = {}
    for _, inv in ipairs(u.inventory) do
        table.insert(equipped, {
            item = util.utf8(dfhack.items.getReadableDescription(inv.item)),
            mode = df.inv_item_role_type[inv.mode] or tostring(inv.mode),
        })
    end
    base.inventory = equipped
    base.wounds_count = #u.body.wounds
    return base
end

function threats(params)
    local list = {}
    for _, u in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(u) and not u.flags1.caged and
           not u.flags1.chained and dfhack.units.isDanger(u) and
           util.unit_visible(u) then
            local pos = xyz2pos(dfhack.units.getPosition(u))
            local race_raw = df.creature_raw.find(u.race)
            local caste_raw = dfhack.units.getCasteRaw(u)
            local traits = {}
            if caste_raw and caste_raw.flags then
                local cf = caste_raw.flags
                if cf.FLIER then table.insert(traits, 'FLIER') end
                if cf.TRAPAVOID then table.insert(traits, 'TRAPAVOID') end
                if cf.BUILDINGDESTROYER then table.insert(traits, 'BUILDINGDESTROYER') end
                if cf.FIREIMMUNE or cf.FIREIMMUNE_SUPER then table.insert(traits, 'FIREIMMUNE') end
                if cf.WEBIMMUNE then table.insert(traits, 'WEBIMMUNE') end
                if cf.CAN_SPEAK then table.insert(traits, 'CAN_SPEAK') end
                if cf.AMPHIBIOUS then table.insert(traits, 'AMPHIBIOUS') end
            end
            table.insert(list, {
                id = u.id,
                race = race_raw and race_raw.creature_id or tostring(u.race),
                name = util.visible_unit_name(u),
                pos = util.pos_tbl(pos),
                is_invader = dfhack.units.isInvader(u),
                is_great_danger = dfhack.units.isGreatDanger(u),
                is_undead = dfhack.units.isUndead(u),
                is_agitated = dfhack.units.isAgitated(u),
                is_forgotten_beast = dfhack.units.isForgottenBeast(u),
                is_megabeast = dfhack.units.isMegabeast(u),
                is_titan = dfhack.units.isTitan(u),
                traits = traits,
            })
        end
    end
    return {count = #list, threats = util.arr(list)}
end

function moods(params)
    local list = {}
    for _, u in ipairs(dfhack.units.getCitizens(false, true)) do
        if u.mood ~= df.mood_type.None then
            local entry = {
                unit_id = u.id,
                name = util.visible_unit_name(u),
                mood = df.mood_type[u.mood] or tostring(u.mood),
                pos = util.pos_tbl(xyz2pos(dfhack.units.getPosition(u))),
                job = nil,
                required_items = {},
            }
            local job = u.job.current_job
            -- Fair-play: only expose demanded items once the dwarf claims a workshop and starts muttering.
            if job then
                entry.job = util.utf8(dfhack.job.getName(job))
                for _, ji in ipairs(job.job_items) do
                    local mat_info = (ji.mat_type >= 0) and dfhack.matinfo.decode(ji.mat_type, ji.mat_index) or nil
                    table.insert(entry.required_items, {
                        item_type = df.item_type[ji.item_type] or tostring(ji.item_type),
                        quantity = ji.quantity,
                        material = mat_info and mat_info:toString() or nil,
                    })
                end
            end
            table.insert(list, entry)
        end
    end
    return {count = #list, moods = util.arr(list)}
end
