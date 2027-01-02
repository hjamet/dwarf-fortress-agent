-- Fair-play Governance: Petitions, Diplomacy, Nobles/Mandates, and Justice.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_gov cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local function resolve_item_subtype_id(item_type, subtype)
    if subtype == nil or subtype < 0 then return nil end
    local it_name = df.item_type[item_type]
    if not it_name then return tostring(subtype) end
    local cls = df['itemdef_' .. string.lower(it_name) .. 'st']
    if not cls then return tostring(subtype) end
    local vec = cls.get_vector()
    local def = vec and vec[subtype] or nil
    return def and def.id or tostring(subtype)
end

local function hf_display_name(hf_id)
    if hf_id == nil or hf_id < 0 then return nil end
    local hf = df.historical_figure.find(hf_id)
    if not hf then return tostring(hf_id) end
    local u = (hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
    if u then return util.visible_unit_name(u) end
    return util.readable_name(hf.name, false)
end

local function unit_display_name(uid)
    if uid == nil or uid < 0 then return nil end
    local u = df.unit.find(uid)
    return u and util.visible_unit_name(u) or tostring(uid)
end

-- 1. PETITIONS (Pending plotinfo.petitions + active/past Location agreements)
function petitions(params)
    local la = reqscript('list-agreements')
    local action = (params.action or 'list'):lower()
    local pets = df.global.plotinfo.petitions

    if action == 'list' then
        local pending = {}
        for _, agr_id in ipairs(pets) do
            local agr = df.agreement.find(agr_id)
            if agr and #agr.details > 0 then
                local d = agr.details[0]
                local dtype = df.agreement_details_type[d.type] or tostring(d.type)
                local row = {
                    agreement_id = agr.id,
                    type = dtype,
                    year = d.year,
                }
                if dtype == 'Location' then
                    local loc = d.data.Location
                    row.location_type = df.abstract_building_type[loc.type] or tostring(loc.type)
                    row.tier = loc.tier
                    row.location_label = la.get_location_name(loc.tier, loc.type)
                    row.party = util.utf8(la.get_agr_party_name(agr))
                    if loc.type == df.abstract_building_type.TEMPLE then
                        row.deity = util.utf8(la.get_deity_name(agr))
                    elseif loc.type == df.abstract_building_type.GUILDHALL then
                        row.profession = util.utf8(la.get_guildhall_profession(agr))
                    end
                elseif dtype == 'Residency' or dtype == 'Citizenship' or dtype == 'OfferService' then
                    local hf_id = (#agr.parties > 0 and #agr.parties[0].histfig_ids > 0) and agr.parties[0].histfig_ids[0] or -1
                    local hf = df.historical_figure.find(hf_id)
                    local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                    local sub = d.data[dtype]
                    local reason_id = sub and sub.reason or nil
                    row.histfig_id = hf_id
                    row.unit_id = u and u.id or -1
                    row.applicant = u and util.visible_unit_name(u) or hf_display_name(hf_id)
                    row.race = u and (df.creature_raw.find(u.race) and df.creature_raw.find(u.race).creature_id or tostring(u.race)) or nil
                    row.reason = (reason_id ~= nil and df.history_event_reason[reason_id]) or tostring(reason_id)
                end
                table.insert(pending, row)
            end
        end

        local outstanding = {}
        local t_agr, g_agr = la.get_fort_agreements(true)
        for _, a in ipairs(t_agr) do
            local age = la.get_petition_age(a)
            table.insert(outstanding, {
                agreement_id = a.id,
                kind = 'TEMPLE',
                tier = a.details[0].data.Location.tier,
                party = util.utf8(la.get_agr_party_name(a)),
                target = util.utf8(la.get_deity_name(a)),
                agreed_date = la.get_petition_date(a),
                age = ('%dy %dm %dd'):format(age[1], age[2], age[3]),
            })
        end
        for _, a in ipairs(g_agr) do
            local age = la.get_petition_age(a)
            table.insert(outstanding, {
                agreement_id = a.id,
                kind = 'GUILDHALL',
                tier = a.details[0].data.Location.tier,
                party = util.utf8(la.get_agr_party_name(a)),
                target = util.utf8(la.get_guildhall_profession(a)),
                agreed_date = la.get_petition_date(a),
                age = ('%dy %dm %dd'):format(age[1], age[2], age[3]),
            })
        end

        return {
            pending_count = #pending,
            pending = util.arr(pending),
            outstanding_agreements_count = #outstanding,
            outstanding_agreements = util.arr(outstanding),
        }
    end

    if action ~= 'accept' and action ~= 'reject' then
        util.fail('INVALID_ARG', 'petitions action must be list|accept|reject')
    end

    local aid = util.req_int(params, 'agreement_id')
    local pet_idx = nil
    for i = 0, #pets - 1 do
        if pets[i] == aid then pet_idx = i break end
    end
    if pet_idx == nil then
        util.fail('NOT_FOUND', ('Pending petition agreement #%d not found in plotinfo.petitions'):format(aid))
    end
    local agr = df.agreement.find(aid)
    if not agr or #agr.details == 0 then
        util.fail('NOT_FOUND', ('Agreement #%d not found'):format(aid))
    end

    local dtype = df.agreement_details_type[agr.details[0].type] or tostring(agr.details[0].type)
    if action == 'reject' then
        agr.flags.petition_not_accepted = true
        local parley_invasions_cleared = 0
        if dtype == 'Parley' then
            local pdata = agr.details[0].data.Parley
            if pdata then
                pdata.end_year = df.global.cur_year
                pdata.end_season_tick = df.global.cur_year_tick
            end
            local asker_civ = -1
            if #agr.parties > 0 and #agr.parties[0].entity_ids > 0 then
                asker_civ = agr.parties[0].entity_ids[0]
            end
            for _, inv in ipairs(df.global.plotinfo.invasions.list) do
                if inv.flags.active and inv.flags.want_parley
                   and (asker_civ < 0 or inv.civ_id == asker_civ) then
                    inv.flags.want_parley = false
                    inv.flags.parley = false
                    inv.refused_demand_start_year = df.global.cur_year
                    inv.refused_demand_start_season_count = df.global.cur_year_tick
                    parley_invasions_cleared = parley_invasions_cleared + 1
                end
            end
        end
        pets:erase(pet_idx)
        return {
            action = 'reject',
            agreement_id = aid,
            type = dtype,
            parley_invasions_cleared = parley_invasions_cleared,
            pending_remaining = #pets,
        }
    end

    -- Accept
    if dtype == 'Location' then
        agr.flags.petition_not_accepted = false
        pets:erase(pet_idx)
        return {
            action = 'accept',
            agreement_id = aid,
            type = dtype,
            location_type = df.abstract_building_type[agr.details[0].data.Location.type] or '',
            party = util.utf8(la.get_agr_party_name(agr)),
            pending_remaining = #pets,
        }
    elseif dtype == 'Residency' then
        local hf_id = (#agr.parties > 0 and #agr.parties[0].histfig_ids > 0) and agr.parties[0].histfig_ids[0] or -1
        local hf = df.historical_figure.find(hf_id)
        local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
        if not u or dfhack.units.isDead(u) then
            util.fail('BLOCKED', ('Petitioner unit for Residency agreement #%d is no longer present/alive'):format(aid))
        end
        agr.flags.petition_not_accepted = false
        agr.flags.convicted_accepted = true
        u.flags2.visitor = false
        u.flags2.resident = true
        pets:erase(pet_idx)
        return {
            action = 'accept',
            agreement_id = aid,
            type = dtype,
            unit_id = u.id,
            applicant = util.visible_unit_name(u),
            pending_remaining = #pets,
        }
    else
        util.fail('BLOCKED', ('Accepting petition type "%s" (#%d) is not yet automated; handle in native UI or reject'):format(dtype, aid))
    end
end

-- 2. DIPLOMACY (Civilizations, Wars/Allies/Tribute, Liaisons, Caravans, Meetings)
function diplomacy(params)
    local my_civ_id = df.global.plotinfo.civ_id
    local my_civ = df.historical_entity.find(my_civ_id)
    if not my_civ then util.fail('NO_FORT', 'Fortress civilization not found') end

    local relations = {}
    if my_civ.relations and my_civ.relations.diplomacy and my_civ.relations.diplomacy.state then
        for _, st in ipairs(my_civ.relations.diplomacy.state) do
            local other = df.historical_entity.find(st.group_id)
            if other and other.type == df.historical_entity_type.Civilization then
                local cr = df.creature_raw.find(other.race)
                local state_name = df.diplomacy_state_type[st.relation] or tostring(st.relation)
                table.insert(relations, {
                    entity_id = other.id,
                    name = util.readable_name(other.name, false),
                    race = cr and cr.creature_id or tostring(other.race),
                    state = state_name,
                    allies = not not st.flags.allies,
                    peace_offering_made = not not st.flags.peace_offering_made,
                    peace_offering_received = not not st.flags.peace_offering_received,
                    at_war = (state_name == 'TotalWar' or state_name == 'Skirmishing'),
                    war_event_collection = (st.war_event_collection >= 0) and st.war_event_collection or nil,
                })
            end
        end
    end

    local meetings = {}
    for _, uid in ipairs(df.global.plotinfo.meeting_requests) do
        local u = df.unit.find(uid)
        if u and not dfhack.units.isDead(u) then
            local cr = df.creature_raw.find(u.race)
            table.insert(meetings, {
                unit_id = u.id,
                name = util.visible_unit_name(u),
                race = cr and cr.creature_id or tostring(u.race),
                diplomat = not not u.flags1.diplomat,
                merchant = not not u.flags1.merchant,
            })
        end
    end

    local diplomats_present = {}
    for _, u in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(u) and u.flags1.diplomat then
            local cr = df.creature_raw.find(u.race)
            local ent = df.historical_entity.find(u.civ_id)
            table.insert(diplomats_present, {
                unit_id = u.id,
                name = util.visible_unit_name(u),
                race = cr and cr.creature_id or tostring(u.race),
                civ_id = u.civ_id,
                civ_name = ent and util.readable_name(ent.name, false) or nil,
            })
        end
    end

    local caravans = {}
    for _, cv in ipairs(df.global.plotinfo.caravans) do
        local ent = df.historical_entity.find(cv.entity)
        table.insert(caravans, {
            entity_id = cv.entity,
            entity_name = ent and util.readable_name(ent.name, false) or tostring(cv.entity),
            trade_state = df.caravan_state.T_trade_state[cv.trade_state] or tostring(cv.trade_state),
            time_remaining = cv.time_remaining,
        })
    end

    local di = df.global.game.main_interface.diplomacy
    return {
        civ_id = my_civ_id,
        civ_name = util.readable_name(my_civ.name, false),
        diplomacy_screen_open = not not (di and di.open),
        diplomats_present = util.arr(diplomats_present),
        pending_meetings_count = #meetings,
        pending_meetings = util.arr(meetings),
        active_caravans = util.arr(caravans),
        relations = util.arr(relations),
    }
end

-- 3. NOBLES & MANDATES (Positions, Room/Furniture Requirements, Export Bans & Make Mandates)
function nobles(params)
    local ent = df.global.plotinfo.main.fortress_entity
    if not ent then util.fail('NO_FORT', 'Fortress entity not found') end

    local positions = {}
    for _, p in ipairs(ent.positions.own) do
        local holders = {}
        for _, a in ipairs(ent.positions.assignments) do
            if a.position_id == p.id then
                local hf = (a.histfig >= 0) and df.historical_figure.find(a.histfig) or nil
                local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                table.insert(holders, {
                    assignment_id = a.id,
                    vacant = (a.histfig < 0),
                    histfig_id = (a.histfig >= 0) and a.histfig or nil,
                    unit_id = u and u.id or nil,
                    name = u and util.visible_unit_name(u) or hf_display_name(a.histfig),
                    squad_id = (a.squad_id >= 0) and a.squad_id or nil,
                })
            end
        end
        table.insert(positions, {
            code = p.code,
            title = util.utf8(p.name[0]),
            mandate_max = p.mandate_max,
            demand_max = p.demand_max,
            requirements = {
                office = p.required_office,
                bedroom = p.required_bedroom,
                dining = p.required_dining,
                tomb = p.required_tomb,
                boxes = p.required_boxes,
                cabinets = p.required_cabinets,
                weapon_racks = p.required_racks,
                armor_stands = p.required_stands,
            },
            holders = util.arr(holders),
        })
    end

    local mandates = {}
    for _, m in ipairs(df.global.world.mandates.all) do
        local u = m.unit
        local it_name = df.item_type[m.item_type] or tostring(m.item_type)
        local sub_id = resolve_item_subtype_id(m.item_type, m.item_subtype)
        local ticks_left = math.max(0, (m.timeout_limit or 0) - (m.timeout_counter or 0))
        table.insert(mandates, {
            unit_id = u and u.id or -1,
            issuer = u and util.visible_unit_name(u) or '?',
            mode = df.mandate_type[m.mode] or tostring(m.mode),
            item_type = it_name,
            item_subtype = sub_id,
            amount_remaining = m.amount_remaining,
            amount_total = m.amount_total,
            ticks_remaining = ticks_left,
            days_remaining = math.floor(ticks_left / 1200),
        })
    end

    return {
        positions = util.arr(positions),
        active_mandates_count = #mandates,
        active_mandates = util.arr(mandates),
    }
end

-- 4. JUSTICE (100% Fair-Play: Discovered Crimes, Officers, Dungeon Capacity, Interrogations & Convictions)
function justice(params)
    local action = (params.action or 'status'):lower()
    local fort_site_id = df.global.plotinfo.site_id

    if action == 'status' then
        local ent = df.global.plotinfo.main.fortress_entity
        local officers = {}
        local LAW_ROLES = {SHERIFF = true, CAPTAIN_OF_THE_GUARD = true, HAMMERER = true, DUNGEON_MASTER = true}
        if ent then
            for _, p in ipairs(ent.positions.own) do
                if LAW_ROLES[p.code] then
                    local holder_name, holder_uid = nil, nil
                    for _, a in ipairs(ent.positions.assignments) do
                        if a.position_id == p.id and a.histfig >= 0 then
                            local hf = df.historical_figure.find(a.histfig)
                            local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                            holder_uid = u and u.id or nil
                            holder_name = u and util.visible_unit_name(u) or hf_display_name(a.histfig)
                            break
                        end
                    end
                    officers[p.code] = {
                        appointed = (holder_name ~= nil),
                        unit_id = holder_uid,
                        name = holder_name,
                    }
                end
            end
        end

        -- Count Dungeon zones and built restraints/cages inside Dungeon zones (DF v53 native jail model)
        local dungeon_zones = {}
        for _, z in ipairs(df.global.world.buildings.other.ZONE_DUNGEON) do
            dungeon_zones[z.id] = z
        end
        local dungeon_zones_count = 0
        for _ in pairs(dungeon_zones) do dungeon_zones_count = dungeon_zones_count + 1 end
        local jail_restraints, jail_cages = 0, 0
        for _, b in ipairs(df.global.world.buildings.all) do
            if b:getBuildStage() == b:getMaxBuildStage() and (df.building_chainst:is_instance(b) or df.building_cagest:is_instance(b)) then
                local in_dungeon = false
                for _, dz in pairs(dungeon_zones) do
                    if b.z == dz.z and dfhack.buildings.containsTile(dz, b.centerx, b.centery) then
                        in_dungeon = true
                        break
                    end
                end
                if in_dungeon then
                    if df.building_chainst:is_instance(b) then jail_restraints = jail_restraints + 1
                    else jail_cages = jail_cages + 1 end
                end
            end
        end

        local open_crimes, closed_crimes = {}, {}
        for _, cr in ipairs(df.global.world.crimes.all) do
            if cr.site == fort_site_id and cr.flags.discovered then
                local row = {
                    crime_id = cr.id,
                    type = df.crime_type[cr.mode] or tostring(cr.mode),
                    year = cr.event_year,
                    needs_trial = not not cr.flags.needs_trial,
                    sentenced = not not cr.flags.sentenced,
                    victim_id = (cr.victim >= 0) and cr.victim or nil,
                    victim = unit_display_name(cr.victim),
                    accused_id = (cr.accused >= 0) and cr.accused or nil,
                    accused = unit_display_name(cr.accused),
                    -- Strict fair-play: never leak true cr.criminal before conviction!
                    convicted = cr.flags.sentenced and unit_display_name(cr.accused >= 0 and cr.accused or cr.criminal) or nil,
                    witnesses_count = #cr.witnesses,
                    punishment = {
                        prison_time = cr.punishment.prison_time,
                        hammerstrikes = cr.punishment.hammerstrikes,
                    },
                }
                if cr.flags.sentenced then
                    table.insert(closed_crimes, row)
                else
                    table.insert(open_crimes, row)
                end
            end
        end

        local interrogations = {}
        local ir_all = df.global.world.status.interrogation_reports
        local ir_start = math.max(0, #ir_all - 15)
        for i = #ir_all - 1, ir_start, -1 do
            local ir = ir_all[i]
            local dets = {}
            for _, s in ipairs(ir.details) do
                table.insert(dets, util.utf8(s.value))
            end
            table.insert(interrogations, {
                title = util.utf8(ir.title),
                year = ir.year,
                officer = util.utf8(ir.officer_name),
                subject = hf_display_name(ir.subject_hf),
                details = util.arr(dets),
            })
        end

        local ji = df.global.game.main_interface.info.justice
        return {
            justice_active = not not df.global.plotinfo.justice_active,
            officers = officers,
            dungeon = {
                dungeon_zones = dungeon_zones_count,
                jail_restraints = jail_restraints,
                jail_cages = jail_cages,
                ui_cage_chain_count = ji and ji.cage_chain_count or 0,
                ui_cage_chain_needed = ji and ji.cage_chain_needed or 0,
            },
            open_crimes_count = #open_crimes,
            open_crimes = util.arr(open_crimes),
            sentenced_crimes_count = #closed_crimes,
            sentenced_crimes = util.arr(closed_crimes),
            interrogation_reports = util.arr(interrogations),
        }
    end

    if action == 'convict' then
        local cid = util.req_int(params, 'crime_id')
        local uid = util.req_int(params, 'unit_id')
        local cr = df.crime.find(cid)
        if not cr or cr.site ~= fort_site_id then
            util.fail('NOT_FOUND', ('Fortress crime #%d not found'):format(cid))
        end
        if not cr.flags.discovered then
            util.fail('BLOCKED', ('Crime #%d has not been discovered yet (fair-play guard)'):format(cid))
        end
        if cr.flags.sentenced then
            util.fail('BLOCKED', ('Crime #%d is already sentenced'):format(cid))
        end
        local u = util.resolve_unit(uid)
        if dfhack.units.isDead(u) then
            util.fail('INVALID_ARG', ('Unit #%d is dead'):format(uid))
        end
        cr.accused = u.id
        cr.flags.needs_trial = false
        cr.flags.sentenced = true
        return {
            action = 'convict',
            crime_id = cr.id,
            type = df.crime_type[cr.mode] or tostring(cr.mode),
            accused_id = u.id,
            accused = util.visible_unit_name(u),
        }
    end

    util.fail('INVALID_ARG', 'justice action must be status|convict')
end
