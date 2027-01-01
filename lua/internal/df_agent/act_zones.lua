-- Stockpiles, activity zones, site locations, and pasture animal assignment.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_zones cannot be called directly')
end

local utils = require('utils')
local stockpiles_plugin = require('plugins.stockpiles')
local util = reqscript('internal/df_agent/util')

local STOCKPILE_CODES = {
    animals = 'a',
    food = 'f',
    furniture = 'u',
    coins = 'n',
    corpses = 'y',
    refuse = 'r',
    stone = 's',
    wood = 'w',
    gems = 'e',
    bars_blocks = 'b',
    cloth = 'h',
    leather = 'l',
    ammo = 'z',
    sheets = 'S',
    finished_goods = 'g',
    weapons = 'p',
    armor = 'd',
    custom = 'c',
}

local ZONE_CODES = {
    meeting = 'm',
    bedroom = 'b',
    dining = 'h',
    pasture = 'n',
    pen = 'n',
    pit = 'p',
    pond = 'p',
    water = 'w',
    dungeon = 'j',
    fishing = 'f',
    sand = 's',
    office = 'o',
    dormitory = 'D',
    barracks = 'B',
    archery = 'a',
    dump = 'd',
    training = 't',
    tomb = 'T',
    gather = 'g',
    clay = 'c',
}

local function make_rect_grid(w, h, token)
    local grid = {[0] = {}}
    for dy = 0, h - 1 do
        grid[0][dy] = {}
        for dx = 0, w - 1 do
            grid[0][dy][dx] = token
        end
    end
    return grid
end

function stockpile(params)
    local quickfort = reqscript('quickfort')
    local x1, y1, z1, x2, y2, z2 = util.req_box(params)
    if z1 ~= z2 then
        util.fail('INVALID_ARG', 'stockpile must lie on a single z-level')
    end
    local preset = util.req_str(params, 'preset')
    local w = x2 - x1 + 1
    local h = y2 - y1 + 1

    local is_library_dfstock = preset:startswith('library/')
    local code = is_library_dfstock and 'c' or STOCKPILE_CODES[preset:lower()]
    if not code then
        -- Allow direct library preset shorthand like "booze", "seeds", "metalore"
        is_library_dfstock = true
        code = 'c'
    end

    local before_ids = {}
    for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
        before_ids[sp.id] = true
    end

    local grid = make_rect_grid(w, h, code)
    local stats = quickfort.apply_blueprint{
        mode = 'place',
        data = grid,
        pos = {x = x1, y = y1, z = z1},
        command = 'run',
        dry_run = not not params.dry_run,
    }

    local created = {}
    for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
        if not before_ids[sp.id] then
            if is_library_dfstock then
                local lib_name = preset:startswith('library/') and preset or ('library/' .. preset)
                stockpiles_plugin.import_settings(lib_name, {id = sp.id, mode = 'set'})
            end
            if params.name then sp.name = util.df_str(params.name) end
            if params.max_barrels ~= nil then sp.storage.max_barrels = util.req_int(params, 'max_barrels') end
            if params.max_bins ~= nil then sp.storage.max_bins = util.req_int(params, 'max_bins') end
            if params.max_wheelbarrows ~= nil then sp.storage.max_wheelbarrows = util.req_int(params, 'max_wheelbarrows') end
            table.insert(created, {
                id = sp.id,
                number = sp.stockpile_number,
                name = util.utf8(sp.name),
                pos = {x = sp.x1, y = sp.y1, z = sp.z},
                w = sp.x2 - sp.x1 + 1,
                h = sp.y2 - sp.y1 + 1,
            })
        end
    end

    dfhack.job.checkBuildingsNow()
    if #created == 0 and not params.dry_run then
        util.fail('BLOCKED', ('No stockpile created at (%d,%d,%d)-(%d,%d,%d): tiles may be hidden, walls, or occupied'):format(
            x1, y1, z1, x2, y2, z2))
    end

    return {
        preset = preset,
        created = created,
        stats = util.json_safe(stats),
    }
end

function stockpile_config(params)
    local id = util.req_int(params, 'building_id')
    local sp = util.resolve_building(id)
    if not df.building_stockpilest:is_instance(sp) then
        util.fail('INVALID_ARG', ('Building #%d is not a stockpile'):format(id))
    end
    if params.name ~= nil then sp.name = util.df_str(params.name) end
    if params.max_barrels ~= nil then sp.storage.max_barrels = util.req_int(params, 'max_barrels') end
    if params.max_bins ~= nil then sp.storage.max_bins = util.req_int(params, 'max_bins') end
    if params.max_wheelbarrows ~= nil then sp.storage.max_wheelbarrows = util.req_int(params, 'max_wheelbarrows') end
    dfhack.job.checkBuildingsNow()
    return {
        id = sp.id,
        name = util.utf8(sp.name),
        max_barrels = sp.storage.max_barrels,
        max_bins = sp.storage.max_bins,
        max_wheelbarrows = sp.storage.max_wheelbarrows,
    }
end

function zone(params)
    local quickfort = reqscript('quickfort')
    local x1, y1, z1, x2, y2, z2 = util.req_box(params)
    if z1 ~= z2 then
        util.fail('INVALID_ARG', 'zone must lie on a single z-level')
    end
    local kind = util.req_str(params, 'kind'):lower()
    local code = ZONE_CODES[kind]
    if not code then
        local valid = {}
        for k in pairs(ZONE_CODES) do table.insert(valid, k) end
        table.sort(valid)
        util.fail('INVALID_ARG', ('Unknown zone kind "%s". Valid: %s'):format(kind, table.concat(valid, ', ')))
    end

    local props = {}
    if params.name then
        table.insert(props, ('name="%s"'):format(util.df_str(params.name):gsub('"', '')))
    end
    if kind == 'pond' then
        table.insert(props, 'pond=true')
    end
    if type(params.location) == 'table' and params.location.type then
        table.insert(props, 'location=' .. tostring(params.location.type):lower())
        if params.location.allow then
            table.insert(props, 'allow=' .. tostring(params.location.allow):lower())
        end
        if params.location.profession then
            table.insert(props, 'profession=' .. tostring(params.location.profession):upper())
        end
    elseif type(params.location) == 'string' and #params.location > 0 then
        table.insert(props, 'location=' .. params.location:lower())
    end

    local token = code
    if #props > 0 then
        token = code .. '{' .. table.concat(props, ' ') .. '}'
    end

    local before_ids = {}
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        before_ids[z.id] = true
    end

    -- Guard against DF v53 site.next_building_id lagging behind #site.buildings (Lesson #74),
    -- which otherwise causes quickfort location creation to collide with an existing location_id.
    if params.location then
        local site = dfhack.world.getCurrentSite()
        if site then
            local max_id = -1
            for _, ab in ipairs(site.buildings) do
                if ab.id > max_id then max_id = ab.id end
            end
            if site.next_building_id <= max_id then
                site.next_building_id = max_id + 1
            end
        end
    end

    local w = x2 - x1 + 1
    local h = y2 - y1 + 1
    local grid = make_rect_grid(w, h, token)
    local stats = quickfort.apply_blueprint{
        mode = 'zone',
        data = grid,
        pos = {x = x1, y = y1, z = z1},
        command = 'run',
        dry_run = not not params.dry_run,
    }

    local created = {}
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        if not before_ids[z.id] then
            if z.type == df.civzone_type.Tomb then
                z.zone_settings.tomb.flags.no_citizens = false
                z.zone_settings.tomb.flags.no_pets = true
            end
            table.insert(created, {
                id = z.id,
                type = df.civzone_type[z.type] or tostring(z.type),
                name = util.utf8(z.name),
                pos = {x = z.x1, y = z.y1, z = z.z},
                w = z.x2 - z.x1 + 1,
                h = z.y2 - z.y1 + 1,
                location_id = (z.location_id >= 0) and z.location_id or nil,
            })
        end
    end

    if #created == 0 and not params.dry_run then
        util.fail('BLOCKED', ('No zone created at (%d,%d,%d)-(%d,%d,%d): tiles may be hidden'):format(
            x1, y1, z1, x2, y2, z2))
    end

    return {
        kind = kind,
        created = created,
        stats = util.json_safe(stats),
    }
end

local function detach_unit_civzone(unit)
    for i = #unit.general_refs - 1, 0, -1 do
        local ref = unit.general_refs[i]
        if ref:getType() == df.general_ref_type.BUILDING_CIVZONE_ASSIGNED then
            local old_zone = df.building.find(ref.building_id)
            if old_zone and df.building_civzonest:is_instance(old_zone) then
                utils.erase_sorted(old_zone.assigned_units, unit.id)
            end
            unit.general_refs:erase(i)
            ref:delete()
        end
    end
end

function assign_pasture(params)
    local zone_id = util.req_int(params, 'zone_id')
    local b = util.resolve_building(zone_id)
    if not df.building_civzonest:is_instance(b) or
       (b.type ~= df.civzone_type.Pen and b.type ~= df.civzone_type.Pond) then
        util.fail('INVALID_ARG', ('Building #%d is not a Pen/Pasture or Pit/Pond zone'):format(zone_id))
    end

    local targets = {}
    if type(params.unit_ids) == 'table' and #params.unit_ids > 0 then
        for _, uid in ipairs(params.unit_ids) do
            table.insert(targets, util.resolve_unit(math.floor(tonumber(uid))))
        end
    else
        local filter = (params.filter or 'all_grazers'):lower()
        local race_filter = filter:match('^race:(.+)$')
        for _, u in ipairs(df.global.world.units.active) do
            if not dfhack.units.isDead(u) and dfhack.units.isFortControlled(u) and
               dfhack.units.isAnimal(u) and not u.flags1.caged then
                local match = false
                if filter == 'all_grazers' then
                    match = dfhack.units.isGrazer(u)
                elseif filter == 'all_livestock' then
                    match = true
                elseif filter == 'all_egglayers' then
                    match = dfhack.units.isEggLayer(u)
                elseif race_filter then
                    local rr = df.creature_raw.find(u.race)
                    match = rr and (rr.creature_id:lower() == race_filter)
                else
                    util.fail('INVALID_ARG', 'Unknown assign_pasture filter: ' .. filter)
                end
                if match then table.insert(targets, u) end
            end
        end
    end

    local assigned = {}
    for _, u in ipairs(targets) do
        detach_unit_civzone(u)
        local ref = df.new(df.general_ref_building_civzone_assignedst)
        ref.building_id = b.id
        u.general_refs:insert('#', ref)
        utils.insert_sorted(b.assigned_units, u.id)
        table.insert(assigned, {
            id = u.id,
            name = util.utf8(dfhack.units.getReadableName(u)),
        })
    end

    return {
        zone_id = b.id,
        assigned_count = #assigned,
        assigned = assigned,
    }
end

function assign_zone(params)
    local zone_id = util.req_int(params, 'zone_id')
    local unit_id = util.req_int(params, 'unit_id')
    local z = util.resolve_building(zone_id)
    if not df.building_civzonest:is_instance(z) then
        util.fail('INVALID_ARG', ('Building #%d is not an activity zone'):format(zone_id))
    end
    local u = util.resolve_unit(unit_id)
    dfhack.buildings.setOwner(z, u)
    return {
        zone_id = z.id,
        zone_name = util.utf8(z.name),
        zone_type = df.civzone_type[z.type] or tostring(z.type),
        assigned_unit_id = z.assigned_unit_id,
        unit_name = util.visible_unit_name(u),
    }
end

local function clear_language_name_words(lname)
    for i = 0, #lname.words - 1 do
        lname.words[i] = -1
    end
    for i = 0, #lname.parts_of_speech - 1 do
        lname.parts_of_speech[i] = -1
    end
    lname.nickname = ''
end

-- Fair-play native renaming for zones, stockpiles, site locations (taverns/temples/hospitals/libraries),
-- military squads, burrows, and citizen nicknames. Supports accented French & Dwarven strings via CP437.
function rename(params)
    local target_type = util.req_str(params, 'target_type'):lower()
    local target_id = util.req_int(params, 'id')
    local new_name = util.req_str(params, 'name')
    local encoded = util.df_str(new_name)

    if target_type == 'zone' then
        local z = util.resolve_building(target_id)
        if not df.building_civzonest:is_instance(z) then
            util.fail('INVALID_ARG', ('Building #%d is not an activity zone'):format(target_id))
        end
        local old = util.utf8(z.name)
        z.name = encoded
        return {target_type = 'zone', id = z.id, old_name = old, name = util.utf8(z.name)}

    elseif target_type == 'stockpile' then
        local sp = util.resolve_building(target_id)
        if not df.building_stockpilest:is_instance(sp) then
            util.fail('INVALID_ARG', ('Building #%d is not a stockpile'):format(target_id))
        end
        local old = util.utf8(sp.name)
        sp.name = encoded
        return {target_type = 'stockpile', id = sp.id, old_name = old, name = util.utf8(sp.name)}

    elseif target_type == 'location' then
        local site = dfhack.world.getCurrentSite()
        if not site then util.fail('NO_FORT', 'Current site not found') end
        local loc = utils.binsearch(site.buildings, target_id, 'id')
        if not loc then
            util.fail('NOT_FOUND', ('Site location #%d not found'):format(target_id))
        end
        local old_nat = util.readable_name(loc.name, false)
        local old_en = util.readable_name(loc.name, true)
        clear_language_name_words(loc.name)
        loc.name.first_name = encoded
        loc.name.has_name = true
        return {
            target_type = 'location',
            id = loc.id,
            old_name_native = old_nat,
            old_name_en = old_en,
            name = util.readable_name(loc.name, false),
        }

    elseif target_type == 'squad' then
        local sq = df.squad.find(target_id)
        if not sq then
            util.fail('NOT_FOUND', ('Squad #%d not found'):format(target_id))
        end
        local old = util.utf8(dfhack.military.getSquadName(sq.id))
        sq.alias = encoded
        sq.name.nickname = ''
        return {
            target_type = 'squad',
            id = sq.id,
            old_name = old,
            name = util.utf8(dfhack.military.getSquadName(sq.id)),
        }

    elseif target_type == 'burrow' then
        local target_bw = nil
        for _, bw in ipairs(df.global.plotinfo.burrows.list) do
            if bw.id == target_id then
                target_bw = bw
                break
            end
        end
        if not target_bw then
            util.fail('NOT_FOUND', ('Burrow #%d not found'):format(target_id))
        end
        local old = util.utf8(target_bw.name)
        target_bw.name = encoded
        return {target_type = 'burrow', id = target_bw.id, old_name = old, name = util.utf8(target_bw.name)}

    elseif target_type == 'unit_nickname' then
        local u = util.resolve_unit(target_id)
        if not dfhack.units.isCitizen(u) and not dfhack.units.isFortControlled(u) then
            util.fail('INVALID_ARG', ('Unit #%d is not a citizen or fort-controlled animal'):format(target_id))
        end
        local old = util.visible_unit_name(u)
        dfhack.units.setNickname(u, encoded)
        return {
            target_type = 'unit_nickname',
            id = u.id,
            old_name = old,
            name = util.visible_unit_name(u),
        }
    else
        util.fail('INVALID_ARG', 'rename target_type must be zone|stockpile|location|squad|burrow|unit_nickname')
    end
end

-- Lookup authentic Dwarven words from DF's built-in DWARF translation raws for lore-rich naming.
function dwarf_words(params)
    local queries = params.words
    if type(queries) ~= 'table' or #queries == 0 then
        util.fail('INVALID_ARG', 'dwarf_words requires a non-empty "words" array')
    end
    local dtr = nil
    for _, tr in ipairs(df.global.world.raws.language.translations) do
        if tr.name == 'DWARF' then
            dtr = tr
            break
        end
    end
    if not dtr then
        util.fail('NO_WORLD', 'DWARF language translation table not loaded')
    end

    local results = {}
    local raw_words = df.global.world.raws.language.words
    for _, q in ipairs(queries) do
        local q_upper = tostring(q):upper()
        local exact, partial = nil, {}
        for i, w in ipairs(raw_words) do
            local key = tostring(w.word)
            local dw = util.utf8(dtr.words[i].value)
            if key == q_upper then
                exact = {english = key, dwarven = dw}
                break
            elseif key:find(q_upper, 1, true) and #partial < 5 then
                table.insert(partial, {english = key, dwarven = dw})
            end
        end
        table.insert(results, {
            query = tostring(q),
            exact = exact,
            matches = util.arr(partial),
        })
    end
    return {results = util.arr(results)}
end
