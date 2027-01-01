-- Extended Fair-Play Society, Locations, Occupations, Architecture Controls,
-- Pits/Ponds, Zone & Livestock Settings, Healthcare, Justice & Diplomacy Extensions.
-- Audited and verified against live Dwarf Fortress Steam Edition v53.18 + DFHack.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_society_ext cannot be called directly')
end

local utils = require('utils')
local util = reqscript('internal/df_agent/util')

--------------------------------------------------------------------------------
-- Shared DF v53 Canonical Specifications & Helpers (Zero Arbitrary Constants)
--------------------------------------------------------------------------------

-- DF v53 physical item dimension units for hospital supplies (verified on live items
-- and DFHack internal/quickfort/zone.lua: thread=15000, cloth=10000, powder/soap=150).
local HOSPITAL_UNIT_SIZES = {
    splints = 1,
    crutches = 1,
    buckets = 1,
    thread = 15000,
    cloth = 10000,
    powder = 150,
    soap = 150,
}

-- DF v53 canonical settlement rank ladder (plotinfo.fortress_rank: 0..5).
local FORTRESS_RANK_NAMES = {
    [0] = 'Outpost',
    [1] = 'Hamlet',
    [2] = 'Village',
    [3] = 'Town',
    [4] = 'City',
    [5] = 'Metropolis',
}

-- DF v53 canonical room quality value thresholds (DF Wiki / engine room value tiers).
local ROOM_VALUE_TIERS = {
    {min = 10000, name = 'Royal'},
    {min = 2500,  name = 'Grand'},
    {min = 1500,  name = 'Great'},
    {min = 1000,  name = 'Fine'},
    {min = 500,   name = 'Decent'},
    {min = 250,   name = 'Standard'},
    {min = 100,   name = 'Modest'},
    {min = 0,     name = 'Meager'},
}

-- DF v53 engraving quality multipliers (df.item_quality 0..6 -> base 10 * mult).
local QUALITY_VALUE_MULT = {
    [0] = 1,  -- Ordinary
    [1] = 2,  -- WellCrafted
    [2] = 3,  -- FinelyCrafted
    [3] = 4,  -- Superior
    [4] = 5,  -- Exceptional
    [5] = 12, -- Masterful
    [6] = 12, -- Artifact
}

-- DF v53 bookkeeper precision levels (plotinfo.nobles.bookkeeper_settings: 0..4).
local BOOKKEEPER_LEVEL_NAMES = {
    [0] = 'Lowest',
    [1] = 'Low',
    [2] = 'Medium',
    [3] = 'High',
    [4] = 'Highest',
}

local ADMISSION_FLAGS = {
    visitors  = {VISITORS_ALLOWED = true,  NON_CITIZENS_ALLOWED = true,  MEMBERS_ONLY = false},
    residents = {VISITORS_ALLOWED = false, NON_CITIZENS_ALLOWED = true,  MEMBERS_ONLY = false},
    citizens  = {VISITORS_ALLOWED = false, NON_CITIZENS_ALLOWED = false, MEMBERS_ONLY = false},
    members   = {VISITORS_ALLOWED = false, NON_CITIZENS_ALLOWED = false, MEMBERS_ONLY = true},
}

local VALID_OCCUPATIONS_BY_LOC = {
    INN_TAVERN = {TAVERN_KEEPER = true, PERFORMER = true, MERCENARY = true},
    LIBRARY    = {SCHOLAR = true, SCRIBE = true},
    TEMPLE     = {PERFORMER = true, PRIEST = true, HIGH_PRIEST = true},
    HOSPITAL   = {DOCTOR = true, DIAGNOSTICIAN = true, SURGEON = true, BONE_DOCTOR = true},
    GUILDHALL  = {},
}

local HEALTH_FLAG_NAMES = {
    'needs_healthcare',
    'rq_diagnosis',
    'should_not_move',
    'rq_immobilize',
    'rq_dressing',
    'rq_cleaning',
    'rq_surgery',
    'rq_suture',
    'rq_setting',
    'rq_traction',
    'rq_crutch',
}

local MEDICAL_JOB_TYPES = {
    DiagnosePatient = true,
    DressWound = true,
    CleanPatient = true,
    Surgery = true,
    Suture = true,
    SetBone = true,
    PlaceInTraction = true,
    BringCrutch = true,
    RecoverWounded = true,
    GiveWater = true,
    GiveFood = true,
    Rest = true,
}

local HEALTHCARE_LABORS = {
    'DIAGNOSE',
    'SURGERY',
    'BONE_SETTING',
    'SUTURING',
    'DRESSING_WOUNDS',
    'FEED_WATER_CIVILIANS',
}

local function req_bool(params, key)
    local v = params[key]
    if type(v) ~= 'boolean' then
        util.fail('INVALID_ARG', ('Parameter "%s" must be a boolean'):format(key))
    end
    return v
end

local function room_tier_name(val)
    for _, t in ipairs(ROOM_VALUE_TIERS) do
        if val >= t.min then return t.name end
    end
    return 'Meager'
end

local function hf_display_name(hf_id)
    if hf_id == nil or hf_id < 0 then return nil end
    local hf = df.historical_figure.find(hf_id)
    if not hf then return tostring(hf_id) end
    if hf.unit_id >= 0 then
        local u = df.unit.find(hf.unit_id)
        if u then return util.visible_unit_name(u) end
    end
    return util.readable_name(hf.name, false)
end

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

local function get_deity_spheres(dhf)
    local out = {}
    if dhf and dhf.info and dhf.info.metaphysical then
        for _, sp in ipairs(dhf.info.metaphysical.spheres) do
            table.insert(out, df.sphere_type[sp] or tostring(sp))
        end
    end
    return out
end

local function get_admission_label(flags)
    if flags.VISITORS_ALLOWED then return 'visitors' end
    if flags.NON_CITIZENS_ALLOWED then return 'residents' end
    if flags.MEMBERS_ONLY then return 'members' end
    return 'citizens'
end

local function is_building_in_dungeon(bld)
    for _, zone in ipairs(bld.relations) do
        if df.building_civzonest:is_instance(zone) and zone.type == df.civzone_type.Dungeon then
            return true
        end
    end
    for _, dz in ipairs(df.global.world.buildings.other.ZONE_DUNGEON) do
        if bld.z == dz.z and dfhack.buildings.containsTile(dz, bld.centerx, bld.centery) then
            return true
        end
    end
    return false
end

local function get_built_cage_from_item(item_cage)
    if not item_cage then return nil end
    local holder_ref = dfhack.items.getGeneralRef(item_cage, df.general_ref_type.BUILDING_HOLDER)
    if not holder_ref then return nil end
    local bld = df.building.find(holder_ref.building_id)
    if bld and df.building_cagest:is_instance(bld) then
        return bld
    end
    return nil
end

-- Detaches a unit from any prior Pasture/Pit civzone, built cage assignment list,
-- or built chain assignment. Preserves CONTAINED_IN_ITEM refs so caged units remain
-- inside their cage item until hauled by dwarves (matches DFHack plugins/zone.lua).
local function detach_unit_assignments(unit)
    for idx = #unit.general_refs - 1, 0, -1 do
        local ref = unit.general_refs[idx]
        if df.general_ref_building_civzone_assignedst:is_instance(ref) then
            local old_zone = df.building.find(ref.building_id)
            if old_zone and df.building_civzonest:is_instance(old_zone) then
                utils.erase_sorted(old_zone.assigned_units, unit.id)
            end
            unit.general_refs:erase(idx)
            ref:delete()
        elseif df.general_ref_contained_in_itemst:is_instance(ref) then
            local built_cage = get_built_cage_from_item(df.item.find(ref.item_id))
            if built_cage then
                for j = #built_cage.assigned_units - 1, 0, -1 do
                    if built_cage.assigned_units[j] == unit.id then
                        built_cage.assigned_units:erase(j)
                    end
                end
            end
        end
    end
    for _, cage in ipairs(df.global.world.buildings.other.CAGE) do
        for j = #cage.assigned_units - 1, 0, -1 do
            if cage.assigned_units[j] == unit.id then
                cage.assigned_units:erase(j)
            end
        end
    end
    for _, chain in ipairs(df.global.world.buildings.other.CHAIN) do
        if chain.assigned == unit then
            chain.assigned = nil
        end
    end
end

local function detach_hf_position_link(hf_id, entity_id, assignment_id)
    if hf_id == nil or hf_id < 0 then return end
    local hf = df.historical_figure.find(hf_id)
    if not hf then return end
    for i = #hf.entity_links - 1, 0, -1 do
        local lk = hf.entity_links[i]
        if df.histfig_entity_link_positionst:is_instance(lk) and
           lk.entity_id == entity_id and lk.assignment_id == assignment_id then
            hf.entity_links:erase(i)
            lk:delete()
        end
    end
end

local function register_entity_position_assignment(ent, pos_def, asg, hf_id)
    if asg.histfig >= 0 and asg.histfig ~= hf_id then
        detach_hf_position_link(asg.histfig, ent.id, asg.id)
    end
    -- Guard against DF v53 zero-initialized army controller ID (Lesson #64)
    if asg.assigned_army_controller_id == 0 then
        asg.assigned_army_controller_id = -1
    end
    asg.histfig = hf_id
    for resp_id, enabled in ipairs(pos_def.responsibilities) do
        if enabled then
            local vec = ent.assignments_by_type[resp_id]
            if vec then
                local found = false
                for _, existing in ipairs(vec) do
                    if existing.id == asg.id then found = true break end
                end
                if not found then
                    vec:insert('#', asg)
                end
            end
        end
    end
    local hf = df.historical_figure.find(hf_id)
    if hf then
        local already = false
        for _, lk in ipairs(hf.entity_links) do
            if df.histfig_entity_link_positionst:is_instance(lk) and
               lk.entity_id == ent.id and lk.assignment_id == asg.id then
                already = true
                break
            end
        end
        if not already then
            local lk = df.histfig_entity_link_positionst:new()
            lk.entity_id = ent.id
            lk.assignment_id = asg.id
            lk.start_year = dfhack.world.ReadCurrentYear()
            hf.entity_links:insert('#', lk)
        end
    end
end

--------------------------------------------------------------------------------
-- 1. LOCATIONS & OCCUPATIONS (location_config)
--------------------------------------------------------------------------------

local function build_hospital_supplies_table(c)
    local out = {}
    local map = {
        {key = 'splints',  field = 'splints'},
        {key = 'crutches', field = 'crutches'},
        {key = 'buckets',  field = 'buckets'},
        {key = 'thread',   field = 'thread'},
        {key = 'cloth',    field = 'cloth'},
        {key = 'plaster',  field = 'powder'},
        {key = 'soap',     field = 'soap'},
    }
    for _, m in ipairs(map) do
        local cnt = c['count_' .. m.field]
        local des = c['desired_' .. m.field]
        local unit_sz = HOSPITAL_UNIT_SIZES[m.field]
        local cnt_items = (unit_sz == 1) and cnt or (cnt / unit_sz)
        local des_items = (unit_sz == 1) and des or (des / unit_sz)
        out[m.key] = {
            count_raw = cnt,
            desired_raw = des,
            unit_size = unit_sz,
            count_items = cnt_items,
            desired_items = des_items,
            deficit_items = math.max(0, des_items - cnt_items),
            need_more = not not c.need_more[m.field],
        }
    end
    return out
end

local function collect_temple_clergy(ab, site)
    local clergy = {}
    if not df.abstract_building_templest:is_instance(ab) then
        return clergy
    end
    if ab.deity_type ~= df.religious_practice_type.RELIGION_ENID then
        return clergy
    end
    local rel_ent = df.historical_entity.find(ab.deity_data.Religion)
    if not rel_ent then return clergy end
    local pos_by_id = {}
    for _, p in ipairs(rel_ent.positions.own) do
        pos_by_id[p.id] = p
    end
    for _, a in ipairs(rel_ent.positions.assignments) do
        local p = pos_by_id[a.position_id]
        if p and (p.code == 'PRIEST' or p.code == 'HIGH_PRIEST') and
           (a.st_id == site.id or a.ab_id == ab.id) then
            local hf = (a.histfig >= 0) and df.historical_figure.find(a.histfig) or nil
            local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
            table.insert(clergy, {
                assignment_id = a.id,
                role = p.code,
                title = util.utf8(p.name[0]),
                religion_id = rel_ent.id,
                histfig_id = (a.histfig >= 0) and a.histfig or nil,
                unit_id = u and u.id or nil,
                unit_name = u and util.visible_unit_name(u) or hf_display_name(a.histfig),
                vacant = (a.histfig < 0),
                ab_id = (a.ab_id >= 0) and a.ab_id or nil,
            })
        end
    end
    return clergy
end

local function serialize_location(ab, site)
    local ltype = df.abstract_building_type[ab:getType()] or tostring(ab:getType())
    local c = ab:getContents()
    local zones = {}
    if c then
        for _, zid in ipairs(c.building_ids) do
            local z = df.building.find(zid)
            if z then
                table.insert(zones, {
                    zone_id = z.id,
                    type = df.civzone_type[z.type] or tostring(z.type),
                    name = util.utf8(z.name),
                    pos = {x = z.x1, y = z.y1, z = z.z},
                    w = z.x2 - z.x1 + 1,
                    h = z.y2 - z.y1 + 1,
                    active = not not z.spec_sub_flag.active,
                })
            end
        end
    end

    local occs = {}
    for _, o in ipairs(ab.occupations) do
        local u = (o.unit_id >= 0) and df.unit.find(o.unit_id) or nil
        table.insert(occs, {
            occupation_id = o.id,
            type = df.occupation_type[o.type] or tostring(o.type),
            unit_id = (o.unit_id >= 0) and o.unit_id or nil,
            histfig_id = (o.histfig_id >= 0) and o.histfig_id or nil,
            unit_name = u and util.visible_unit_name(u) or hf_display_name(o.histfig_id),
            vacant = (o.unit_id < 0 and o.histfig_id < 0),
        })
    end

    local entry = {
        location_id = ab.id,
        type = ltype,
        name_native = util.readable_name(ab.name, false),
        name_en = util.readable_name(ab.name, true),
        retired = not not ab.flags.DOES_NOT_EXIST,
        admission = get_admission_label(ab.flags),
        flags = {
            visitors_allowed = not not ab.flags.VISITORS_ALLOWED,
            non_citizens_allowed = not not ab.flags.NON_CITIZENS_ALLOWED,
            members_only = not not ab.flags.MEMBERS_ONLY,
        },
        location_value = c and c.location_value or 0,
        location_tier = c and c.location_tier or 0,
        zones = util.arr(zones),
        occupations = util.arr(occs),
    }

    if df.abstract_building_templest:is_instance(ab) then
        local dtype_str = df.religious_practice_type[ab.deity_type] or tostring(ab.deity_type)
        entry.dedication_type = dtype_str
        if ab.deity_type == df.religious_practice_type.WORSHIP_HFID then
            local dhf = df.historical_figure.find(ab.deity_data.Deity)
            entry.deity_id = ab.deity_data.Deity
            entry.dedication_name = dhf and util.readable_name(dhf.name, false) or tostring(ab.deity_data.Deity)
            entry.spheres = util.arr(get_deity_spheres(dhf))
        elseif ab.deity_type == df.religious_practice_type.RELIGION_ENID then
            local rel = df.historical_entity.find(ab.deity_data.Religion)
            entry.religion_id = ab.deity_data.Religion
            entry.dedication_name = rel and util.readable_name(rel.name, false) or tostring(ab.deity_data.Religion)
            local rel_deities = {}
            local avail_roles = {}
            if rel then
                for _, dhf_id in ipairs(rel.relations.deities) do
                    local dhf = df.historical_figure.find(dhf_id)
                    table.insert(rel_deities, {
                        deity_id = dhf_id,
                        name = dhf and util.readable_name(dhf.name, false) or tostring(dhf_id),
                        spheres = util.arr(get_deity_spheres(dhf)),
                    })
                end
                for _, p in ipairs(rel.positions.own) do
                    if p.code == 'PRIEST' or p.code == 'HIGH_PRIEST' then
                        table.insert(avail_roles, p.code)
                    end
                end
            end
            entry.religion_deities = util.arr(rel_deities)
            entry.available_clergy_roles = util.arr(avail_roles)
        else
            entry.dedication_name = 'Non-denominational (all deities)'
        end
        entry.clergy = util.arr(collect_temple_clergy(ab, site))
        if c then
            entry.targets = {
                instruments = {
                    count = c.count_instruments,
                    desired = c.desired_instruments,
                    need_more = not not c.need_more.instruments,
                },
            }
        end
    elseif df.abstract_building_guildhallst:is_instance(ab) then
        if c then
            entry.profession_id = c.profession
            entry.profession = df.profession[c.profession] or tostring(c.profession)
        end
    elseif df.abstract_building_inn_tavernst:is_instance(ab) then
        if c then
            entry.targets = {
                goblets = {
                    count = c.count_goblets,
                    desired = c.desired_goblets,
                    need_more = not not c.need_more.goblets,
                },
                instruments = {
                    count = c.count_instruments,
                    desired = c.desired_instruments,
                    need_more = not not c.need_more.instruments,
                },
            }
        end
    elseif df.abstract_building_libraryst:is_instance(ab) then
        if c then
            entry.targets = {
                paper = {
                    count = c.count_paper,
                    desired = c.desired_paper,
                    need_more = not not c.need_more.paper,
                },
                desired_copies = c.desired_copies,
            }
        end
    elseif df.abstract_building_hospitalst:is_instance(ab) then
        if c then
            entry.targets = build_hospital_supplies_table(c)
        end
    end

    return entry
end

-- Fair-play pantheon & organized religions known to our living citizens, civ, or fort agreements.
local function collect_known_deities_and_religions(site)
    local deity_map = {}
    local rel_map = {}

    local function add_deity(dhf_id, is_worshipper)
        if dhf_id == nil or dhf_id < 0 then return end
        local dhf = df.historical_figure.find(dhf_id)
        if not dhf or not dhf.flags.deity then return end
        local rec = deity_map[dhf_id]
        if not rec then
            rec = {
                deity_id = dhf_id,
                name = util.readable_name(dhf.name, false),
                spheres = util.arr(get_deity_spheres(dhf)),
                worshippers = 0,
            }
            deity_map[dhf_id] = rec
        end
        if is_worshipper then
            rec.worshippers = rec.worshippers + 1
        end
    end

    local function add_religion(rel_id, is_member)
        if rel_id == nil or rel_id < 0 then return end
        local rel = df.historical_entity.find(rel_id)
        if not rel or rel.type ~= df.historical_entity_type.Religion then return end
        local rec = rel_map[rel_id]
        if not rec then
            local deities = {}
            for _, dhf_id in ipairs(rel.relations.deities) do
                add_deity(dhf_id, false)
                local dhf = df.historical_figure.find(dhf_id)
                table.insert(deities, {
                    deity_id = dhf_id,
                    name = dhf and util.readable_name(dhf.name, false) or tostring(dhf_id),
                })
            end
            local roles = {}
            for _, p in ipairs(rel.positions.own) do
                if p.code == 'PRIEST' or p.code == 'HIGH_PRIEST' then
                    table.insert(roles, p.code)
                end
            end
            rec = {
                religion_id = rel_id,
                name = util.readable_name(rel.name, false),
                deities = util.arr(deities),
                clergy_roles = util.arr(roles),
                citizen_members = 0,
            }
            rel_map[rel_id] = rec
        end
        if is_member then
            rec.citizen_members = rec.citizen_members + 1
        end
    end

    local my_civ = df.historical_entity.find(df.global.plotinfo.civ_id)
    if my_civ then
        for _, dhf_id in ipairs(my_civ.relations.deities) do
            add_deity(dhf_id, false)
        end
    end

    for _, u in ipairs(dfhack.units.getCitizens(false, true)) do
        if u.hist_figure_id >= 0 and not util.is_disguised_unit(u) then
            local hf = df.historical_figure.find(u.hist_figure_id)
            if hf then
                for _, lk in ipairs(hf.histfig_links) do
                    if df.histfig_hf_link_deityst:is_instance(lk) then
                        add_deity(lk.target_hf, true)
                    end
                end
                for _, elk in ipairs(hf.entity_links) do
                    if df.histfig_entity_link_memberst:is_instance(elk) then
                        add_religion(elk.entity_id, true)
                    end
                end
            end
        end
    end

    for _, agr in ipairs(df.global.world.agreements.all) do
        if #agr.details > 0 and agr.details[0].type == df.agreement_details_type.Location then
            local L = agr.details[0].data.Location
            if L.site == site.id and L.type == df.abstract_building_type.TEMPLE then
                if L.deity_type == df.religious_practice_type.RELIGION_ENID then
                    add_religion(L.deity_data.Religion, false)
                elseif L.deity_type == df.religious_practice_type.WORSHIP_HFID then
                    add_deity(L.deity_data.Deity, false)
                end
            end
        end
    end

    local deities, religions = {}, {}
    for _, v in pairs(deity_map) do table.insert(deities, v) end
    for _, v in pairs(rel_map) do table.insert(religions, v) end
    table.sort(deities, function(a, b)
        if a.worshippers ~= b.worshippers then return a.worshippers > b.worshippers end
        return a.deity_id < b.deity_id
    end)
    table.sort(religions, function(a, b)
        if a.citizen_members ~= b.citizen_members then return a.citizen_members > b.citizen_members end
        return a.religion_id < b.religion_id
    end)
    return deities, religions
end

local function find_site_location(site, loc_id)
    local ab = utils.binsearch(site.buildings, loc_id, 'id')
    if not ab then
        util.fail('NOT_FOUND', ('Site location #%d not found at current site'):format(loc_id))
    end
    return ab
end

local function set_supply_target(c, field_name, desired_val)
    if desired_val < 0 then
        util.fail('INVALID_ARG', ('Target for "%s" must be >= 0 (got %d)'):format(field_name, desired_val))
    end
    c['desired_' .. field_name] = desired_val
    c.need_more[field_name] = (c['count_' .. field_name] < desired_val)
end

local function unit_worships_religion(u, rel_ent)
    if u.hist_figure_id < 0 or util.is_disguised_unit(u) then return false end
    local hf = df.historical_figure.find(u.hist_figure_id)
    if not hf then return false end
    for _, elk in ipairs(hf.entity_links) do
        if df.histfig_entity_link_memberst:is_instance(elk) and elk.entity_id == rel_ent.id then
            return true
        end
    end
    local deity_set = {}
    for _, dhf_id in ipairs(rel_ent.relations.deities) do
        deity_set[dhf_id] = true
    end
    for _, hlk in ipairs(hf.histfig_links) do
        if df.histfig_hf_link_deityst:is_instance(hlk) and deity_set[hlk.target_hf] then
            return true
        end
    end
    return false
end

function location_config(params)
    params = params or {}
    local site = dfhack.world.getCurrentSite()
    if not site then util.fail('NO_FORT', 'Current site not found') end
    local fort_ent = df.global.plotinfo.main.fortress_entity
    if not fort_ent then util.fail('NO_FORT', 'Fortress entity not found') end

    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local include_retired = (params.include_retired == true)
        local locs = {}
        local retired_count = 0
        for _, ab in ipairs(site.buildings) do
            if ab.flags.DOES_NOT_EXIST then
                retired_count = retired_count + 1
                if include_retired then
                    table.insert(locs, serialize_location(ab, site))
                end
            else
                table.insert(locs, serialize_location(ab, site))
            end
        end
        local deities, religions = collect_known_deities_and_religions(site)
        return {
            site_id = site.id,
            count = #locs,
            retired_count = retired_count,
            locations = util.arr(locs),
            available_deities = util.arr(deities),
            available_religions = util.arr(religions),
        }
    end

    local loc_id = util.req_int(params, 'location_id')
    local ab = find_site_location(site, loc_id)
    local ltype = df.abstract_building_type[ab:getType()] or tostring(ab:getType())

    if action == 'retire' then
        if ab.flags.DOES_NOT_EXIST then
            util.fail('BLOCKED', ('Location #%d is already retired'):format(loc_id))
        end
        local active_occs = 0
        for _, o in ipairs(ab.occupations) do
            if o.unit_id >= 0 or o.histfig_id >= 0 then
                active_occs = active_occs + 1
            end
        end
        local active_zones = 0
        local c = ab:getContents()
        if c then
            for _, zid in ipairs(c.building_ids) do
                if df.building.find(zid) then
                    active_zones = active_zones + 1
                end
            end
        end
        if active_occs > 0 or active_zones > 0 then
            util.fail('BLOCKED', ('Cannot retire location #%d: %d active occupation(s) and %d attached zone(s) remain'):format(
                loc_id, active_occs, active_zones))
        end
        ab.flags.DOES_NOT_EXIST = true
        local world_occs = df.global.world.occupations.all
        for i = #world_occs - 1, 0, -1 do
            local o = world_occs[i]
            if o.site_id == ab.site_id and o.location_id == ab.id then
                world_occs:erase(i)
                o:delete()
            end
        end
        ab.occupations:resize(0)
        return {action = 'retire', location_id = loc_id, retired = true}
    end

    if ab.flags.DOES_NOT_EXIST then
        util.fail('BLOCKED', ('Location #%d is retired (DOES_NOT_EXIST) and cannot be modified'):format(loc_id))
    end

    if action == 'attach_zone' or action == 'detach_zone' then
        local zid = util.req_int(params, 'zone_id')
        local z = util.resolve_building(zid)
        if not df.building_civzonest:is_instance(z) then
            util.fail('INVALID_ARG', ('Building #%d is not an activity zone'):format(zid))
        end
        local c = ab:getContents()
        if not c then
            util.fail('BLOCKED', ('Location #%d (%s) has no contents struct'):format(loc_id, ltype))
        end
        if action == 'attach_zone' then
            if z.location_id >= 0 and z.location_id ~= ab.id then
                util.fail('BLOCKED', ('Zone #%d is already attached to location #%d; detach first'):format(zid, z.location_id))
            end
            local exists = false
            for _, existing_id in ipairs(c.building_ids) do
                if existing_id == z.id then exists = true break end
            end
            if not exists then
                c.building_ids:insert('#', z.id)
            end
            z.site_id = site.id
            z.location_id = ab.id
            z:uncategorize()
            z:categorize(true)
            return {action = 'attach_zone', location_id = ab.id, zone_id = z.id, location = serialize_location(ab, site)}
        else
            if z.location_id ~= ab.id then
                util.fail('BLOCKED', ('Zone #%d is not attached to location #%d'):format(zid, ab.id))
            end
            for i = #c.building_ids - 1, 0, -1 do
                if c.building_ids[i] == z.id then
                    c.building_ids:erase(i)
                end
            end
            z.location_id = -1
            z.site_id = -1
            z:uncategorize()
            z:categorize(true)
            return {action = 'detach_zone', location_id = ab.id, zone_id = z.id, location = serialize_location(ab, site)}
        end
    end

    if action == 'set' then
        local c = ab:getContents()
        local changed = {}

        if params.admission ~= nil then
            local adm = tostring(params.admission):lower()
            local flag_spec = ADMISSION_FLAGS[adm]
            if not flag_spec then
                util.fail('INVALID_ARG', 'admission must be visitors|residents|citizens|members')
            end
            for k, v in pairs(flag_spec) do
                ab.flags[k] = v
            end
            table.insert(changed, 'admission=' .. adm)
        end

        -- Temple dedication (deity_id, religion_id, or general/none)
        if params.deity_id ~= nil or params.religion_id ~= nil or params.general ~= nil or params.dedication ~= nil then
            if not df.abstract_building_templest:is_instance(ab) then
                util.fail('INVALID_ARG', ('Location #%d (%s) is not a TEMPLE'):format(loc_id, ltype))
            end
            if params.deity_id ~= nil and params.religion_id ~= nil then
                util.fail('INVALID_ARG', 'Specify either deity_id OR religion_id, not both')
            end
            if params.general == true or tostring(params.dedication or ''):lower() == 'none' or
               params.deity_id == -1 or params.religion_id == -1 then
                ab.deity_type = df.religious_practice_type.NONE
                ab.deity_data.Religion = -1
                table.insert(changed, 'dedication=NONE')
            elseif params.deity_id ~= nil then
                local did = util.req_int(params, 'deity_id')
                local dhf = df.historical_figure.find(did)
                if not dhf or not dhf.flags.deity then
                    util.fail('NOT_FOUND', ('Historical figure #%d is not a valid deity'):format(did))
                end
                ab.deity_type = df.religious_practice_type.WORSHIP_HFID
                ab.deity_data.Deity = did
                table.insert(changed, 'deity_id=' .. tostring(did))
            elseif params.religion_id ~= nil then
                local rid = util.req_int(params, 'religion_id')
                local rel = df.historical_entity.find(rid)
                if not rel or rel.type ~= df.historical_entity_type.Religion then
                    util.fail('NOT_FOUND', ('Entity #%d is not a valid Religion'):format(rid))
                end
                ab.deity_type = df.religious_practice_type.RELIGION_ENID
                ab.deity_data.Religion = rid
                table.insert(changed, 'religion_id=' .. tostring(rid))
            else
                util.fail('INVALID_ARG', 'Invalid Temple dedication parameters')
            end
        end

        -- Guildhall profession
        if params.profession ~= nil then
            if not df.abstract_building_guildhallst:is_instance(ab) then
                util.fail('INVALID_ARG', ('Location #%d (%s) is not a GUILDHALL'):format(loc_id, ltype))
            end
            local pname = util.req_str(params, 'profession'):upper()
            local pval = df.profession[pname]
            if pval == nil or pval == df.profession.NONE then
                util.fail('INVALID_ARG', ('Unknown guildhall profession "%s"'):format(pname))
            end
            c.profession = pval
            table.insert(changed, 'profession=' .. pname)
        end

        -- Tavern / Temple / Library supply targets
        if params.goblets ~= nil then
            if not df.abstract_building_inn_tavernst:is_instance(ab) then
                util.fail('INVALID_ARG', ('goblets target only applies to INN_TAVERN (got %s)'):format(ltype))
            end
            set_supply_target(c, 'goblets', util.req_int(params, 'goblets'))
            table.insert(changed, 'goblets')
        end
        if params.instruments ~= nil then
            if not (df.abstract_building_inn_tavernst:is_instance(ab) or df.abstract_building_templest:is_instance(ab)) then
                util.fail('INVALID_ARG', ('instruments target only applies to INN_TAVERN or TEMPLE (got %s)'):format(ltype))
            end
            set_supply_target(c, 'instruments', util.req_int(params, 'instruments'))
            table.insert(changed, 'instruments')
        end
        local paper_val = (params.paper ~= nil) and params.paper or params.writing_materials
        if paper_val ~= nil then
            if not df.abstract_building_libraryst:is_instance(ab) then
                util.fail('INVALID_ARG', ('paper/writing_materials target only applies to LIBRARY (got %s)'):format(ltype))
            end
            local p_int = tonumber(paper_val)
            if not p_int or math.floor(p_int) ~= p_int then
                util.fail('INVALID_ARG', 'paper/writing_materials must be an integer')
            end
            set_supply_target(c, 'paper', math.floor(p_int))
            table.insert(changed, 'paper')
        end
        local copies_val = (params.copies ~= nil) and params.copies or params.desired_copies
        if copies_val ~= nil then
            if not df.abstract_building_libraryst:is_instance(ab) then
                util.fail('INVALID_ARG', ('copies target only applies to LIBRARY (got %s)'):format(ltype))
            end
            local cp_int = tonumber(copies_val)
            if not cp_int or math.floor(cp_int) ~= cp_int or cp_int < 0 then
                util.fail('INVALID_ARG', 'copies must be a non-negative integer')
            end
            c.desired_copies = math.floor(cp_int)
            table.insert(changed, 'desired_copies')
        end

        -- Hospital supply targets (item counts scaled by DF's native physical item dimensions)
        local hosp_specs = {
            {param = 'splints',  raw_param = nil,          field = 'splints'},
            {param = 'crutches', raw_param = nil,          field = 'crutches'},
            {param = 'buckets',  raw_param = nil,          field = 'buckets'},
            {param = 'thread',   raw_param = 'thread_raw', field = 'thread'},
            {param = 'cloth',    raw_param = 'cloth_raw',  field = 'cloth'},
            {param = 'plaster',  raw_param = 'powder_raw', field = 'powder', alias = 'powder'},
            {param = 'soap',     raw_param = 'soap_raw',   field = 'soap'},
        }
        for _, hs in ipairs(hosp_specs) do
            local item_v = params[hs.param]
            if item_v == nil and hs.alias then item_v = params[hs.alias] end
            local raw_v = hs.raw_param and params[hs.raw_param] or nil
            if item_v ~= nil or raw_v ~= nil then
                if not df.abstract_building_hospitalst:is_instance(ab) then
                    util.fail('INVALID_ARG', ('Hospital supply "%s" only applies to HOSPITAL (got %s)'):format(hs.param, ltype))
                end
                if item_v ~= nil and raw_v ~= nil then
                    util.fail('INVALID_ARG', ('Specify either "%s" or "%s", not both'):format(hs.param, hs.raw_param))
                end
                local val
                if raw_v ~= nil then
                    val = util.req_int(params, hs.raw_param)
                else
                    local iv = tonumber(item_v)
                    if not iv or math.floor(iv) ~= iv then
                        util.fail('INVALID_ARG', ('"%s" must be an integer item count'):format(hs.param))
                    end
                    val = math.floor(iv) * HOSPITAL_UNIT_SIZES[hs.field]
                end
                set_supply_target(c, hs.field, val)
                table.insert(changed, hs.param)
            end
        end

        if #changed == 0 then
            util.fail('INVALID_ARG', 'location_config action="set" requires at least one parameter to update')
        end
        return {
            action = 'set',
            location_id = ab.id,
            changed = util.arr(changed),
            location = serialize_location(ab, site),
        }
    end

    if action == 'assign_occupation' or action == 'unassign_occupation' then
        local occ_str = util.req_str(params, 'occupation'):upper()
        local allowed = VALID_OCCUPATIONS_BY_LOC[ltype]
        if not allowed or not allowed[occ_str] then
            local valid_list = {}
            if allowed then
                for k in pairs(allowed) do table.insert(valid_list, k) end
                table.sort(valid_list)
            end
            util.fail('INVALID_ARG', ('Occupation "%s" is not valid for location type %s (valid: %s)'):format(
                occ_str, ltype, #valid_list > 0 and table.concat(valid_list, ', ') or 'none'))
        end

        -- Path A: Temple Clergy (PRIEST / HIGH_PRIEST on Religion historical_entity)
        if occ_str == 'PRIEST' or occ_str == 'HIGH_PRIEST' then
            if ab.deity_type ~= df.religious_practice_type.RELIGION_ENID then
                util.fail('BLOCKED', ('Temple #%d must be dedicated to a Religion entity (religion_id) to appoint %s'):format(
                    loc_id, occ_str))
            end
            local rel_ent = df.historical_entity.find(ab.deity_data.Religion)
            if not rel_ent or rel_ent.type ~= df.historical_entity_type.Religion then
                util.fail('NOT_FOUND', ('Dedicated Religion entity #%d not found'):format(ab.deity_data.Religion))
            end
            local pos_def = nil
            for _, p in ipairs(rel_ent.positions.own) do
                if p.code == occ_str then
                    pos_def = p
                    break
                end
            end
            if not pos_def then
                local have = {}
                for _, p in ipairs(rel_ent.positions.own) do table.insert(have, p.code) end
                util.fail('BLOCKED', ('Religion "%s" (#%d) has no %s position (available: %s)'):format(
                    util.readable_name(rel_ent.name, false), rel_ent.id, occ_str,
                    #have > 0 and table.concat(have, ', ') or 'none'))
            end

            local uid = util.req_int(params, 'unit_id')
            local u = util.resolve_unit(uid)
            if u.hist_figure_id < 0 then
                util.fail('INVALID_ARG', ('Unit #%d has no historical figure ID'):format(uid))
            end

            if action == 'assign_occupation' then
                if dfhack.units.isDead(u) or not dfhack.units.isAdult(u) then
                    util.fail('INVALID_ARG', ('Unit #%d must be a living adult'):format(uid))
                end
                if not (dfhack.units.isCitizen(u) or dfhack.units.isResident(u)) then
                    util.fail('BLOCKED', ('Unit #%d is not a citizen or resident of the fortress'):format(uid))
                end
                if not unit_worships_religion(u, rel_ent) then
                    util.fail('BLOCKED', ('Unit #%d (%s) is neither a member of "%s" nor a worshipper of its deity'):format(
                        uid, util.visible_unit_name(u), util.readable_name(rel_ent.name, false)))
                end

                local target_asg = nil
                for _, a in ipairs(rel_ent.positions.assignments) do
                    if a.position_id == pos_def.id and a.st_id == site.id and
                       (a.ab_id == ab.id or a.ab_id == -1) and
                       (a.histfig == u.hist_figure_id or a.histfig < 0) then
                        target_asg = a
                        break
                    end
                end
                if not target_asg then
                    target_asg = df.entity_position_assignment:new()
                    target_asg.id = rel_ent.positions.next_assignment_id
                    rel_ent.positions.next_assignment_id = rel_ent.positions.next_assignment_id + 1
                    target_asg.position_id = pos_def.id
                    target_asg.histfig = -1
                    target_asg.histfig2 = -1
                    target_asg.squad_id = -1
                    target_asg.assigned_army_controller_id = -1
                    target_asg.st_id = site.id
                    target_asg.ab_id = ab.id
                    target_asg.vassal_of_entity_id = -1
                    target_asg.vassal_of_position_profile_id = -1
                    rel_ent.positions.assignments:insert('#', target_asg)
                else
                    target_asg.ab_id = ab.id
                end
                register_entity_position_assignment(rel_ent, pos_def, target_asg, u.hist_figure_id)
                return {
                    action = 'assign_occupation',
                    kind = 'clergy_position',
                    location_id = ab.id,
                    religion_id = rel_ent.id,
                    role = occ_str,
                    assignment_id = target_asg.id,
                    unit_id = u.id,
                    unit_name = util.visible_unit_name(u),
                    location = serialize_location(ab, site),
                }
            else
                local removed_aid = nil
                for i = #rel_ent.positions.assignments - 1, 0, -1 do
                    local a = rel_ent.positions.assignments[i]
                    if a.position_id == pos_def.id and a.histfig == u.hist_figure_id and
                       (a.st_id == site.id or a.ab_id == ab.id) then
                        removed_aid = a.id
                        detach_hf_position_link(a.histfig, rel_ent.id, a.id)
                        a.histfig = -1
                        -- Clean up empty site-bound assignment from assignments_by_type & assignments
                        for _, vec in ipairs(rel_ent.assignments_by_type) do
                            for j = #vec - 1, 0, -1 do
                                if vec[j].id == a.id then vec:erase(j) end
                            end
                        end
                        rel_ent.positions.assignments:erase(i)
                        a:delete()
                        break
                    end
                end
                if removed_aid == nil then
                    util.fail('NOT_FOUND', ('Unit #%d does not hold %s at temple #%d'):format(uid, occ_str, ab.id))
                end
                return {
                    action = 'unassign_occupation',
                    kind = 'clergy_position',
                    location_id = ab.id,
                    religion_id = rel_ent.id,
                    role = occ_str,
                    removed_assignment_id = removed_aid,
                    unit_id = u.id,
                    location = serialize_location(ab, site),
                }
            end
        end

        -- Path B: Standard df.occupation (TAVERN_KEEPER, PERFORMER, SCHOLAR, SCRIBE, MERCENARY, etc.)
        local occ_enum = df.occupation_type[occ_str]
        if occ_enum == nil then
            util.fail('INVALID_ARG', ('Unknown df.occupation_type "%s"'):format(occ_str))
        end

        if action == 'assign_occupation' then
            local uid = util.req_int(params, 'unit_id')
            local u = util.resolve_unit(uid)
            if dfhack.units.isDead(u) or not dfhack.units.isAdult(u) then
                util.fail('INVALID_ARG', ('Unit #%d must be a living adult'):format(uid))
            end
            if not (dfhack.units.isCitizen(u) or dfhack.units.isResident(u)) then
                util.fail('BLOCKED', ('Unit #%d is not a citizen or resident of the fortress'):format(uid))
            end
            if u.hist_figure_id < 0 then
                util.fail('INVALID_ARG', ('Unit #%d has no historical figure ID'):format(uid))
            end

            -- Check idempotency: already holding this exact occupation at this location
            for _, o in ipairs(ab.occupations) do
                if o.type == occ_enum and o.unit_id == u.id then
                    return {
                        action = 'assign_occupation',
                        already_assigned = true,
                        occupation_id = o.id,
                        occupation = occ_str,
                        location_id = ab.id,
                        unit_id = u.id,
                        unit_name = util.visible_unit_name(u),
                    }
                end
            end

            -- Reuse a vacant slot of the same occupation type if available, else create a new occupation
            local occ = nil
            for _, o in ipairs(ab.occupations) do
                if o.type == occ_enum and o.unit_id == -1 and o.histfig_id == -1 then
                    occ = o
                    break
                end
            end
            if not occ then
                occ = df.occupation:new()
                occ.id = df.global.occupation_next_id
                df.global.occupation_next_id = df.global.occupation_next_id + 1
                occ.type = occ_enum
                occ.location_id = ab.id
                occ.site_id = site.id
                occ.group_id = fort_ent.id
                occ.unit_id = -1
                occ.histfig_id = -1
                df.global.world.occupations.all:insert('#', occ)
                ab.occupations:insert('#', occ)
            end

            occ.unit_id = u.id
            occ.histfig_id = u.hist_figure_id
            occ.group_id = fort_ent.id

            local has_on_unit = false
            for _, uo in ipairs(u.occupations) do
                if uo.id == occ.id then has_on_unit = true break end
            end
            if not has_on_unit then
                u.occupations:insert('#', occ)
            end

            return {
                action = 'assign_occupation',
                already_assigned = false,
                occupation_id = occ.id,
                occupation = occ_str,
                location_id = ab.id,
                unit_id = u.id,
                unit_name = util.visible_unit_name(u),
                location = serialize_location(ab, site),
            }
        else
            local target_occ_id = params.occupation_id and util.req_int(params, 'occupation_id') or nil
            local target_uid = params.unit_id and util.req_int(params, 'unit_id') or nil
            if target_occ_id == nil and target_uid == nil then
                util.fail('INVALID_ARG', 'unassign_occupation requires unit_id or occupation_id')
            end
            local keep_slot = (params.keep_slot == true)

            local found_idx, found_occ = nil, nil
            for i = 0, #ab.occupations - 1 do
                local o = ab.occupations[i]
                local match_id = (target_occ_id ~= nil and o.id == target_occ_id)
                local match_u = (target_uid ~= nil and o.type == occ_enum and o.unit_id == target_uid)
                if match_id or match_u then
                    found_idx, found_occ = i, o
                    break
                end
            end
            if not found_occ then
                util.fail('NOT_FOUND', ('Matching %s occupation not found on location #%d'):format(occ_str, ab.id))
            end

            local detached_uid = found_occ.unit_id
            if detached_uid >= 0 then
                local u = df.unit.find(detached_uid)
                if u then
                    for j = #u.occupations - 1, 0, -1 do
                        if u.occupations[j].id == found_occ.id then
                            u.occupations:erase(j)
                        end
                    end
                end
            end

            local oid = found_occ.id
            if keep_slot then
                found_occ.unit_id = -1
                found_occ.histfig_id = -1
            else
                ab.occupations:erase(found_idx)
                local woccs = df.global.world.occupations.all
                for j = #woccs - 1, 0, -1 do
                    if woccs[j].id == oid then
                        woccs:erase(j)
                        break
                    end
                end
                found_occ:delete()
            end

            return {
                action = 'unassign_occupation',
                occupation_id = oid,
                occupation = occ_str,
                location_id = ab.id,
                unit_id = (detached_uid >= 0) and detached_uid or nil,
                slot_removed = not keep_slot,
                location = serialize_location(ab, site),
            }
        end
    end

    util.fail('INVALID_ARG', 'location_config action must be list|set|assign_occupation|unassign_occupation|attach_zone|detach_zone|retire')
end

--------------------------------------------------------------------------------
-- 2. ARCHITECTURE CONTROLS: DOORS, HATCHES, CAGES, CHAINS (building_toggle)
--------------------------------------------------------------------------------

local function serialize_door_or_hatch(b)
    local btype = df.building_type[b:getType()] or tostring(b:getType())
    return {
        building_id = b.id,
        type = btype,
        pos = {x = b.x1, y = b.y1, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        forbid_passage = not not b.door_flags.forbidden,
        closed = not not b.door_flags.closed,
        operated_by_mechanisms = not not b.door_flags.operated_by_mechanisms,
        taken_by_invaders = not not b.door_flags.taken_by_invaders,
        used_by_intruder = not not b.door_flags.used_by_intruder,
    }
end

local function serialize_cage(b)
    local assigned = {}
    for _, uid in ipairs(b.assigned_units) do
        local u = df.unit.find(uid)
        table.insert(assigned, {
            unit_id = uid,
            name = u and util.visible_unit_name(u) or tostring(uid),
        })
    end
    local occupants = {}
    local ok_occ, occ_units = pcall(dfhack.buildings.getCageOccupants, b)
    if ok_occ and occ_units then
        for _, u in ipairs(occ_units) do
            table.insert(occupants, {
                unit_id = u.id,
                name = util.visible_unit_name(u),
            })
        end
    end
    return {
        building_id = b.id,
        type = 'Cage',
        pos = {x = b.x1, y = b.y1, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        in_dungeon = is_building_in_dungeon(b),
        triggered = not not b.cage_flags.triggered,
        assigned_units = util.arr(assigned),
        occupants = util.arr(occupants),
    }
end

local function serialize_chain(b)
    return {
        building_id = b.id,
        type = 'Chain',
        pos = {x = b.x1, y = b.y1, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        in_dungeon = is_building_in_dungeon(b),
        assigned_unit_id = b.assigned and b.assigned.id or nil,
        assigned_unit_name = b.assigned and util.visible_unit_name(b.assigned) or nil,
        chained_unit_id = b.chained and b.chained.id or nil,
        chained_unit_name = b.chained and util.visible_unit_name(b.chained) or nil,
    }
end

function assign_cage(params)
    params = params or {}
    local cage_id = (params.cage_id ~= nil) and util.req_int(params, 'cage_id') or util.req_int(params, 'building_id')
    local b = util.resolve_building(cage_id)
    if not df.building_cagest:is_instance(b) then
        util.fail('INVALID_ARG', ('Building #%d is not a built Cage'):format(cage_id))
    end
    if b:getBuildStage() ~= b:getMaxBuildStage() then
        util.fail('BLOCKED', ('Cage #%d is not yet constructed'):format(cage_id))
    end
    if is_building_in_dungeon(b) then
        util.fail('BLOCKED', ('Cage #%d is inside a Dungeon zone (managed by Justice, cannot assign animals manually)'):format(cage_id))
    end

    local unassign = (params.unassign == true) or (tostring(params.action or ''):lower() == 'unassign_cage')
    if unassign then
        if params.clear_all == true then
            local cleared = #b.assigned_units
            b.assigned_units:resize(0)
            return {action = 'unassign_cage', cage_id = b.id, cleared_count = cleared, cage = serialize_cage(b)}
        end
        local uid = util.req_int(params, 'unit_id')
        local removed = false
        for i = #b.assigned_units - 1, 0, -1 do
            if b.assigned_units[i] == uid then
                b.assigned_units:erase(i)
                removed = true
            end
        end
        if not removed then
            util.fail('NOT_FOUND', ('Unit #%d is not assigned to cage #%d'):format(uid, b.id))
        end
        return {action = 'unassign_cage', cage_id = b.id, unit_id = uid, cage = serialize_cage(b)}
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if dfhack.units.isDead(u) or not dfhack.units.isActive(u) then
        util.fail('INVALID_ARG', ('Unit #%d is not active/alive'):format(uid))
    end
    if dfhack.units.isCitizen(u) then
        util.fail('BLOCKED', ('Unit #%d is a citizen and cannot be assigned to a non-dungeon cage'):format(uid))
    end
    if dfhack.units.isPet(u) then
        util.fail('BLOCKED', ('Unit #%d is an owned pet; its owner would immediately release it from a cage'):format(uid))
    end
    local caged = dfhack.units.getGeneralRef(u, df.general_ref_type.CONTAINED_IN_ITEM) ~= nil
    if not (caged or (dfhack.units.isAnimal(u) and dfhack.units.isFortControlled(u))) then
        util.fail('BLOCKED', ('Unit #%d must be a fort-controlled animal or an already-caged creature'):format(uid))
    end

    detach_unit_assignments(u)
    local exists = false
    for _, existing_uid in ipairs(b.assigned_units) do
        if existing_uid == u.id then exists = true break end
    end
    if not exists then
        b.assigned_units:insert('#', u.id)
    end
    return {
        action = 'assign_cage',
        cage_id = b.id,
        unit_id = u.id,
        unit_name = util.visible_unit_name(u),
        cage = serialize_cage(b),
    }
end

function assign_chain(params)
    params = params or {}
    local chain_id = (params.chain_id ~= nil) and util.req_int(params, 'chain_id') or util.req_int(params, 'building_id')
    local b = util.resolve_building(chain_id)
    if not df.building_chainst:is_instance(b) then
        util.fail('INVALID_ARG', ('Building #%d is not a built Chain/Restraint'):format(chain_id))
    end
    if b:getBuildStage() ~= b:getMaxBuildStage() then
        util.fail('BLOCKED', ('Chain/Restraint #%d is not yet constructed'):format(chain_id))
    end
    if is_building_in_dungeon(b) then
        util.fail('BLOCKED', ('Chain/Restraint #%d is inside a Dungeon zone (managed by Justice, cannot assign animals manually)'):format(chain_id))
    end

    local unassign = (params.unassign == true) or (tostring(params.action or ''):lower() == 'unassign_chain')
    if unassign then
        local prev_id = b.assigned and b.assigned.id or nil
        b.assigned = nil
        return {
            action = 'unassign_chain',
            chain_id = b.id,
            previous_unit_id = prev_id,
            chain = serialize_chain(b),
        }
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if dfhack.units.isDead(u) or not dfhack.units.isActive(u) then
        util.fail('INVALID_ARG', ('Unit #%d is not active/alive'):format(uid))
    end
    if dfhack.units.isCitizen(u) then
        util.fail('BLOCKED', ('Unit #%d is a citizen and cannot be assigned to a non-dungeon restraint'):format(uid))
    end
    if dfhack.units.isPet(u) then
        util.fail('BLOCKED', ('Unit #%d is an owned pet; its owner would immediately untie it'):format(uid))
    end
    if not (dfhack.units.isAnimal(u) and dfhack.units.isFortControlled(u) and dfhack.units.isTame(u)) then
        util.fail('BLOCKED', ('Unit #%d must be a tame fort-controlled animal to assign to a restraint'):format(uid))
    end

    detach_unit_assignments(u)
    local displaced_id = (b.assigned and b.assigned ~= u) and b.assigned.id or nil
    b.assigned = u
    return {
        action = 'assign_chain',
        chain_id = b.id,
        unit_id = u.id,
        unit_name = util.visible_unit_name(u),
        displaced_unit_id = displaced_id,
        chain = serialize_chain(b),
    }
end

function building_toggle(params)
    params = params or {}
    local action = (params.action or ''):lower()

    if action == 'list' then
        local kind = (params.kind or 'all'):lower()
        local out = {}
        if kind == 'door' or kind == 'all' then
            local list = {}
            for _, d in ipairs(df.global.world.buildings.other.DOOR) do
                table.insert(list, serialize_door_or_hatch(d))
            end
            out.doors = util.arr(list)
        end
        if kind == 'hatch' or kind == 'all' then
            local list = {}
            for _, h in ipairs(df.global.world.buildings.other.HATCH) do
                table.insert(list, serialize_door_or_hatch(h))
            end
            out.hatches = util.arr(list)
        end
        if kind == 'cage' or kind == 'all' then
            local list = {}
            for _, c in ipairs(df.global.world.buildings.other.CAGE) do
                table.insert(list, serialize_cage(c))
            end
            out.cages = util.arr(list)
        end
        if kind == 'chain' or kind == 'all' then
            local list = {}
            for _, ch in ipairs(df.global.world.buildings.other.CHAIN) do
                table.insert(list, serialize_chain(ch))
            end
            out.chains = util.arr(list)
        end
        if next(out) == nil then
            util.fail('INVALID_ARG', 'building_toggle list kind must be door|hatch|cage|chain|all')
        end
        return out
    end

    if action == 'assign_cage' or action == 'unassign_cage' then
        return assign_cage(params)
    end
    if action == 'assign_chain' or action == 'unassign_chain' then
        return assign_chain(params)
    end

    -- Door / Hatch toggle or building inspection
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)

    if df.building_doorst:is_instance(b) or df.building_hatchst:is_instance(b) then
        if b:getBuildStage() ~= b:getMaxBuildStage() then
            util.fail('BLOCKED', ('Building #%d is not yet constructed'):format(bid))
        end
        -- DF v50+/v53 removed pet_passable and internal door flags (verified on live DF v53.18).
        if params.pet_passable ~= nil then
            util.fail('UNSUPPORTED_IN_V53',
                'Dwarf Fortress v50+/v53 removed the door "pet_passable" flag (use Pen/Pasture zones, Restraints, or raised Drawbridges to control pets)')
        end
        if params.internal ~= nil then
            util.fail('UNSUPPORTED_IN_V53',
                'Dwarf Fortress v50+/v53 removed the door "internal" flag (rooms are defined by painted Activity Zones, not door boundaries)')
        end

        local forbid_val = params.forbid_passage
        if forbid_val == nil then forbid_val = params.forbidden end
        if forbid_val == nil then forbid_val = params.lock end

        if forbid_val ~= nil then
            if type(forbid_val) ~= 'boolean' then
                util.fail('INVALID_ARG', 'forbid_passage/forbidden/lock must be a boolean')
            end
            b.door_flags.forbidden = forbid_val
        elseif action ~= 'inspect' and action ~= 'status' then
            util.fail('INVALID_ARG', 'building_toggle on a Door/Hatch requires forbid_passage (boolean) or action="inspect"')
        end
        return serialize_door_or_hatch(b)
    elseif df.building_cagest:is_instance(b) then
        if action == 'inspect' or action == 'status' or (params.unit_id == nil and params.clear_all == nil) then
            return serialize_cage(b)
        end
        return assign_cage(params)
    elseif df.building_chainst:is_instance(b) then
        if action == 'inspect' or action == 'status' or (params.unit_id == nil and params.unassign ~= true) then
            return serialize_chain(b)
        end
        return assign_chain(params)
    else
        util.fail('INVALID_ARG', ('Building #%d (%s) is not a Door, Hatch, Cage, or Chain'):format(
            bid, df.building_type[b:getType()] or tostring(b:getType())))
    end
end

--------------------------------------------------------------------------------
-- 3. PIT / POND ZONES (assign_pit) & ACTIVITY ZONE CONFIG (zone_config)
--------------------------------------------------------------------------------

local function serialize_pit_zone(z)
    local assigned = {}
    for _, uid in ipairs(z.assigned_units) do
        local u = df.unit.find(uid)
        local cr = u and df.creature_raw.find(u.race) or nil
        table.insert(assigned, {
            unit_id = uid,
            name = u and util.visible_unit_name(u) or tostring(uid),
            race = cr and cr.creature_id or nil,
            caged = u and (not not u.flags1.caged) or nil,
        })
    end
    return {
        zone_id = z.id,
        name = util.utf8(z.name),
        pos = {x = z.x1, y = z.y1, z = z.z},
        w = z.x2 - z.x1 + 1,
        h = z.y2 - z.y1 + 1,
        active = not not z.spec_sub_flag.active,
        is_pond = not not z.zone_settings.pond.flag.keep_filled,
        fill_water = not not z.zone_settings.pond.flag.keep_filled,
        check_occupants = not not z.zone_settings.pond.flag.check_occupants,
        assigned_count = #assigned,
        assigned_units = util.arr(assigned),
    }
end

local function is_pittable_unit(u)
    if not u or dfhack.units.isDead(u) or not dfhack.units.isActive(u) then return false end
    if dfhack.units.isCitizen(u) then return false end
    local caged = dfhack.units.getGeneralRef(u, df.general_ref_type.CONTAINED_IN_ITEM) ~= nil
    if caged then
        return util.unit_visible(u)
    end
    return dfhack.units.isAnimal(u) and dfhack.units.isFortControlled(u) and
           not dfhack.units.isMerchant(u) and not dfhack.units.isForest(u)
end

function assign_pit(params)
    params = params or {}
    local action = (params.action or ''):lower()

    if action == 'list' or (action == '' and params.zone_id == nil) then
        local pits = {}
        for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
            if z.type == df.civzone_type.Pond then
                table.insert(pits, serialize_pit_zone(z))
            end
        end
        local caged_eligible = {}
        for _, u in ipairs(df.global.world.units.active) do
            if not dfhack.units.isDead(u) and not dfhack.units.isCitizen(u) and
               dfhack.units.getGeneralRef(u, df.general_ref_type.CONTAINED_IN_ITEM) ~= nil and
               util.unit_visible(u) then
                local cr = df.creature_raw.find(u.race)
                local assigned_ref = dfhack.units.getGeneralRef(u, df.general_ref_type.BUILDING_CIVZONE_ASSIGNED)
                table.insert(caged_eligible, {
                    unit_id = u.id,
                    name = util.visible_unit_name(u),
                    race = cr and cr.creature_id or tostring(u.race),
                    hostile = util.is_visible_threat(u),
                    tame = dfhack.units.isTame(u),
                    assigned_zone_id = assigned_ref and assigned_ref.building_id or nil,
                })
            end
        end
        return {
            pits_count = #pits,
            pits = util.arr(pits),
            caged_creatures_count = #caged_eligible,
            caged_creatures = util.arr(caged_eligible),
        }
    end

    local zid = util.req_int(params, 'zone_id')
    local z = util.resolve_building(zid)
    if not df.building_civzonest:is_instance(z) or z.type ~= df.civzone_type.Pond then
        util.fail('INVALID_ARG', ('Building #%d is not a Pit/Pond zone'):format(zid))
    end

    -- Configure Pit/Pond flags if requested
    local pond_flag = nil
    if params.is_pond ~= nil and params.fill_water ~= nil and (not not params.is_pond) ~= (not not params.fill_water) then
        util.fail('INVALID_ARG', 'Conflicting is_pond and fill_water values')
    end
    if params.is_pond ~= nil then
        pond_flag = req_bool(params, 'is_pond')
    elseif params.fill_water ~= nil then
        pond_flag = req_bool(params, 'fill_water')
    end
    if pond_flag ~= nil then
        z.zone_settings.pond.flag.keep_filled = pond_flag
    end
    if params.active ~= nil then
        z.spec_sub_flag.active = req_bool(params, 'active')
    end

    if action == 'configure' or (action == '' and params.unit_id == nil and params.unit_ids == nil and params.filter == nil) then
        if pond_flag == nil and params.active == nil and action ~= 'status' and action ~= 'inspect' then
            util.fail('INVALID_ARG', 'assign_pit requires unit_id/unit_ids/filter or is_pond/fill_water/active')
        end
        return serialize_pit_zone(z)
    end

    if action == 'unassign' then
        local removed = {}
        if params.clear_all == true then
            for i = #z.assigned_units - 1, 0, -1 do
                local uid = z.assigned_units[i]
                local u = df.unit.find(uid)
                if u then
                    for r = #u.general_refs - 1, 0, -1 do
                        local ref = u.general_refs[r]
                        if df.general_ref_building_civzone_assignedst:is_instance(ref) and ref.building_id == z.id then
                            u.general_refs:erase(r)
                            ref:delete()
                        end
                    end
                end
                z.assigned_units:erase(i)
                table.insert(removed, uid)
            end
            return {action = 'unassign', zone_id = z.id, removed_unit_ids = util.arr(removed), pit = serialize_pit_zone(z)}
        end
        local uids = {}
        if params.unit_id ~= nil then table.insert(uids, util.req_int(params, 'unit_id')) end
        if type(params.unit_ids) == 'table' then
            for _, v in ipairs(params.unit_ids) do table.insert(uids, math.floor(tonumber(v))) end
        end
        if #uids == 0 then
            util.fail('INVALID_ARG', 'assign_pit unassign requires unit_id, unit_ids, or clear_all=true')
        end
        for _, uid in ipairs(uids) do
            local u = df.unit.find(uid)
            if u then
                for r = #u.general_refs - 1, 0, -1 do
                    local ref = u.general_refs[r]
                    if df.general_ref_building_civzone_assignedst:is_instance(ref) and ref.building_id == z.id then
                        u.general_refs:erase(r)
                        ref:delete()
                    end
                end
            end
            if utils.erase_sorted(z.assigned_units, uid) then
                table.insert(removed, uid)
            end
        end
        return {action = 'unassign', zone_id = z.id, removed_unit_ids = util.arr(removed), pit = serialize_pit_zone(z)}
    end

    if action ~= '' and action ~= 'assign' then
        util.fail('INVALID_ARG', 'assign_pit action must be list|configure|assign|unassign')
    end

    -- Collect target units to pit
    local targets = {}
    if params.unit_id ~= nil then
        table.insert(targets, util.resolve_unit(util.req_int(params, 'unit_id')))
    end
    if type(params.unit_ids) == 'table' then
        for _, raw_id in ipairs(params.unit_ids) do
            local uid = tonumber(raw_id)
            if not uid or math.floor(uid) ~= uid then
                util.fail('INVALID_ARG', 'unit_ids must contain integers')
            end
            table.insert(targets, util.resolve_unit(math.floor(uid)))
        end
    end
    if params.filter ~= nil then
        local flt = tostring(params.filter):lower()
        for _, u in ipairs(df.global.world.units.active) do
            if is_pittable_unit(u) and dfhack.units.getGeneralRef(u, df.general_ref_type.CONTAINED_IN_ITEM) ~= nil then
                local match = false
                if flt == 'caged_hostiles' then
                    match = util.is_visible_threat(u)
                elseif flt == 'caged_wild' then
                    match = (not dfhack.units.isTame(u)) and (not util.is_visible_threat(u))
                elseif flt == 'caged_all' or flt == 'all_caged' then
                    match = true
                else
                    util.fail('INVALID_ARG', 'assign_pit filter must be caged_hostiles|caged_wild|caged_all')
                end
                if match then table.insert(targets, u) end
            end
        end
    end

    -- Validate all targets Fail-Fast before mutating
    for _, u in ipairs(targets) do
        if not is_pittable_unit(u) then
            util.fail('BLOCKED', ('Unit #%d (%s) cannot be assigned to a pit (must be alive non-citizen caged creature or fort-controlled animal)'):format(
                u.id, util.visible_unit_name(u)))
        end
    end

    local assigned = {}
    for _, u in ipairs(targets) do
        detach_unit_assignments(u)
        local ref = df.new(df.general_ref_building_civzone_assignedst)
        ref.building_id = z.id
        u.general_refs:insert('#', ref)
        utils.insert_sorted(z.assigned_units, u.id)
        table.insert(assigned, {
            unit_id = u.id,
            name = util.visible_unit_name(u),
            caged = not not u.flags1.caged,
        })
    end
    if #assigned > 0 then
        z.zone_settings.pond.flag.check_occupants = true
    end

    return {
        action = 'assign',
        zone_id = z.id,
        assigned_count = #assigned,
        assigned = util.arr(assigned),
        pit = serialize_pit_zone(z),
    }
end

-- Bonus discovered gap: native configuration for Tomb, PlantGathering, ArcheryRange,
-- Barracks (squad_room_info), zone active/suspend toggle, and unassign_owner.
local function serialize_zone_cfg(z)
    local ztype = df.civzone_type[z.type] or tostring(z.type)
    local out = {
        zone_id = z.id,
        type = ztype,
        name = util.utf8(z.name),
        pos = {x = z.x1, y = z.y1, z = z.z},
        w = z.x2 - z.x1 + 1,
        h = z.y2 - z.y1 + 1,
        active = not not z.spec_sub_flag.active,
        assigned_unit_id = (z.assigned_unit_id >= 0) and z.assigned_unit_id or nil,
        location_id = (z.location_id >= 0) and z.location_id or nil,
    }
    if z.type == df.civzone_type.Tomb then
        out.tomb = {
            allow_citizens = not z.zone_settings.tomb.flags.no_citizens,
            allow_pets = not z.zone_settings.tomb.flags.no_pets,
        }
    elseif z.type == df.civzone_type.PlantGathering then
        out.gather = {
            pick_trees = not not z.zone_settings.gather.flags.pick_trees,
            pick_shrubs = not not z.zone_settings.gather.flags.pick_shrubs,
            gather_fallen = not not z.zone_settings.gather.flags.gather_fallen,
        }
    elseif z.type == df.civzone_type.ArcheryRange then
        out.archery = {
            dir_x = z.zone_settings.archery.dir_x,
            dir_y = z.zone_settings.archery.dir_y,
        }
    elseif z.type == df.civzone_type.Pond then
        out.pond = {
            is_pond = not not z.zone_settings.pond.flag.keep_filled,
            check_occupants = not not z.zone_settings.pond.flag.check_occupants,
        }
    elseif z.type == df.civzone_type.Barracks then
        local sqs = {}
        for _, sri in ipairs(z.squad_room_info) do
            table.insert(sqs, {
                squad_id = sri.squad_id,
                squad_name = util.utf8(dfhack.military.getSquadName(sri.squad_id)),
                train = not not sri.mode.train,
                sleep = not not sri.mode.sleep,
                indiv_eq = not not sri.mode.indiv_eq,
                squad_eq = not not sri.mode.squad_eq,
            })
        end
        out.barracks_squads = util.arr(sqs)
    end
    return out
end

function zone_config(params)
    params = params or {}
    if tostring(params.action or ''):lower() == 'list' then
        local out = {}
        local filter_type = params.type and tostring(params.type):lower() or nil
        for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
            local zt = (df.civzone_type[z.type] or tostring(z.type)):lower()
            if not filter_type or zt == filter_type then
                table.insert(out, serialize_zone_cfg(z))
            end
        end
        return {count = #out, zones = util.arr(out)}
    end

    local zid = util.req_int(params, 'zone_id')
    local z = util.resolve_building(zid)
    if not df.building_civzonest:is_instance(z) then
        util.fail('INVALID_ARG', ('Building #%d is not an activity zone'):format(zid))
    end
    local ztype = df.civzone_type[z.type] or tostring(z.type)

    if params.active ~= nil then
        z.spec_sub_flag.active = req_bool(params, 'active')
    end
    if params.unassign_owner == true then
        dfhack.buildings.setOwner(z, nil)
    end

    -- Tomb settings
    if params.allow_citizens ~= nil or params.allow_pets ~= nil then
        if z.type ~= df.civzone_type.Tomb then
            util.fail('INVALID_ARG', ('allow_citizens/allow_pets only apply to Tomb zones (got %s)'):format(ztype))
        end
        if params.allow_citizens ~= nil then
            z.zone_settings.tomb.flags.no_citizens = not req_bool(params, 'allow_citizens')
        end
        if params.allow_pets ~= nil then
            z.zone_settings.tomb.flags.no_pets = not req_bool(params, 'allow_pets')
        end
    end

    -- PlantGathering settings
    if params.pick_trees ~= nil or params.pick_shrubs ~= nil or params.gather_fallen ~= nil then
        if z.type ~= df.civzone_type.PlantGathering then
            util.fail('INVALID_ARG', ('pick_trees/pick_shrubs/gather_fallen only apply to PlantGathering zones (got %s)'):format(ztype))
        end
        if params.pick_trees ~= nil then z.zone_settings.gather.flags.pick_trees = req_bool(params, 'pick_trees') end
        if params.pick_shrubs ~= nil then z.zone_settings.gather.flags.pick_shrubs = req_bool(params, 'pick_shrubs') end
        if params.gather_fallen ~= nil then z.zone_settings.gather.flags.gather_fallen = req_bool(params, 'gather_fallen') end
    end

    -- ArcheryRange shooting direction
    if params.shoot_from ~= nil then
        if z.type ~= df.civzone_type.ArcheryRange then
            util.fail('INVALID_ARG', ('shoot_from only applies to ArcheryRange zones (got %s)'):format(ztype))
        end
        local dir = tostring(params.shoot_from):lower()
        if dir == 'west' or dir == 'left' then
            z.zone_settings.archery.dir_x = 1; z.zone_settings.archery.dir_y = 0
        elseif dir == 'east' or dir == 'right' then
            z.zone_settings.archery.dir_x = -1; z.zone_settings.archery.dir_y = 0
        elseif dir == 'north' or dir == 'top' then
            z.zone_settings.archery.dir_x = 0; z.zone_settings.archery.dir_y = 1
        elseif dir == 'south' or dir == 'bottom' then
            z.zone_settings.archery.dir_x = 0; z.zone_settings.archery.dir_y = -1
        else
            util.fail('INVALID_ARG', 'shoot_from must be north|south|east|west')
        end
    end

    -- Barracks squad room assignment (train / sleep / indiv_eq / squad_eq)
    if params.squad_id ~= nil then
        if z.type ~= df.civzone_type.Barracks then
            util.fail('INVALID_ARG', ('squad_id barracks settings only apply to Barracks zones (got %s)'):format(ztype))
        end
        local sid = util.req_int(params, 'squad_id')
        local idx, sri = nil, nil
        for i = 0, #z.squad_room_info - 1 do
            if z.squad_room_info[i].squad_id == sid then
                idx, sri = i, z.squad_room_info[i]
                break
            end
        end
        if params.remove_squad == true then
            if sri then
                z.squad_room_info:erase(idx)
                sri:delete()
            end
        else
            local sq = df.squad.find(sid)
            if not sq or sq.entity_id ~= df.global.plotinfo.group_id then
                util.fail('NOT_FOUND', ('Fortress squad #%d not found'):format(sid))
            end
            if not sri then
                sri = df.building_squad_use:new()
                sri.squad_id = sid
                z.squad_room_info:insert('#', sri)
            end
            for _, fk in ipairs({'train', 'sleep', 'indiv_eq', 'squad_eq'}) do
                if params[fk] ~= nil then
                    sri.mode[fk] = req_bool(params, fk)
                end
            end
        end
    end

    return serialize_zone_cfg(z)
end

--------------------------------------------------------------------------------
-- 4. LIVESTOCK FAIR-PLAY FLAGS (livestock_action: slaughter / geld / adoptable)
--------------------------------------------------------------------------------

function livestock_action(params)
    params = params or {}
    local action = util.req_str(params, 'action'):lower()
    local uids = {}
    if params.unit_id ~= nil then table.insert(uids, util.req_int(params, 'unit_id')) end
    if type(params.unit_ids) == 'table' then
        for _, v in ipairs(params.unit_ids) do
            local n = tonumber(v)
            if not n or math.floor(n) ~= n then util.fail('INVALID_ARG', 'unit_ids must contain integers') end
            table.insert(uids, math.floor(n))
        end
    end
    if #uids == 0 then
        util.fail('INVALID_ARG', 'livestock_action requires unit_id or unit_ids')
    end

    local valid_actions = {
        slaughter = true, unslaughter = true,
        geld = true, ungeld = true,
        adoptable = true, unadoptable = true,
        status = true,
    }
    if not valid_actions[action] then
        util.fail('INVALID_ARG', 'livestock_action must be status|slaughter|unslaughter|geld|ungeld|adoptable|unadoptable')
    end

    local units_list = {}
    for _, uid in ipairs(uids) do
        local u = util.resolve_unit(uid)
        if dfhack.units.isDead(u) or not dfhack.units.isFortControlled(u) or not dfhack.units.isAnimal(u) then
            util.fail('BLOCKED', ('Unit #%d is not a living fort-controlled animal'):format(uid))
        end
        if action == 'slaughter' and dfhack.units.isPet(u) then
            util.fail('BLOCKED', ('Unit #%d is an owned pet and cannot be marked for slaughter'):format(uid))
        elseif action == 'geld' then
            if not dfhack.units.isGeldable(u) or dfhack.units.isGelded(u) then
                util.fail('BLOCKED', ('Unit #%d is not geldable or is already gelded'):format(uid))
            end
        elseif action == 'adoptable' then
            if dfhack.units.isPet(u) then
                util.fail('BLOCKED', ('Unit #%d is already an owned pet'):format(uid))
            end
            local cr = df.creature_raw.find(u.race)
            if cr and cr.creature_id == 'CAT' then
                util.fail('BLOCKED', 'Cats adopt owners automatically and cannot be toggled adoptable in vanilla DF')
            end
        end
        table.insert(units_list, u)
    end

    local results = {}
    for _, u in ipairs(units_list) do
        if action == 'slaughter' then
            u.flags3.marked_for_gelding = false
            u.flags3.available_for_adoption = false
            u.flags2.slaughter = true
        elseif action == 'unslaughter' then
            u.flags2.slaughter = false
        elseif action == 'geld' then
            u.flags2.slaughter = false
            u.flags3.marked_for_gelding = true
        elseif action == 'ungeld' then
            u.flags3.marked_for_gelding = false
        elseif action == 'adoptable' then
            u.flags2.slaughter = false
            u.flags3.available_for_adoption = true
        elseif action == 'unadoptable' then
            u.flags3.available_for_adoption = false
        end
        table.insert(results, {
            unit_id = u.id,
            name = util.visible_unit_name(u),
            slaughter = not not u.flags2.slaughter,
            marked_for_gelding = not not u.flags3.marked_for_gelding,
            gelded = dfhack.units.isGelded(u),
            available_for_adoption = not not u.flags3.available_for_adoption,
            is_pet = dfhack.units.isPet(u),
        })
    end
    return {action = action, count = #results, animals = util.arr(results)}
end

--------------------------------------------------------------------------------
-- 5. HEALTHCARE: HOSPITAL INVENTORY & PATIENT QUEUE (hospital_status)
--------------------------------------------------------------------------------

function hospital_status(params)
    local site = dfhack.world.getCurrentSite()
    if not site then util.fail('NO_FORT', 'Current site not found') end

    local hospitals = {}
    local hospital_zones = {}

    for _, ab in ipairs(site.buildings) do
        if df.abstract_building_hospitalst:is_instance(ab) and not ab.flags.DOES_NOT_EXIST then
            local c = ab.contents
            local zids = {}
            local furn = {beds = 0, tables = 0, traction_benches = 0, boxes = 0, wells = 0}
            for _, zid in ipairs(c.building_ids) do
                local z = df.building.find(zid)
                if z then
                    table.insert(zids, z.id)
                    table.insert(hospital_zones, z)
                    for _, cb in ipairs(z.contained_buildings) do
                        local bt = cb:getType()
                        if bt == df.building_type.Bed then furn.beds = furn.beds + 1
                        elseif bt == df.building_type.Table then furn.tables = furn.tables + 1
                        elseif bt == df.building_type.TractionBench then furn.traction_benches = furn.traction_benches + 1
                        elseif bt == df.building_type.Box then furn.boxes = furn.boxes + 1
                        elseif bt == df.building_type.Well then furn.wells = furn.wells + 1
                        end
                    end
                end
            end
            local h_occs = {}
            for _, o in ipairs(ab.occupations) do
                local u = (o.unit_id >= 0) and df.unit.find(o.unit_id) or nil
                table.insert(h_occs, {
                    occupation_id = o.id,
                    type = df.occupation_type[o.type] or tostring(o.type),
                    unit_id = (o.unit_id >= 0) and o.unit_id or nil,
                    unit_name = u and util.visible_unit_name(u) or hf_display_name(o.histfig_id),
                    vacant = (o.unit_id < 0 and o.histfig_id < 0),
                })
            end
            table.insert(hospitals, {
                location_id = ab.id,
                name = util.readable_name(ab.name, false),
                admission = get_admission_label(ab.flags),
                location_value = c.location_value,
                zone_ids = util.arr(zids),
                furniture = furn,
                supplies = build_hospital_supplies_table(c),
                doctors = util.arr(h_occs),
            })
        end
    end

    -- Medical staff overview
    local cmd_info = {appointed = false}
    local fort_ent = df.global.plotinfo.main.fortress_entity
    if fort_ent then
        for _, p in ipairs(fort_ent.positions.own) do
            if p.code == 'CHIEF_MEDICAL_DWARF' then
                for _, a in ipairs(fort_ent.positions.assignments) do
                    if a.position_id == p.id and a.histfig >= 0 then
                        local hf = df.historical_figure.find(a.histfig)
                        local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                        cmd_info = {
                            appointed = true,
                            unit_id = u and u.id or nil,
                            name = u and util.visible_unit_name(u) or hf_display_name(a.histfig),
                        }
                        break
                    end
                end
                break
            end
        end
    end

    local labor_counts = {}
    for _, lname in ipairs(HEALTHCARE_LABORS) do labor_counts[lname] = 0 end
    for _, u in ipairs(dfhack.units.getCitizens(false, true)) do
        if dfhack.units.isAdult(u) then
            for _, lname in ipairs(HEALTHCARE_LABORS) do
                local lid = df.unit_labor[lname]
                if lid and u.status.labors[lid] then
                    labor_counts[lname] = labor_counts[lname] + 1
                end
            end
        end
    end

    -- Fair-play patient diagnosis / treatment queue
    local patients = {}
    local patient_id_set = {}
    for _, u in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(u) and u.health and
           (dfhack.units.isFortControlled(u) or dfhack.units.isCitizen(u) or
            dfhack.units.isResident(u) or (dfhack.units.isVisitor(u) and util.unit_visible(u))) then
            local active_flags = {}
            for _, fn in ipairs(HEALTH_FLAG_NAMES) do
                if u.health.flags[fn] then
                    table.insert(active_flags, fn)
                end
            end
            if #active_flags > 0 then
                local pos = xyz2pos(dfhack.units.getPosition(u))
                local in_hosp = false
                for _, hz in ipairs(hospital_zones) do
                    if pos.z == hz.z and dfhack.buildings.containsTile(hz, pos.x, pos.y) then
                        in_hosp = true
                        break
                    end
                end
                local jname = u.job.current_job and (df.job_type[u.job.current_job.job_type] or tostring(u.job.current_job.job_type)) or nil
                patient_id_set[u.id] = true
                table.insert(patients, {
                    unit_id = u.id,
                    name = util.visible_unit_name(u),
                    is_citizen = dfhack.units.isCitizen(u),
                    is_animal = dfhack.units.isAnimal(u),
                    wounds_count = #u.body.wounds,
                    flags = util.arr(active_flags),
                    current_job = jname,
                    in_hospital_zone = in_hosp,
                    pos = util.pos_tbl(pos),
                })
            end
        end
    end

    -- Active medical jobs across the fortress
    local med_jobs = {}
    for _, j in utils.listpairs(df.global.world.jobs.list) do
        local jt = df.job_type[j.job_type]
        if jt and MEDICAL_JOB_TYPES[jt] then
            local worker = dfhack.job.getWorker(j)
            local patient_uid = nil
            for _, r in ipairs(j.general_refs) do
                if df.general_ref_unit_patientst:is_instance(r) or df.general_ref_unit_foodreceiverst:is_instance(r) then
                    patient_uid = r.unit_id
                    break
                end
            end
            -- For Rest jobs, only include units that are actually healthcare patients
            if jt ~= 'Rest' or (worker and patient_id_set[worker.id]) then
                local pu = patient_uid and df.unit.find(patient_uid) or (jt == 'Rest' and worker or nil)
                table.insert(med_jobs, {
                    job_id = j.id,
                    job_type = jt,
                    patient_unit_id = pu and pu.id or patient_uid,
                    patient_name = pu and util.visible_unit_name(pu) or nil,
                    worker_unit_id = worker and worker.id or nil,
                    worker_name = worker and util.visible_unit_name(worker) or nil,
                })
            end
        end
    end

    return {
        hospitals_count = #hospitals,
        hospitals = util.arr(hospitals),
        staff = {
            chief_medical_dwarf = cmd_info,
            citizens_by_medical_labor = labor_counts,
        },
        patients_count = #patients,
        patients = util.arr(patients),
        active_medical_jobs_count = #med_jobs,
        active_medical_jobs = util.arr(med_jobs),
    }
end

--------------------------------------------------------------------------------
-- 6. JUSTICE & NOBLE EXTENSIONS (justice_ext)
--------------------------------------------------------------------------------

local function evaluate_zone_room_value(z, engravings_by_z)
    local furn_val = 0
    local furn_counts = {
        Box = 0, Cabinet = 0, Weaponrack = 0, Armorstand = 0,
        Bed = 0, Table = 0, Chair = 0, Coffin = 0, Statue = 0,
    }
    for _, b in ipairs(z.contained_buildings) do
        local bt = df.building_type[b:getType()]
        if bt and furn_counts[bt] ~= nil then
            furn_counts[bt] = furn_counts[bt] + 1
        end
        local item_val = 0
        for _, ci in ipairs(b.contained_items) do
            if ci.use_mode == 2 and ci.item then
                item_val = item_val + dfhack.items.getValue(ci.item)
            end
        end
        furn_val = furn_val + item_val + b:getArchValue()
    end

    local tiles, smooth_tiles = 0, 0
    for y = z.y1, z.y2 do
        for x = z.x1, z.x2 do
            if dfhack.buildings.containsTile(z, x, y) then
                tiles = tiles + 1
                local tt = dfhack.maps.getTileType(x, y, z.z)
                if tt and df.tiletype.attrs[tt].special == df.tiletype_special.SMOOTH then
                    smooth_tiles = smooth_tiles + 1
                end
            end
        end
    end

    local eng_count, eng_val = 0, 0
    local z_engs = engravings_by_z[z.z]
    if z_engs then
        for _, e in ipairs(z_engs) do
            if e.pos.x >= z.x1 - 1 and e.pos.x <= z.x2 + 1 and
               e.pos.y >= z.y1 - 1 and e.pos.y <= z.y2 + 1 then
                eng_count = eng_count + 1
                eng_val = eng_val + (10 * (QUALITY_VALUE_MULT[e.quality] or 1))
            end
        end
    end

    -- Conservative lower-bound room value (furniture + engravings + smooth tiles base value)
    local est_val = furn_val + eng_val + (smooth_tiles * 2)
    return {
        zone_id = z.id,
        name = util.utf8(z.name),
        pos = {x = z.x1, y = z.y1, z = z.z},
        tiles = tiles,
        smooth_tiles = smooth_tiles,
        engravings_count = eng_count,
        furniture_value = furn_val,
        engravings_value = eng_val,
        estimated_value = est_val,
        estimated_tier = room_tier_name(est_val),
        furniture_counts = furn_counts,
    }
end

local function inspect_noble_demands()
    local fort_ent = df.global.plotinfo.main.fortress_entity
    if not fort_ent then util.fail('NO_FORT', 'Fortress entity not found') end
    local my_civ = df.historical_entity.find(df.global.plotinfo.civ_id)
    local site = dfhack.world.getCurrentSite()

    -- Pre-index engravings by z-level for O(N) scan
    local engravings_by_z = {}
    for _, e in ipairs(df.global.world.event.engravings) do
        local list = engravings_by_z[e.pos.z]
        if not list then
            list = {}
            engravings_by_z[e.pos.z] = list
        end
        table.insert(list, e)
    end

    -- Pre-index zones by assigned_unit_id
    local zones_by_unit = {}
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        if z.assigned_unit_id >= 0 then
            local list = zones_by_unit[z.assigned_unit_id]
            if not list then
                list = {}
                zones_by_unit[z.assigned_unit_id] = list
            end
            table.insert(list, z)
        end
    end

    -- Pre-index active mandates by unit_id
    local mandates_by_unit = {}
    for _, m in ipairs(df.global.world.mandates.all) do
        if m.unit then
            local list = mandates_by_unit[m.unit.id]
            if not list then
                list = {}
                mandates_by_unit[m.unit.id] = list
            end
            local ticks_left = math.max(0, (m.timeout_limit or 0) - (m.timeout_counter or 0))
            table.insert(list, {
                mode = df.mandate_type[m.mode] or tostring(m.mode),
                item_type = df.item_type[m.item_type] or tostring(m.item_type),
                item_subtype = resolve_item_subtype_id(m.item_type, m.item_subtype),
                amount_remaining = m.amount_remaining,
                amount_total = m.amount_total,
                days_remaining = math.floor(ticks_left / 1200),
            })
        end
    end

    local results = {}
    local function process_entity(ent, scope_label)
        if not ent then return end
        local pos_by_id = {}
        for _, p in ipairs(ent.positions.own) do pos_by_id[p.id] = p end
        for _, a in ipairs(ent.positions.assignments) do
            if a.histfig >= 0 then
                local hf = df.historical_figure.find(a.histfig)
                local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                if u and not dfhack.units.isDead(u) and dfhack.units.isActive(u) and
                   (scope_label == 'fortress' or dfhack.units.isCitizen(u) or
                    (site and a.st_id == site.id) or a.vassal_of_entity_id == fort_ent.id) then
                    local p = pos_by_id[a.position_id]
                    if p then
                        local uzones = zones_by_unit[u.id] or {}
                        local room_map = {
                            office  = {civ_t = df.civzone_type.Office,     req = p.required_office,  zones = {}},
                            bedroom = {civ_t = df.civzone_type.Bedroom,    req = p.required_bedroom, zones = {}},
                            dining  = {civ_t = df.civzone_type.DiningHall, req = p.required_dining,  zones = {}},
                            tomb    = {civ_t = df.civzone_type.Tomb,       req = p.required_tomb,    zones = {}},
                        }
                        local tot_furn = {Box = 0, Cabinet = 0, Weaponrack = 0, Armorstand = 0}
                        for _, z in ipairs(uzones) do
                            local eval = evaluate_zone_room_value(z, engravings_by_z)
                            tot_furn.Box = tot_furn.Box + eval.furniture_counts.Box
                            tot_furn.Cabinet = tot_furn.Cabinet + eval.furniture_counts.Cabinet
                            tot_furn.Weaponrack = tot_furn.Weaponrack + eval.furniture_counts.Weaponrack
                            tot_furn.Armorstand = tot_furn.Armorstand + eval.furniture_counts.Armorstand
                            for _, rspec in pairs(room_map) do
                                if z.type == rspec.civ_t then
                                    table.insert(rspec.zones, eval)
                                end
                            end
                        end

                        local rooms_out = {}
                        local all_rooms_ok = true
                        for rname, rspec in pairs(room_map) do
                            local best_val = 0
                            for _, ze in ipairs(rspec.zones) do
                                if ze.estimated_value > best_val then best_val = ze.estimated_value end
                            end
                            local sat
                            if rspec.req <= 0 then
                                sat = true
                            elseif rspec.req == 1 then
                                sat = (#rspec.zones > 0)
                            else
                                sat = (#rspec.zones > 0 and best_val >= rspec.req)
                            end
                            if not sat then all_rooms_ok = false end
                            rooms_out[rname] = {
                                required_value = rspec.req,
                                required_tier = (rspec.req > 1) and room_tier_name(rspec.req) or ((rspec.req == 1) and 'Any' or 'None'),
                                assigned_count = #rspec.zones,
                                best_estimated_value = best_val,
                                satisfied = sat,
                                zones = util.arr(rspec.zones),
                            }
                        end

                        local furn_reqs = {
                            boxes        = {required = p.required_boxes,    actual = tot_furn.Box},
                            cabinets     = {required = p.required_cabinets, actual = tot_furn.Cabinet},
                            weapon_racks = {required = p.required_racks,    actual = tot_furn.Weaponrack},
                            armor_stands = {required = p.required_stands,   actual = tot_furn.Armorstand},
                        }
                        local all_furn_ok = true
                        for _, fobj in pairs(furn_reqs) do
                            fobj.missing = math.max(0, fobj.required - fobj.actual)
                            fobj.satisfied = (fobj.actual >= fobj.required)
                            if not fobj.satisfied then all_furn_ok = false end
                        end

                        local demands = {}
                        for _, dm in ipairs(u.status.demands) do
                            local mi = (dm.mat_type >= 0) and dfhack.matinfo.decode(dm.mat_type, dm.mat_index) or nil
                            local ticks_left = math.max(0, (dm.timeout_limit or 0) - (dm.timeout_counter or 0))
                            table.insert(demands, {
                                item_type = df.item_type[dm.item_type] or tostring(dm.item_type),
                                item_subtype = resolve_item_subtype_id(dm.item_type, dm.item_subtype),
                                material = mi and mi:toString() or nil,
                                place = tostring(dm.place),
                                days_remaining = math.floor(ticks_left / 1200),
                            })
                        end

                        table.insert(results, {
                            entity_scope = scope_label,
                            code = p.code,
                            title = util.utf8(p.name[0]),
                            unit_id = u.id,
                            name = util.visible_unit_name(u),
                            mandate_max = p.mandate_max,
                            demand_max = p.demand_max,
                            all_room_requirements_met = all_rooms_ok,
                            all_furniture_requirements_met = all_furn_ok,
                            rooms = rooms_out,
                            furniture = furn_reqs,
                            active_demands = util.arr(demands),
                            active_mandates = util.arr(mandates_by_unit[u.id] or {}),
                        })
                    end
                end
            end
        end
    end

    process_entity(fort_ent, 'fortress')
    process_entity(my_civ, 'civilization')

    local bk_lvl = df.global.plotinfo.nobles.bookkeeper_settings
    return {
        nobles_count = #results,
        nobles = util.arr(results),
        bookkeeper_precision = {
            level = bk_lvl,
            label = BOOKKEEPER_LEVEL_NAMES[bk_lvl] or tostring(bk_lvl),
        },
    }
end

local function get_fortress_guard_status()
    local fort_ent = df.global.plotinfo.main.fortress_entity
    if not fort_ent then util.fail('NO_FORT', 'Fortress entity not found') end

    local cotg_pos, cotg_asg = nil, nil
    for _, p in ipairs(fort_ent.positions.own) do
        if p.code == 'CAPTAIN_OF_THE_GUARD' then
            cotg_pos = p
            break
        end
    end
    if cotg_pos then
        for _, a in ipairs(fort_ent.positions.assignments) do
            if a.position_id == cotg_pos.id then
                cotg_asg = a
                break
            end
        end
    end

    local squad_info = nil
    if cotg_asg and cotg_asg.squad_id >= 0 then
        local sq = df.squad.find(cotg_asg.squad_id)
        if sq then
            local members = {}
            for idx, sp in ipairs(sq.positions) do
                if sp.occupant >= 0 then
                    local hf = df.historical_figure.find(sp.occupant)
                    local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                    table.insert(members, {
                        slot = idx,
                        histfig_id = sp.occupant,
                        unit_id = u and u.id or nil,
                        name = u and util.visible_unit_name(u) or hf_display_name(sp.occupant),
                    })
                end
            end
            squad_info = {
                squad_id = sq.id,
                name = util.utf8(dfhack.military.getSquadName(sq.id)),
                capacity = #sq.positions,
                members_count = #members,
                members = util.arr(members),
            }
        end
    end

    local captain_u = nil
    if cotg_asg and cotg_asg.histfig >= 0 then
        local hf = df.historical_figure.find(cotg_asg.histfig)
        if hf and hf.unit_id >= 0 then captain_u = df.unit.find(hf.unit_id) end
    end

    local punishments = {}
    for _, pu in ipairs(df.global.plotinfo.punishments) do
        local cu = df.unit.find(pu.criminal)
        local ou = (pu.officer >= 0) and df.unit.find(pu.officer) or nil
        table.insert(punishments, {
            criminal_unit_id = pu.criminal,
            criminal_name = cu and util.visible_unit_name(cu) or tostring(pu.criminal),
            officer_unit_id = (pu.officer >= 0) and pu.officer or nil,
            officer_name = ou and util.visible_unit_name(ou) or nil,
            prison_counter = pu.prison_counter,
            prison_days_remaining = math.ceil((pu.prison_counter * 10) / 1200),
            beating = pu.beating,
            hammer_strikes = pu.hammer_strikes,
            chain_building_id = (pu.chain >= 0) and pu.chain or nil,
        })
    end

    return {
        justice_active = not not df.global.plotinfo.justice_active,
        captain_of_the_guard = {
            appointed = (cotg_asg ~= nil and cotg_asg.histfig >= 0),
            assignment_id = cotg_asg and cotg_asg.id or nil,
            unit_id = captain_u and captain_u.id or nil,
            name = captain_u and util.visible_unit_name(captain_u) or (cotg_asg and hf_display_name(cotg_asg.histfig) or nil),
        },
        fortress_guard_squad = squad_info,
        active_punishments_count = #punishments,
        active_punishments = util.arr(punishments),
    }
end

function justice_ext(params)
    params = params or {}
    local action = (params.action or 'noble_demands'):lower()

    if action == 'noble_demands' then
        return inspect_noble_demands()
    end

    if action == 'fortress_guard_status' or action == 'punishments' then
        return get_fortress_guard_status()
    end

    if action == 'bookkeeper_precision' then
        if params.level ~= nil then
            local lvl = util.req_int(params, 'level')
            if lvl < 0 or lvl > 4 then
                util.fail('INVALID_ARG', 'bookkeeper_precision level must be between 0 (Lowest) and 4 (Highest)')
            end
            df.global.plotinfo.nobles.bookkeeper_settings = lvl
        end
        local cur = df.global.plotinfo.nobles.bookkeeper_settings
        return {
            level = cur,
            label = BOOKKEEPER_LEVEL_NAMES[cur] or tostring(cur),
            current_precision_counter = df.global.plotinfo.nobles.bookkeeper_precision,
        }
    end

    if action == 'set_fortress_guard' then
        local fort_ent = df.global.plotinfo.main.fortress_entity
        if not fort_ent then util.fail('NO_FORT', 'Fortress entity not found') end

        local cotg_pos = nil
        for _, p in ipairs(fort_ent.positions.own) do
            if p.code == 'CAPTAIN_OF_THE_GUARD' then
                cotg_pos = p
                break
            end
        end
        if not cotg_pos then
            util.fail('NOT_FOUND', 'CAPTAIN_OF_THE_GUARD position not found in fortress entity')
        end

        local cotg_asg = nil
        for _, a in ipairs(fort_ent.positions.assignments) do
            if a.position_id == cotg_pos.id then
                cotg_asg = a
                break
            end
        end
        if not cotg_asg then
            cotg_asg = df.entity_position_assignment:new()
            cotg_asg.id = fort_ent.positions.next_assignment_id
            fort_ent.positions.next_assignment_id = fort_ent.positions.next_assignment_id + 1
            cotg_asg.position_id = cotg_pos.id
            cotg_asg.histfig = -1
            cotg_asg.histfig2 = -1
            cotg_asg.squad_id = -1
            cotg_asg.assigned_army_controller_id = -1
            cotg_asg.ab_id = -1
            cotg_asg.st_id = -1
            cotg_asg.vassal_of_entity_id = -1
            cotg_asg.vassal_of_position_profile_id = -1
            fort_ent.positions.assignments:insert('#', cotg_asg)
        end

        -- Resolve leader: explicit leader_unit_id (or unit_id), else existing Captain of the Guard
        local leader_uid = params.leader_unit_id
        if leader_uid == nil then leader_uid = params.unit_id end
        local leader = nil
        if leader_uid ~= nil then
            leader = util.resolve_unit(math.floor(tonumber(leader_uid)))
            if dfhack.units.isDead(leader) or not dfhack.units.isCitizen(leader) or not dfhack.units.isAdult(leader) then
                util.fail('INVALID_ARG', ('Leader unit #%d must be a living adult citizen'):format(leader.id))
            end
            if leader.hist_figure_id < 0 then
                util.fail('INVALID_ARG', ('Leader unit #%d has no historical figure ID'):format(leader.id))
            end
            register_entity_position_assignment(fort_ent, cotg_pos, cotg_asg, leader.hist_figure_id)
        elseif cotg_asg.histfig >= 0 then
            local hf = df.historical_figure.find(cotg_asg.histfig)
            leader = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
            if not leader then
                util.fail('BLOCKED', 'CAPTAIN_OF_THE_GUARD is currently absent; provide leader_unit_id')
            end
        else
            util.fail('INVALID_ARG', 'CAPTAIN_OF_THE_GUARD is vacant; provide leader_unit_id')
        end

        local sq = nil
        if params.squad_id ~= nil then
            local sid = util.req_int(params, 'squad_id')
            sq = df.squad.find(sid)
            if not sq or sq.entity_id ~= df.global.plotinfo.group_id then
                util.fail('NOT_FOUND', ('Fortress squad #%d not found'):format(sid))
            end
            -- Detach previous assignment pointing to this squad
            if sq.leader_assignment >= 0 and sq.leader_assignment ~= cotg_asg.id then
                for _, old_a in ipairs(fort_ent.positions.assignments) do
                    if old_a.id == sq.leader_assignment then
                        old_a.squad_id = -1
                        break
                    end
                end
            end
            cotg_asg.squad_id = sq.id
            sq.leader_position = cotg_pos.id
            sq.leader_assignment = cotg_asg.id
        elseif cotg_asg.squad_id >= 0 then
            sq = df.squad.find(cotg_asg.squad_id)
        end

        if not sq then
            sq = dfhack.military.makeSquad(cotg_asg.id)
            if not sq then
                util.fail('LUA_ERROR', 'dfhack.military.makeSquad returned nil for CAPTAIN_OF_THE_GUARD')
            end
            if params.name and #tostring(params.name) > 0 then
                sq.alias = util.df_str(params.name)
                sq.name.nickname = ''
            end
        elseif params.name and #tostring(params.name) > 0 then
            sq.alias = util.df_str(params.name)
            sq.name.nickname = ''
        end

        -- Ensure Captain of the Guard occupies squad slot 0 cleanly (Lesson #65)
        if #sq.positions == 0 then
            util.fail('BLOCKED', ('Fortress Guard squad #%d has 0 positions'):format(sq.id))
        end
        if sq.positions[0].occupant ~= leader.hist_figure_id then
            local prev_hf_id = sq.positions[0].occupant
            if prev_hf_id >= 0 then
                local phf = df.historical_figure.find(prev_hf_id)
                local pu = (phf and phf.unit_id >= 0) and df.unit.find(phf.unit_id) or nil
                if pu then
                    dfhack.military.removeFromSquad(pu.id)
                    -- Re-seat displaced previous leader into an open slot 1..9 if available
                    for s = 1, #sq.positions - 1 do
                        if sq.positions[s].occupant == -1 then
                            dfhack.military.addToSquad(pu.id, sq.id, s)
                            break
                        end
                    end
                else
                    sq.positions[0].occupant = -1
                end
            end
            if leader.military.squad_id ~= -1 then
                dfhack.military.removeFromSquad(leader.id)
            end
            sq.positions[0].occupant = leader.hist_figure_id
            leader.military.squad_id = sq.id
            leader.military.squad_position = 0
            leader.uniform.pickup_flags.update = true
        end

        local eq = df.global.plotinfo.equipment
        eq.update.weapon = true
        eq.update.quiver = true
        eq.update.ammo = true
        sq.ammo.update.ammo = true
        df.global.plotinfo.justice_active = true

        local out = get_fortress_guard_status()
        out.action = 'set_fortress_guard'
        return out
    end

    if action == 'interrogation_status' then
        local active_jobs = {}
        for _, j in utils.listpairs(df.global.world.jobs.list) do
            if j.job_type == df.job_type.InterrogateSubject then
                local worker = dfhack.job.getWorker(j)
                local subj_uid = nil
                for _, r in ipairs(j.general_refs) do
                    if df.general_ref_unit_interrogateest:is_instance(r) then
                        subj_uid = r.unit_id
                        break
                    end
                end
                local su = subj_uid and df.unit.find(subj_uid) or nil
                table.insert(active_jobs, {
                    job_id = j.id,
                    subject_unit_id = subj_uid,
                    subject_name = su and util.visible_unit_name(su) or nil,
                    officer_unit_id = worker and worker.id or nil,
                    officer_name = worker and util.visible_unit_name(worker) or nil,
                })
            end
        end
        local reports = {}
        local all_r = df.global.world.status.interrogation_reports
        for i = #all_r - 1, math.max(0, #all_r - 20), -1 do
            local ir = all_r[i]
            local dets = {}
            for _, s in ipairs(ir.details) do table.insert(dets, util.utf8(s.value)) end
            table.insert(reports, {
                title = util.utf8(ir.title),
                year = ir.year,
                officer = util.utf8(ir.officer_name),
                subject = hf_display_name(ir.subject_hf),
                details = util.arr(dets),
            })
        end
        return {
            action = 'interrogation_status',
            active_interrogations_count = #active_jobs,
            active_interrogations = util.arr(active_jobs),
            recent_reports_count = #reports,
            recent_reports = util.arr(reports),
        }
    end

    if action == 'interrogate' then
        util.fail('UNVERIFIED_ENGINE_ACTION',
            'Queueing InterrogateSubject jobs from Lua is intentionally blocked (Fail-Fast): DF v53.18 C++ Justice screen crime/subject/office job linkage is not exposed via DFHack API and cannot be verified cleanly without risking job-list corruption. Use native Justice -> Open Cases -> Interrogate UI; call action="interrogation_status" to monitor live jobs and reports.')
    end

    util.fail('INVALID_ARG', 'justice_ext action must be noble_demands|set_fortress_guard|fortress_guard_status|punishments|bookkeeper_precision|interrogation_status|interrogate')
end

--------------------------------------------------------------------------------
-- 7. DIPLOMACY EXTENSIONS (diplomacy_ext)
--------------------------------------------------------------------------------

local function decode_buy_requests(req)
    local out = {}
    if not req or not req.item_type then return out end
    for i = 0, #req.item_type - 1 do
        local prio = (req.priority and i < #req.priority) and req.priority[i] or 0
        if prio > 0 then
            local it = req.item_type[i]
            local sub = (req.item_subtype and i < #req.item_subtype) and req.item_subtype[i] or -1
            local mt = (req.mat_types and i < #req.mat_types) and req.mat_types[i] or -1
            local mi = (req.mat_indices and i < #req.mat_indices) and req.mat_indices[i] or -1
            local mdec = (mt >= 0) and dfhack.matinfo.decode(mt, mi) or nil
            table.insert(out, {
                item_type = df.item_type[it] or tostring(it),
                item_subtype = resolve_item_subtype_id(it, sub),
                material = mdec and mdec:toString() or nil,
                priority = prio,
            })
        end
    end
    return out
end

local function decode_sell_requests(req)
    local out = {}
    if not req or not req.priority then return out end
    for cat_idx = 0, #req.priority - 1 do
        local pvec = req.priority[cat_idx]
        if pvec and #pvec > 0 then
            local requested, max_prio = 0, 0
            for j = 0, #pvec - 1 do
                if pvec[j] > 0 then
                    requested = requested + 1
                    if pvec[j] > max_prio then max_prio = pvec[j] end
                end
            end
            if requested > 0 then
                table.insert(out, {
                    category = df.entity_sell_category[cat_idx] or tostring(cat_idx),
                    requested_entries = requested,
                    max_priority = max_prio,
                })
            end
        end
    end
    return out
end

local function decode_buy_prices(bp)
    local out = {}
    if not bp or not bp.items or not bp.price then return out end
    local items = bp.items
    for i = 0, #bp.price - 1 do
        local mult = bp.price[i]
        if mult and mult > 128 then
            local it = (items.item_type and i < #items.item_type) and items.item_type[i] or -1
            local sub = (items.item_subtype and i < #items.item_subtype) and items.item_subtype[i] or -1
            local mt = (items.mat_types and i < #items.mat_types) and items.mat_types[i] or -1
            local mi = (items.mat_indices and i < #items.mat_indices) and items.mat_indices[i] or -1
            local mdec = (mt >= 0) and dfhack.matinfo.decode(mt, mi) or nil
            table.insert(out, {
                item_type = df.item_type[it] or tostring(it),
                item_subtype = resolve_item_subtype_id(it, sub),
                material = mdec and mdec:toString() or nil,
                price_mult = mult,
                price_pct = math.floor((mult * 100) / 128 + 0.5),
            })
        end
    end
    table.sort(out, function(a, b) return a.price_mult > b.price_mult end)
    return out
end

function diplomacy_ext(params)
    params = params or {}
    local action = (params.action or 'status'):lower()
    local my_civ_id = df.global.plotinfo.civ_id
    local my_civ = df.historical_entity.find(my_civ_id)
    local fort_ent = df.global.plotinfo.main.fortress_entity
    local site = dfhack.world.getCurrentSite()
    if not my_civ or not fort_ent or not site then
        util.fail('NO_FORT', 'Fortress civilization, entity, or site not found')
    end

    if action == 'accept_citizenship' then
        local aid = util.req_int(params, 'agreement_id')
        local pets = df.global.plotinfo.petitions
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
        if agr.details[0].type ~= df.agreement_details_type.Citizenship then
            local dt = df.agreement_details_type[agr.details[0].type] or tostring(agr.details[0].type)
            util.fail('INVALID_ARG', ('Agreement #%d is type "%s", not Citizenship'):format(aid, dt))
        end
        local hf_id = (#agr.parties > 0 and #agr.parties[0].histfig_ids > 0) and agr.parties[0].histfig_ids[0] or -1
        local hf = df.historical_figure.find(hf_id)
        local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
        if not u or dfhack.units.isDead(u) or not dfhack.units.isActive(u) then
            util.fail('BLOCKED', ('Applicant unit for Citizenship petition #%d is no longer alive/present'):format(aid))
        end
        -- Strictly gated by authentic vanilla Citizenship petition: execute DFHack makeown C++ citizenship transition
        local makeown = reqscript('makeown')
        agr.flags.petition_not_accepted = false
        agr.flags.convicted_accepted = true
        pets:erase(pet_idx)
        makeown.make_own(u)
        return {
            action = 'accept_citizenship',
            agreement_id = aid,
            unit_id = u.id,
            applicant = util.visible_unit_name(u),
            is_citizen = dfhack.units.isCitizen(u),
            pending_remaining = #pets,
        }
    end

    if action ~= 'status' then
        util.fail('INVALID_ARG', 'diplomacy_ext action must be status|accept_citizenship')
    end

    -- 1. Trade Agreements (active dip_meeting_info + entity meeting_events + active caravans)
    local active_meetings = {}
    for _, dmi in ipairs(df.global.plotinfo.dip_meeting_info) do
        local ce = df.historical_entity.find(dmi.civ_id)
        table.insert(active_meetings, {
            civ_id = dmi.civ_id,
            civ_name = ce and util.readable_name(ce.name, false) or tostring(dmi.civ_id),
            agreement_topic = df.meeting_topic[dmi.agreement_topic] or tostring(dmi.agreement_topic),
            agreement_year = dmi.agreement_year,
            buy_requests = util.arr(decode_buy_requests(dmi.buy_requests)),
            sell_requests = util.arr(decode_sell_requests(dmi.sell_requests)),
        })
    end

    local di = df.global.game.main_interface.diplomacy
    local live_screen_requests = nil
    if di and di.open and di.environment and di.environment.dipev then
        local ev = di.environment.dipev
        live_screen_requests = {
            taking_requests = not not di.taking_requests,
            buy_requests = util.arr(decode_buy_requests(ev.buy_requests)),
            sell_requests = util.arr(decode_sell_requests(ev.sell_requests)),
        }
    end

    local civ_agreements = {}
    local elf_quotas_by_civ = {}
    local checked_ents = {[my_civ.id] = my_civ, [fort_ent.id] = fort_ent}
    if my_civ.relations and my_civ.relations.diplomacy and my_civ.relations.diplomacy.state then
        for _, st in ipairs(my_civ.relations.diplomacy.state) do
            local other = df.historical_entity.find(st.group_id)
            if other and other.type == df.historical_entity_type.Civilization then
                checked_ents[other.id] = other
            end
        end
    end

    for eid, ent in pairs(checked_ents) do
        for _, me in ipairs(ent.meeting_events) do
            local mtype = df.meeting_event_type[me.type] or tostring(me.type)
            local mtopic = df.meeting_topic[me.topic] or tostring(me.topic)
            if me.topic == df.meeting_topic.TreeQuota or me.quota_total > 0 then
                local qlist = elf_quotas_by_civ[eid]
                if not qlist then qlist = {}; elf_quotas_by_civ[eid] = qlist end
                table.insert(qlist, {
                    year = me.year,
                    event_type = mtype,
                    quota_total = me.quota_total,
                    quota_remaining = me.quota_remaining,
                })
            end
            if me.type == df.meeting_event_type.ExportAgreement or
               me.type == df.meeting_event_type.ImportAgreement or
               me.buy_prices ~= nil or me.sell_prices ~= nil then
                table.insert(civ_agreements, {
                    entity_id = eid,
                    entity_name = util.readable_name(ent.name, false),
                    event_type = mtype,
                    topic = mtopic,
                    year = me.year,
                    buy_prices = util.arr(decode_buy_prices(me.buy_prices)),
                    has_sell_prices = (me.sell_prices ~= nil),
                })
            end
        end
    end

    local caravan_trade = {}
    for _, cv in ipairs(df.global.plotinfo.caravans) do
        local ce = df.historical_entity.find(cv.entity)
        table.insert(caravan_trade, {
            entity_id = cv.entity,
            entity_name = ce and util.readable_name(ce.name, false) or tostring(cv.entity),
            trade_state = df.caravan_state.T_trade_state[cv.trade_state] or tostring(cv.trade_state),
            time_remaining = cv.time_remaining,
            mood = cv.mood,
            export_value_total = cv.export_value_total,
            import_value = cv.import_value,
            offer_value = cv.offer_value,
            high_demand_buy_prices = util.arr(decode_buy_prices(cv.buy_prices)),
            has_sell_prices = (cv.sell_prices ~= nil),
        })
    end

    -- 2. Elf Tree-Cutting Quotas
    local elf_civs = {}
    if my_civ.relations and my_civ.relations.diplomacy and my_civ.relations.diplomacy.state then
        for _, st in ipairs(my_civ.relations.diplomacy.state) do
            local other = df.historical_entity.find(st.group_id)
            if other and other.type == df.historical_entity_type.Civilization then
                local cr = df.creature_raw.find(other.race)
                if cr and cr.creature_id == 'ELF' then
                    local rel_name = df.diplomacy_state_type[st.relation] or tostring(st.relation)
                    table.insert(elf_civs, {
                        entity_id = other.id,
                        name = util.readable_name(other.name, false),
                        relation = rel_name,
                        at_war = (rel_name == 'TotalWar' or rel_name == 'Skirmishing'),
                        tree_quotas = util.arr(elf_quotas_by_civ[other.id] or {}),
                    })
                end
            end
        end
    end

    -- 3. Barony / County / Duchy / Mountainhome Elevation Status
    local site_flags = {}
    for _, sl in ipairs(my_civ.site_links) do
        if sl.target == site.id then
            for k, v in pairs(sl.flags) do
                if type(k) == 'string' and v then
                    table.insert(site_flags, k)
                end
            end
        end
    end
    table.sort(site_flags)

    local land_holders = {}
    local pos_by_id = {}
    for _, p in ipairs(my_civ.positions.own) do pos_by_id[p.id] = p end
    for _, a in ipairs(my_civ.positions.assignments) do
        local p = pos_by_id[a.position_id]
        if p and (p.land_holder > 0 or p.code == 'MONARCH') and a.histfig >= 0 then
            local hf = df.historical_figure.find(a.histfig)
            local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
            local at_site = (a.st_id == site.id) or (a.vassal_of_entity_id == fort_ent.id) or
                            (u ~= nil and dfhack.units.isActive(u) and not dfhack.units.isDead(u))
            if at_site then
                table.insert(land_holders, {
                    code = p.code,
                    title = util.utf8(p.name[0]),
                    land_holder_tier = p.land_holder,
                    assignment_id = a.id,
                    histfig_id = a.histfig,
                    unit_id = u and u.id or nil,
                    name = u and util.visible_unit_name(u) or hf_display_name(a.histfig),
                })
            end
        end
    end

    local rank = df.global.plotinfo.fortress_rank
    local elev_ui = {
        selecting_land_holder = not not (di and di.selecting_land_holder_position),
        candidates_count = (di and di.land_holder_avail_hfid) and #di.land_holder_avail_hfid or 0,
    }

    -- 4. Pending Citizenship & OfferService petitions
    local cit_petitions = {}
    for _, aid in ipairs(df.global.plotinfo.petitions) do
        local agr = df.agreement.find(aid)
        if agr and #agr.details > 0 then
            local dt = df.agreement_details_type[agr.details[0].type]
            if dt == 'Citizenship' or dt == 'OfferService' then
                local hf_id = (#agr.parties > 0 and #agr.parties[0].histfig_ids > 0) and agr.parties[0].histfig_ids[0] or -1
                local hf = df.historical_figure.find(hf_id)
                local u = (hf and hf.unit_id >= 0) and df.unit.find(hf.unit_id) or nil
                table.insert(cit_petitions, {
                    agreement_id = agr.id,
                    type = dt,
                    year = agr.details[0].year,
                    histfig_id = hf_id,
                    unit_id = u and u.id or nil,
                    applicant = u and util.visible_unit_name(u) or hf_display_name(hf_id),
                    can_accept_via_tool = (dt == 'Citizenship' and u ~= nil and not dfhack.units.isDead(u)),
                })
            end
        end
    end

    return {
        civ_id = my_civ_id,
        civ_name = util.readable_name(my_civ.name, false),
        trade_agreements = {
            active_meetings = util.arr(active_meetings),
            live_diplomacy_screen = live_screen_requests,
            civ_agreements = util.arr(civ_agreements),
            active_caravans = util.arr(caravan_trade),
        },
        elf_tree_quotas = {
            trees_removed = df.global.plotinfo.trees_removed,
            elf_civilizations = util.arr(elf_civs),
        },
        elevation = {
            fortress_rank = rank,
            fortress_rank_name = FORTRESS_RANK_NAMES[rank] or tostring(rank),
            progress = {
                population = df.global.plotinfo.progress_population,
                production = df.global.plotinfo.progress_production,
                trade = df.global.plotinfo.progress_trade,
            },
            king_arrived = not not df.global.plotinfo.king_arrived,
            king_hasty = not not df.global.plotinfo.king_hasty,
            site_flags = util.arr(site_flags),
            land_holders_at_site = util.arr(land_holders),
            elevation_screen = elev_ui,
        },
        pending_citizenship_petitions = util.arr(cit_petitions),
    }
end
