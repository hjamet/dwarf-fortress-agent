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
        mood = (u.mood ~= df.mood_type.None and u.mood ~= df.mood_type.Baby) and (df.mood_type[u.mood] or tostring(u.mood)) or nil,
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

local PREF_TYPE_NAMES = {
    [0] = 'like_material',
    [1] = 'like_creature',
    [2] = 'like_food',
    [3] = 'hate_creature',
    [4] = 'like_item',
    [5] = 'like_plant',
    [6] = 'like_tree',
    [7] = 'like_color',
    [8] = 'like_shape',
    [9] = 'like_poetic_form',
    [10] = 'like_musical_form',
    [11] = 'like_dance_form',
}

local function decode_preference(pr)
    if pr.flags and not pr.flags.visible then return nil end
    local ptype = PREF_TYPE_NAMES[pr.type] or ('pref_' .. tostring(pr.type))
    local label = nil
    if pr.type == 0 or pr.type == 2 then
        local mi = dfhack.matinfo.decode(pr.mattype, pr.matindex)
        if mi then label = mi:toString() end
        if pr.type == 2 and pr.item_type >= 0 then
            local itn = df.item_type[pr.item_type]
            if itn and label then label = label .. ' (' .. itn:lower() .. ')' elseif itn then label = itn:lower() end
        end
    elseif pr.type == 1 or pr.type == 3 then
        local cr = df.creature_raw.find(pr.creature_id)
        if cr then label = util.utf8(cr.name[1] ~= '' and cr.name[1] or cr.creature_id) end
    elseif pr.type == 4 then
        local itn = df.item_type[pr.item_type]
        if itn then label = itn:lower() end
    elseif pr.type == 5 or pr.type == 6 then
        local pl = df.plant_raw.find(pr.plant_id)
        if pl then label = util.utf8(pl.name_plural ~= '' and pl.name_plural or pl.id) end
    elseif pr.type == 7 then
        local col = df.descriptor_color.find(pr.color_id)
        if col then label = util.utf8(col.name) end
    elseif pr.type == 8 then
        local shp = df.descriptor_shape.find(pr.shape_id)
        if shp then label = util.utf8(shp.name) end
    elseif pr.type == 9 then
        local fm = df.poetic_form.find(pr.poetic_form_id)
        if fm then label = util.readable_name(fm.name, false) end
    elseif pr.type == 10 then
        local fm = df.musical_form.find(pr.musical_form_id)
        if fm then label = util.readable_name(fm.name, false) end
    elseif pr.type == 11 then
        local fm = df.dance_form.find(pr.dance_form_id)
        if fm then label = util.readable_name(fm.name, false) end
    end
    if not label or #label == 0 then return nil end
    return {type = ptype, value = label}
end

local function extract_salient_traits(pers)
    local out = {}
    for k, v in pairs(pers.traits) do
        if type(v) == 'number' and (v >= 75 or v <= 25) then
            table.insert(out, {trait = tostring(k), score = v, delta = math.abs(v - 50)})
        end
    end
    table.sort(out, function(a, b) return a.delta > b.delta end)
    local trimmed = {}
    for i = 1, math.min(#out, 8) do
        table.insert(trimmed, {trait = out[i].trait, score = out[i].score})
    end
    return trimmed
end

local function extract_salient_values(pers)
    local out = {}
    for _, vl in ipairs(pers.values) do
        if vl.strength >= 20 or vl.strength <= -20 then
            table.insert(out, {
                value = df.value_type[vl.type] or tostring(vl.type),
                strength = vl.strength,
            })
        end
    end
    table.sort(out, function(a, b) return math.abs(a.strength) > math.abs(b.strength) end)
    local trimmed = {}
    for i = 1, math.min(#out, 8) do
        table.insert(trimmed, out[i])
    end
    return trimmed
end

local function extract_memories(pers)
    local core_list, long_list = {}, {}
    if not pers or not pers.memories then
        return core_list, long_list
    end
    for _, cm in ipairs(pers.memories.core_memories) do
        local m = cm.memory
        local entry = {
            emotion = m and (df.emotion_type[m.type] or tostring(m.type)) or nil,
            thought = m and (df.unit_thought_type[m.thought] or tostring(m.thought)) or nil,
            year = m and m.year or nil,
            strength = m and m.strength or nil,
        }
        if cm.changed_facet ~= -1 then
            entry.changed_facet = df.personality_facet_type[cm.changed_facet] or tostring(cm.changed_facet)
            entry.facet_old = cm.facet_old
            entry.facet_new = cm.facet_new
        end
        if cm.changed_value ~= -1 then
            entry.changed_value = df.value_type[cm.changed_value] or tostring(cm.changed_value)
            entry.value_old = cm.value_old
            entry.value_new = cm.value_new
        end
        table.insert(core_list, entry)
    end

    for i = #pers.memories.longterm - 1, math.max(0, #pers.memories.longterm - 6), -1 do
        local m = pers.memories.longterm[i]
        table.insert(long_list, {
            emotion = df.emotion_type[m.type] or tostring(m.type),
            thought = df.unit_thought_type[m.thought] or tostring(m.thought),
            year = m.year,
            strength = m.strength,
        })
    end
    return core_list, long_list
end

local function build_citizen_hf_map()
    local by_hf = {}
    local cits = dfhack.units.getCitizens(false, true)
    for _, c in ipairs(cits) do
        if c.hist_figure_id >= 0 then
            by_hf[c.hist_figure_id] = {
                unit = c,
                unit_id = c.id,
                name = util.visible_unit_name(c),
                disguised = util.is_disguised_unit(c),
            }
        end
    end
    return cits, by_hf
end

local function safe_hf_display_name(hf_id, citizen_by_hf)
    local cm = citizen_by_hf[hf_id]
    if cm then return cm.name end
    local thf = df.historical_figure.find(hf_id)
    if not thf then return ('#%d'):format(hf_id) end
    if thf.unit_id >= 0 then
        local tu = df.unit.find(thf.unit_id)
        if tu then return util.visible_unit_name(tu) end
    end
    return util.readable_name(thf.name, false)
end

local function compute_peer_reputation_map(cits, citizen_by_hf)
    -- Aggregates living citizens' visible feelings (love/respect/trust/loyalty/fear)
    -- toward each citizen. Strictly ignores disguised units' hidden links and never reads intrigues.
    local incoming = {}
    for _, c in ipairs(cits) do
        if c.hist_figure_id >= 0 and not util.is_disguised_unit(c) then
            local hf = df.historical_figure.find(c.hist_figure_id)
            local hv = hf and hf.info and hf.info.relationships and hf.info.relationships.hf_visual
            if hv then
                local observer_name = util.visible_unit_name(c)
                for _, r in ipairs(hv) do
                    local target = citizen_by_hf[r.histfig_id]
                    if target and r.histfig_id ~= c.hist_figure_id then
                        local rec = incoming[r.histfig_id]
                        if not rec then
                            rec = {
                                known_by = 0,
                                total_meets = 0,
                                sum_love = 0,
                                sum_respect = 0,
                                sum_trust = 0,
                                sum_loyalty = 0,
                                sum_fear = 0,
                                peers = {},
                            }
                            incoming[r.histfig_id] = rec
                        end
                        rec.known_by = rec.known_by + 1
                        rec.total_meets = rec.total_meets + (r.meet_count or 0)
                        local love = r.core.love or 0
                        local respect = r.core.respect or 0
                        local trust = r.core.trust or 0
                        local loyalty = r.core.loyalty or 0
                        local fear = r.core.fear or 0
                        rec.sum_love = rec.sum_love + love
                        rec.sum_respect = rec.sum_respect + respect
                        rec.sum_trust = rec.sum_trust + trust
                        rec.sum_loyalty = rec.sum_loyalty + loyalty
                        rec.sum_fear = rec.sum_fear + fear
                        local affinity = love + respect + trust + loyalty
                        table.insert(rec.peers, {
                            unit_id = c.id,
                            name = observer_name,
                            meets = r.meet_count or 0,
                            love = love,
                            respect = respect,
                            trust = trust,
                            loyalty = loyalty,
                            fear = fear,
                            affinity = affinity,
                        })
                    end
                end
            end
        end
    end

    local summarized = {}
    for hfid, rec in pairs(incoming) do
        local n = math.max(1, rec.known_by)
        table.sort(rec.peers, function(a, b)
            if a.affinity ~= b.affinity then return a.affinity > b.affinity end
            return a.meets > b.meets
        end)
        local top_peers = {}
        for i = 1, math.min(#rec.peers, 4) do
            local p = rec.peers[i]
            table.insert(top_peers, {
                unit_id = p.unit_id,
                name = p.name,
                meets = p.meets,
                love = p.love,
                respect = p.respect,
                trust = p.trust,
                loyalty = p.loyalty,
            })
        end
        summarized[hfid] = {
            known_by = rec.known_by,
            total_meets = rec.total_meets,
            avg_love = math.floor((rec.sum_love / n) * 10 + 0.5) / 10,
            avg_respect = math.floor((rec.sum_respect / n) * 10 + 0.5) / 10,
            avg_trust = math.floor((rec.sum_trust / n) * 10 + 0.5) / 10,
            avg_loyalty = math.floor((rec.sum_loyalty / n) * 10 + 0.5) / 10,
            avg_fear = math.floor((rec.sum_fear / n) * 10 + 0.5) / 10,
            warmth_score = math.floor(((rec.sum_love + rec.sum_respect + rec.sum_trust + rec.sum_loyalty) / n) * 10 + 0.5) / 10,
            closest_peers = util.arr(top_peers),
        }
    end
    return summarized
end

local HF_LINK_KIND_MAP = {
    histfig_hf_link_spousest = 'spouse',
    histfig_hf_link_loverst = 'lover',
    histfig_hf_link_motherst = 'mother',
    histfig_hf_link_fatherst = 'father',
    histfig_hf_link_childst = 'child',
    histfig_hf_link_friendst = 'friend',
    histfig_hf_link_companionst = 'companion',
    histfig_hf_link_apprenticest = 'apprentice',
    histfig_hf_link_masterst = 'master',
    histfig_hf_link_former_apprenticest = 'former_apprentice',
    histfig_hf_link_former_masterst = 'former_master',
    histfig_hf_link_enemyst = 'enemy',
}

local function extract_hf_social_and_deities(u, citizen_by_hf)
    local deities, relations = {}, {}
    -- Strict fair-play: never inspect real histfig links if the unit holds a disguised identity
    if util.is_disguised_unit(u) or u.hist_figure_id < 0 then
        return deities, relations
    end
    local hf = df.historical_figure.find(u.hist_figure_id)
    if not hf then return deities, relations end
    for _, lk in ipairs(hf.histfig_links) do
        local tstr = tostring(lk._type):match('([%w_]+)>?$') or tostring(lk._type)
        if tstr == 'histfig_hf_link_deityst' then
            local dhf = df.historical_figure.find(lk.target_hf)
            if dhf then
                local spheres = {}
                if dhf.info and dhf.info.metaphysical then
                    for _, sp in ipairs(dhf.info.metaphysical.spheres) do
                        table.insert(spheres, df.sphere_type[sp] or tostring(sp))
                    end
                end
                table.insert(deities, {
                    name = util.readable_name(dhf.name, false),
                    spheres = util.arr(spheres),
                    devotion = lk.link_strength,
                })
            end
        elseif HF_LINK_KIND_MAP[tstr] then
            local target_cit = citizen_by_hf[lk.target_hf]
            table.insert(relations, {
                kind = HF_LINK_KIND_MAP[tstr],
                target_hf = lk.target_hf,
                target_unit_id = target_cit and target_cit.unit_id or nil,
                target_name = safe_hf_display_name(lk.target_hf, citizen_by_hf),
                in_fort = target_cit ~= nil,
                strength = lk.link_strength,
            })
        end
    end
    table.sort(deities, function(a, b) return a.devotion > b.devotion end)
    table.sort(relations, function(a, b)
        if a.in_fort ~= b.in_fort then return a.in_fort end
        return a.strength > b.strength
    end)
    return deities, relations
end

local function extract_unit_pets(unit_id)
    local pets = {}
    for _, a in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(a) and dfhack.units.isAnimal(a) and a.relationship_ids.PetOwner == unit_id then
            local rr = df.creature_raw.find(a.race)
            table.insert(pets, {
                id = a.id,
                race = rr and rr.creature_id or tostring(a.race),
                name = util.visible_unit_name(a),
            })
        end
    end
    return pets
end

function unit_detail(params)
    local unit_id = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(unit_id)
    if not dfhack.units.isCitizen(u) and not util.unit_visible(u) then
        util.fail('NOT_FOUND', ('Unit #%d is not currently visible'):format(unit_id))
    end
    local cits, citizen_by_hf = build_citizen_hf_map()
    local rep_map = compute_peer_reputation_map(cits, citizen_by_hf)

    local base = summarize_citizen(u)
    local ok_vn, vname = pcall(dfhack.units.getVisibleName, u)
    local name_ref = (ok_vn and vname and vname.has_name) and vname or u.name
    base.name_native = util.readable_name(name_ref, false)
    base.nickname = util.utf8(name_ref.nickname or '')
    base.kills = dfhack.units.getKillCount(u)
    base.top_skills = top_skills(u, 10)

    local soul = u.status.current_soul
    if soul then
        local pers = soul.personality
        base.salient_traits = util.arr(extract_salient_traits(pers))
        base.salient_values = util.arr(extract_salient_values(pers))

        local prefs = {}
        for _, pr in ipairs(soul.preferences) do
            local dec = decode_preference(pr)
            if dec then table.insert(prefs, dec) end
        end
        base.preferences = util.arr(prefs)

        local core_mems, long_mems = extract_memories(pers)
        base.core_memories = util.arr(core_mems)
        base.longterm_memories = util.arr(long_mems)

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
        base.unmet_needs = util.arr(unmet_needs)

        local dreams = {}
        for _, d in ipairs(pers.dreams) do
            local ok_g, gname = pcall(dfhack.units.getGoalName, u, d.type)
            table.insert(dreams, {
                goal = ok_g and util.utf8(gname) or tostring(d.type),
                achieved = d.flags.accomplished,
            })
        end
        base.dreams = util.arr(dreams)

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
        base.recent_emotions = util.arr(emotions)
    end

    local deities, relations = extract_hf_social_and_deities(u, citizen_by_hf)
    base.deities = util.arr(deities)
    base.relationships = util.arr(relations)
    base.pets = util.arr(extract_unit_pets(u.id))
    if not util.is_disguised_unit(u) and u.hist_figure_id >= 0 then
        base.peer_reputation = rep_map[u.hist_figure_id] or nil
    end

    local equipped = {}
    for _, inv in ipairs(u.inventory) do
        table.insert(equipped, {
            item = util.utf8(dfhack.items.getReadableDescription(inv.item)),
            mode = df.inv_item_role_type[inv.mode] or tostring(inv.mode),
        })
    end
    base.inventory = util.arr(equipped)
    base.wounds_count = #u.body.wounds
    return base
end

function lore(params)
    -- Compact, 100% fair-play storytelling dossier of the entire fortress for selective curation:
    -- local pantheon, romances/families/friendships/rivalries/pets, peer reputation stars,
    -- spotlight citizen profiles, artifacts, statues, slabs, engravings, and naming audit.
    local top_n = util.opt_int(params, 'top', 8)
    local cits, citizen_by_hf = build_citizen_hf_map()
    local rep_map = compute_peer_reputation_map(cits, citizen_by_hf)
    local site = dfhack.world.getCurrentSite()
    local fort_ent = df.global.plotinfo.main.fortress_entity

    -- 1. Pantheon & Social Bonds across living citizens
    local deity_acc = {}
    local couples, families, rivalries, friendships, pet_bonds = {}, {}, {}, {}, {}
    local seen_pair = {}
    local spotlight_candidates = {}

    for _, u in ipairs(cits) do
        local uname = util.visible_unit_name(u)
        local deities, relations = extract_hf_social_and_deities(u, citizen_by_hf)
        local pets = extract_unit_pets(u.id)
        for _, pt in ipairs(pets) do
            table.insert(pet_bonds, {owner_id = u.id, owner = uname, pet_race = pt.race, pet_name = pt.name})
        end

        for _, d in ipairs(deities) do
            local acc = deity_acc[d.name]
            if not acc then
                acc = {name = d.name, spheres = d.spheres, worshippers = 0, total_devotion = 0, devotees = {}}
                deity_acc[d.name] = acc
            end
            acc.worshippers = acc.worshippers + 1
            acc.total_devotion = acc.total_devotion + d.devotion
            if #acc.devotees < 4 then table.insert(acc.devotees, uname) end
        end

        local in_fort_bonds = 0
        for _, rel in ipairs(relations) do
            if rel.in_fort and u.hist_figure_id >= 0 then
                in_fort_bonds = in_fort_bonds + 1
                local a_id = math.min(u.hist_figure_id, rel.target_hf)
                local b_id = math.max(u.hist_figure_id, rel.target_hf)
                local pkey = rel.kind .. ':' .. tostring(a_id) .. ':' .. tostring(b_id)
                if not seen_pair[pkey] then
                    seen_pair[pkey] = true
                    local rec = {
                        kind = rel.kind,
                        a_id = u.id,
                        a = uname,
                        b_id = rel.target_unit_id,
                        b = rel.target_name,
                        strength = rel.strength,
                    }
                    if rel.kind == 'lover' or rel.kind == 'spouse' then
                        table.insert(couples, rec)
                    elseif rel.kind == 'mother' or rel.kind == 'father' or rel.kind == 'child' then
                        table.insert(families, rec)
                    elseif rel.kind == 'enemy' then
                        table.insert(rivalries, rec)
                    elseif rel.kind == 'friend' or rel.kind == 'companion' then
                        table.insert(friendships, rec)
                    end
                end
            end
        end

        -- Narrative salience score for selective spotlighting
        local soul = u.status.current_soul
        local pers = soul and soul.personality or nil
        local nobles = noble_codes(u)
        local kills = dfhack.units.getKillCount(u)
        local core_mems, _ = pers and extract_memories(pers) or {}, {}
        local traits = pers and extract_salient_traits(pers) or {}
        local vals = pers and extract_salient_values(pers) or {}
        local rep = (not util.is_disguised_unit(u) and u.hist_figure_id >= 0) and rep_map[u.hist_figure_id] or nil
        local skills = top_skills(u, 3)
        local top_rating = (#skills > 0) and skills[1].rating or 0

        local salience = (#nobles * 25) + (kills * 15) + (#core_mems * 8) + (in_fort_bonds * 12) +
                         (#pets * 6) + top_rating + (rep and math.floor(rep.warmth_score / 4) or 0) +
                         ((u.military.squad_id >= 0) and 8 or 0) + ((u.mood ~= df.mood_type.None and u.mood ~= df.mood_type.Baby) and 40 or 0)

        local prefs = {}
        if soul then
            for _, pr in ipairs(soul.preferences) do
                local dec = decode_preference(pr)
                if dec then
                    table.insert(prefs, dec)
                    if #prefs >= 4 then break end
                end
            end
        end

        local changed_core = {}
        for _, cm in ipairs(core_mems) do
            if cm.changed_facet or cm.changed_value then
                table.insert(changed_core, cm)
            end
        end

        table.insert(spotlight_candidates, {
            salience = salience,
            id = u.id,
            name = uname,
            profession = util.utf8(dfhack.units.getProfessionName(u)),
            age = math.floor(dfhack.units.getAge(u)),
            stress_cat = dfhack.units.getStressCategory(u),
            nobles = util.arr(nobles),
            kills = kills,
            top_skills = util.arr(skills),
            salient_traits = util.arr({traits[1], traits[2], traits[3], traits[4]}),
            salient_values = util.arr({vals[1], vals[2], vals[3]}),
            preferences = util.arr(prefs),
            deity = (#deities > 0) and deities[1].name or nil,
            in_fort_relations = util.arr(relations),
            pets = util.arr(pets),
            peer_reputation = rep,
            life_changing_memories = util.arr({changed_core[1], changed_core[2]}),
        })
    end

    local pantheon = {}
    for _, acc in pairs(deity_acc) do
        acc.devotees = util.arr(acc.devotees)
        table.insert(pantheon, acc)
    end
    table.sort(pantheon, function(a, b)
        if a.worshippers ~= b.worshippers then return a.worshippers > b.worshippers end
        return a.total_devotion > b.total_devotion
    end)

    -- Peer reputation leaderboard
    local peer_stars = {}
    for _, c in ipairs(spotlight_candidates) do
        if c.peer_reputation and c.peer_reputation.known_by >= 3 then
            table.insert(peer_stars, {
                id = c.id,
                name = c.name,
                profession = c.profession,
                known_by = c.peer_reputation.known_by,
                total_meets = c.peer_reputation.total_meets,
                avg_love = c.peer_reputation.avg_love,
                avg_respect = c.peer_reputation.avg_respect,
                avg_trust = c.peer_reputation.avg_trust,
                warmth_score = c.peer_reputation.warmth_score,
            })
        end
    end
    table.sort(peer_stars, function(a, b) return a.warmth_score > b.warmth_score end)
    local top_peer_stars = {}
    for i = 1, math.min(#peer_stars, 6) do table.insert(top_peer_stars, peer_stars[i]) end

    table.sort(spotlight_candidates, function(a, b) return a.salience > b.salience end)
    local spotlights = {}
    for i = 1, math.min(#spotlight_candidates, top_n) do
        local sc = spotlight_candidates[i]
        -- Compact nil-clean arrays for traits/values/memories
        local clean_traits, clean_vals, clean_mems, clean_rels = {}, {}, {}, {}
        for _, t in ipairs(sc.salient_traits) do if t then table.insert(clean_traits, t) end end
        for _, v in ipairs(sc.salient_values) do if v then table.insert(clean_vals, v) end end
        for _, m in ipairs(sc.life_changing_memories) do if m then table.insert(clean_mems, m) end end
        for _, r in ipairs(sc.in_fort_relations) do if r.in_fort then table.insert(clean_rels, r) end end
        sc.salient_traits = util.arr(clean_traits)
        sc.salient_values = util.arr(clean_vals)
        sc.life_changing_memories = util.arr(clean_mems)
        sc.in_fort_relations = util.arr(clean_rels)
        table.insert(spotlights, sc)
    end

    -- 2. Artworks: Artifacts, Statues, Slabs, Engravings
    local artifacts = {}
    for _, it in ipairs(df.global.world.items.other.ANY_ARTIFACT) do
        if not it.flags.garbage_collect then
            local ref = dfhack.items.getGeneralRef(it, df.general_ref_type.IS_ARTIFACT)
            local arec = ref and df.artifact_record.find(ref.artifact_id)
            local maker_name = nil
            if it.maker and it.maker >= 0 then
                local mu = df.unit.find(it.maker)
                maker_name = mu and util.visible_unit_name(mu) or nil
            end
            table.insert(artifacts, {
                item_id = it.id,
                name_native = arec and util.readable_name(arec.name, false) or '',
                description = util.utf8(dfhack.items.getReadableDescription(it)),
                maker_unit_id = (it.maker and it.maker >= 0) and it.maker or nil,
                maker_name = maker_name,
            })
        end
    end

    local statues = {}
    for _, b in ipairs(df.global.world.buildings.other.STATUE) do
        local it = (#b.contained_items > 0) and b.contained_items[0].item or nil
        table.insert(statues, {
            building_id = b.id,
            pos = {x = b.x1, y = b.y1, z = b.z},
            description = it and util.utf8(dfhack.items.getReadableDescription(it)) or '',
        })
    end

    local slabs = {}
    for _, b in ipairs(df.global.world.buildings.other.SLAB) do
        local it = (#b.contained_items > 0) and b.contained_items[0].item or nil
        table.insert(slabs, {
            building_id = b.id,
            pos = {x = b.x1, y = b.y1, z = b.z},
            description = it and util.utf8(dfhack.items.getReadableDescription(it)) or '',
        })
    end

    local engravings_count = #df.global.world.event.engravings
    local locations = {}
    if site then
        for _, ab in ipairs(site.buildings) do
            table.insert(locations, {
                id = ab.id,
                type = tostring(ab._type):match('([%w_]+)>?$') or tostring(ab._type),
                name_native = util.readable_name(ab.name, false),
                name_en = util.readable_name(ab.name, true),
            })
        end
    end

    local zones_names = {}
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        table.insert(zones_names, {
            id = z.id,
            type = df.civzone_type[z.type] or tostring(z.type),
            name = util.utf8(z.name),
        })
    end

    local stockpiles_names = {}
    for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
        table.insert(stockpiles_names, {
            id = sp.id,
            name = util.utf8(sp.name),
        })
    end

    local squads_names = {}
    for _, sq in ipairs(df.global.world.squads.all) do
        if sq.entity_id == df.global.plotinfo.group_id then
            table.insert(squads_names, {
                id = sq.id,
                name = util.utf8(dfhack.military.getSquadName(sq.id)),
            })
        end
    end

    local burrows_names = {}
    for _, bw in ipairs(df.global.plotinfo.burrows.list) do
        table.insert(burrows_names, {
            id = bw.id,
            name = util.utf8(bw.name),
        })
    end

    return {
        fortress = {
            site_name_native = site and util.readable_name(site.name, false) or '',
            fort_entity_native = fort_ent and util.readable_name(fort_ent.name, false) or '',
            citizens_count = #cits,
        },
        pantheon = util.arr(pantheon),
        couples = util.arr(couples),
        families = util.arr(families),
        friendships = util.arr(friendships),
        rivalries = util.arr(rivalries),
        pet_bonds = util.arr(pet_bonds),
        peer_stars = util.arr(top_peer_stars),
        spotlights = util.arr(spotlights),
        artworks = {
            artifacts = util.arr(artifacts),
            statues = util.arr(statues),
            slabs = util.arr(slabs),
            engravings_count = engravings_count,
        },
        named_places = {
            locations = util.arr(locations),
            zones = util.arr(zones_names),
            stockpiles = util.arr(stockpiles_names),
            squads = util.arr(squads_names),
            burrows = util.arr(burrows_names),
        },
    }
end

function threats(params)
    local list = {}
    for _, u in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(u) and not u.flags1.caged and
           not u.flags1.chained and util.is_visible_threat(u) and
           util.unit_visible(u) then
            local pos = xyz2pos(dfhack.units.getPosition(u))
            local race_raw = df.creature_raw.find(u.race)
            local caste_raw = dfhack.units.getCasteRaw(u)
            local traits = {}
            if caste_raw and caste_raw.flags then
                local cf = caste_raw.flags
                local checks = {'FLIER', 'TRAPAVOID', 'FIREIMMUNE', 'FIREIMMUNE_SUPER', 'WEBIMMUNE', 'CAN_SPEAK', 'AQUATIC'}
                for _, flag_name in ipairs(checks) do
                    if df.caste_raw_flags[flag_name] ~= nil and cf[flag_name] then
                        table.insert(traits, flag_name)
                    end
                end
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
                is_night_creature = dfhack.units.isNightCreature(u),
                is_berserk = (u.mood == df.mood_type.Berserk),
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
        if u.mood ~= df.mood_type.None and u.mood ~= df.mood_type.Baby then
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
