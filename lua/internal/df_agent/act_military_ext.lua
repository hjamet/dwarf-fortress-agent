-- Extended fair-play Military, Combat, Squad Uniforms, Schedules, Ammo,
-- Barracks, Archery, Siege Engines, Burrows, and Fortress Defense mechanics
-- for Dwarf Fortress Steam Edition v53.18+.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_military_ext cannot be called directly')
end

local utils = require('utils')
local util = reqscript('internal/df_agent/util')

-- ---------------------------------------------------------------------------
-- Shared helpers & DF v53.18 struct invariants
-- ---------------------------------------------------------------------------

local MONTH_NAMES = {
    [0] = 'Granite', [1] = 'Slate', [2] = 'Felsite',
    [3] = 'Hematite', [4] = 'Malachite', [5] = 'Galena',
    [6] = 'Limestone', [7] = 'Sandstone', [8] = 'Timber',
    [9] = 'Moonstone', [10] = 'Opal', [11] = 'Obsidian',
}

local MONTH_NAME_TO_IDX = {}
for idx, name in pairs(MONTH_NAMES) do
    MONTH_NAME_TO_IDX[name:lower()] = idx
end

local MILITARY_CONFLICT_LABORS = {
    {id = df.unit_labor.MINE, name = 'MINE'},
    {id = df.unit_labor.CUTWOOD, name = 'CUTWOOD'},
    {id = df.unit_labor.HUNT, name = 'HUNT'},
}

local UNIFORM_SLOT_META = {
    body   = {cat = df.uniform_category.body,   item_type = df.item_type.ARMOR,  def_cls = df.itemdef_armorst,  upd = 'armor',  metal_cls = df.entity_material_category.Armor},
    head   = {cat = df.uniform_category.head,   item_type = df.item_type.HELM,   def_cls = df.itemdef_helmst,   upd = 'helm',   metal_cls = df.entity_material_category.Armor},
    pants  = {cat = df.uniform_category.pants,  item_type = df.item_type.PANTS,  def_cls = df.itemdef_pantsst,  upd = 'pants',  metal_cls = df.entity_material_category.Armor},
    gloves = {cat = df.uniform_category.gloves, item_type = df.item_type.GLOVES, def_cls = df.itemdef_glovesst, upd = 'gloves', metal_cls = df.entity_material_category.Armor},
    shoes  = {cat = df.uniform_category.shoes,  item_type = df.item_type.SHOES,  def_cls = df.itemdef_shoesst,  upd = 'shoes',  metal_cls = df.entity_material_category.Armor},
    shield = {cat = df.uniform_category.shield, item_type = df.item_type.SHIELD, def_cls = df.itemdef_shieldst, upd = 'shield', metal_cls = df.entity_material_category.Armor},
    weapon = {cat = df.uniform_category.weapon, item_type = df.item_type.WEAPON, def_cls = df.itemdef_weaponst, upd = 'weapon', metal_cls = df.entity_material_category.WeaponMelee},
}

local UNIFORM_SLOT_ORDER = {'body', 'head', 'pants', 'gloves', 'shoes', 'shield', 'weapon'}

local UNIFORM_PARAM_ALIASES = {
    armor = 'body',
    body = 'body',
    helm = 'head',
    helmet = 'head',
    head = 'head',
    pants = 'pants',
    legs = 'pants',
    gloves = 'gloves',
    hands = 'gloves',
    shoes = 'shoes',
    boots = 'shoes',
    feet = 'shoes',
    shield = 'shield',
    weapon = 'weapon',
}

local SUBTYPE_SHORTHANDS = {
    -- Armor
    breastplate = 'ITEM_ARMOR_BREASTPLATE',
    mail_shirt = 'ITEM_ARMOR_MAIL_SHIRT',
    leather_armor = 'ITEM_ARMOR_LEATHER',
    cloak = 'ITEM_ARMOR_CLOAK',
    coat = 'ITEM_ARMOR_COAT',
    tunic = 'ITEM_ARMOR_TUNIC',
    -- Helms
    helm = 'ITEM_HELM_HELM',
    cap = 'ITEM_HELM_CAP',
    hood = 'ITEM_HELM_HOOD',
    -- Pants
    greaves = 'ITEM_PANTS_GREAVES',
    leggings = 'ITEM_PANTS_LEGGINGS',
    trousers = 'ITEM_PANTS_PANTS',
    -- Gloves
    gauntlets = 'ITEM_GLOVES_GAUNTLETS',
    gloves = 'ITEM_GLOVES_GLOVES',
    mittens = 'ITEM_GLOVES_MITTENS',
    -- Shoes
    high_boots = 'ITEM_SHOES_BOOTS',
    boots = 'ITEM_SHOES_BOOTS',
    low_boots = 'ITEM_SHOES_BOOTS_LOW',
    shoes = 'ITEM_SHOES_SHOES',
    socks = 'ITEM_SHOES_SOCKS',
    -- Shields
    shield = 'ITEM_SHIELD_SHIELD',
    buckler = 'ITEM_SHIELD_BUCKLER',
    -- Weapons
    battle_axe = 'ITEM_WEAPON_AXE_BATTLE',
    axe = 'ITEM_WEAPON_AXE_BATTLE',
    war_hammer = 'ITEM_WEAPON_HAMMER_WAR',
    hammer = 'ITEM_WEAPON_HAMMER_WAR',
    short_sword = 'ITEM_WEAPON_SWORD_SHORT',
    sword = 'ITEM_WEAPON_SWORD_SHORT',
    spear = 'ITEM_WEAPON_SPEAR',
    mace = 'ITEM_WEAPON_MACE',
    crossbow = 'ITEM_WEAPON_CROSSBOW',
    pick = 'ITEM_WEAPON_PICK',
    bow = 'ITEM_WEAPON_BOW',
    pike = 'ITEM_WEAPON_PIKE',
    halberd = 'ITEM_WEAPON_HALBERD',
    long_sword = 'ITEM_WEAPON_SWORD_LONG',
    two_handed_sword = 'ITEM_WEAPON_SWORD_2H',
    great_axe = 'ITEM_WEAPON_AXE_GREAT',
    maul = 'ITEM_WEAPON_MAUL',
    training_axe = 'ITEM_WEAPON_AXE_TRAINING',
    training_sword = 'ITEM_WEAPON_SWORD_SHORT_TRAINING',
    training_spear = 'ITEM_WEAPON_SPEAR_TRAINING',
    -- Ammo
    bolts = 'ITEM_AMMO_BOLTS',
    bolt = 'ITEM_AMMO_BOLTS',
    arrows = 'ITEM_AMMO_ARROWS',
    arrow = 'ITEM_AMMO_ARROWS',
    blowdarts = 'ITEM_AMMO_BLOWDARTS',
}

local ARCHERY_DIRS = {
    north = {dx = 0, dy = -1, label = 'north'},
    n     = {dx = 0, dy = -1, label = 'north'},
    south = {dx = 0, dy = 1,  label = 'south'},
    s     = {dx = 0, dy = 1,  label = 'south'},
    east  = {dx = 1, dy = 0,  label = 'east'},
    e     = {dx = 1, dy = 0,  label = 'east'},
    west  = {dx = -1, dy = 0, label = 'west'},
    w     = {dx = -1, dy = 0, label = 'west'},
}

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

local SIEGE_TYPES = {
    catapult = df.siegeengine_type.Catapult,
    ballista = df.siegeengine_type.Ballista,
    bolt_thrower = df.siegeengine_type.BoltThrower,
    boltthrower = df.siegeengine_type.BoltThrower,
}

local SLEEP_MODES = {
    none = df.squad_sleep_option_type.None,
    anywhere = df.squad_sleep_option_type.AnywhereAtWill,
    anywhere_at_will = df.squad_sleep_option_type.AnywhereAtWill,
    barracks_at_will = df.squad_sleep_option_type.InBarracksAtWill,
    in_barracks_at_will = df.squad_sleep_option_type.InBarracksAtWill,
    barracks_at_need = df.squad_sleep_option_type.InBarracksAtNeed,
    in_barracks_at_need = df.squad_sleep_option_type.InBarracksAtNeed,
}

local UNIFORM_MODES = {
    none = df.squad_civilian_uniform_type.None,
    regular = df.squad_civilian_uniform_type.Regular,
    uniform = df.squad_civilian_uniform_type.Regular,
    always = df.squad_civilian_uniform_type.Regular,
    civilian = df.squad_civilian_uniform_type.Civilian,
    when_active = df.squad_civilian_uniform_type.Civilian,
}

local WATER_LEVELS = {
    none = df.squad_water_level_type.NoWater,
    no_water = df.squad_water_level_type.NoWater,
    water = df.squad_water_level_type.Water,
    any_drink = df.squad_water_level_type.AnyDrink,
    drink = df.squad_water_level_type.AnyDrink,
    booze = df.squad_water_level_type.AnyDrink,
}

local function resolve_fort_squad(squad_id)
    local sq = df.squad.find(squad_id)
    if not sq or sq.entity_id ~= df.global.plotinfo.group_id then
        util.fail('NOT_FOUND', ('Fortress squad #%d not found'):format(squad_id))
    end
    return sq
end

local function resolve_unit_from_hf(hf_id)
    if hf_id == nil or hf_id < 0 then return nil end
    local hf = df.historical_figure.find(hf_id)
    if not hf or hf.unit_id < 0 then return nil end
    return df.unit.find(hf.unit_id)
end

local function resolve_subtype_index(def_cls, raw_val)
    if raw_val == nil or raw_val == '' or raw_val == -1 or raw_val == 'any' then
        return -1
    end
    local vec = def_cls.get_vector()
    if type(raw_val) == 'number' then
        local idx = math.floor(raw_val)
        if idx < 0 or idx >= #vec then
            util.fail('INVALID_ARG', ('Item subtype index %d out of bounds (0..%d)'):format(idx, #vec - 1))
        end
        return idx
    end
    local key = tostring(raw_val)
    local mapped = SUBTYPE_SHORTHANDS[key:lower()] or key:upper()
    for idx, def in ipairs(vec) do
        if def.id:upper() == mapped then
            return idx
        end
    end
    local samples = {}
    for _, def in ipairs(vec) do
        if def.id:sub(1, 5) == 'ITEM_' and #samples < 10 then
            table.insert(samples, def.id)
        end
    end
    util.fail('NOT_FOUND', ('Unknown item subtype "%s". Valid examples: %s'):format(key, table.concat(samples, ', ')))
end

local function subtype_id_from_index(def_cls, idx)
    if idx == nil or idx < 0 then return nil end
    local vec = def_cls.get_vector()
    local def = (idx < #vec) and vec[idx] or nil
    return def and def.id or tostring(idx)
end

local function resolve_material_class(raw_val, default_metal_cls)
    if raw_val == nil or raw_val == '' or raw_val == -1 then
        return -1
    end
    if type(raw_val) == 'number' then
        local n = math.floor(raw_val)
        if n == -1 then return -1 end
        if df.entity_material_category[n] == nil then
            util.fail('INVALID_ARG', ('Unknown entity_material_category index %d'):format(n))
        end
        return n
    end
    local low = tostring(raw_val):lower()
    if low == 'any' or low == 'none' then
        return -1
    elseif low == 'metal' then
        return default_metal_cls
    elseif low == 'leather' then
        return df.entity_material_category.Leather
    elseif low == 'cloth' then
        return df.entity_material_category.Cloth
    elseif low == 'wood' then
        return df.entity_material_category.Wood
    elseif low == 'bone' then
        return df.entity_material_category.Bone
    elseif low == 'stone' then
        return df.entity_material_category.Stone
    elseif low == 'silk' then
        return df.entity_material_category.Silk
    elseif low == 'wool' then
        return df.entity_material_category.Wool
    elseif low == 'shell' then
        return df.entity_material_category.Shell
    elseif low == 'horn' then
        return df.entity_material_category.Horn
    elseif low == 'ivory' then
        return df.entity_material_category.Ivory
    end
    for i, name in ipairs(df.entity_material_category) do
        if type(name) == 'string' and name:lower() == low then
            return i
        end
    end
    util.fail('INVALID_ARG', ('Unknown material_class "%s"'):format(tostring(raw_val)))
end

local function resolve_specific_material(raw_mat)
    if raw_mat == nil or raw_mat == '' or raw_mat == 'any' or raw_mat == 'none' then
        return -1, -1
    end
    local token = tostring(raw_mat):upper()
    local mi = dfhack.matinfo.find(token)
    if not mi and not token:find(':') then
        mi = dfhack.matinfo.find('INORGANIC:' .. token)
    end
    if not mi then
        util.fail('NOT_FOUND', ('Unknown material token "%s" (e.g. INORGANIC:STEEL, INORGANIC:IRON, INORGANIC:COPPER)'):format(tostring(raw_mat)))
    end
    return mi.type, mi.index
end

local function describe_material(mt, mi)
    if mt == nil or mt < 0 then return nil end
    local info = dfhack.matinfo.decode(mt, mi)
    return info and info:getToken() or (tostring(mt) .. ':' .. tostring(mi))
end

local function release_assigned_item_global(item_id, item_type_override)
    local eq = df.global.plotinfo.equipment
    local it = df.item.find(item_id)
    local itype = it and it:getType() or item_type_override
    if itype == nil or itype < 0 then return end
    local tname = df.item_type[itype]
    if not tname then return end
    local asgn_vec = eq.items_assigned[tname]
    local unasgn_vec = eq.items_unassigned[tname]
    if asgn_vec then
        utils.erase_sorted(asgn_vec, item_id)
    end
    if it and unasgn_vec and not it.flags.garbage_collect then
        utils.insert_sorted(unasgn_vec, item_id)
    end
end

local function bind_assigned_item_global(item_id, item_type_override)
    local eq = df.global.plotinfo.equipment
    local it = df.item.find(item_id)
    if not it or it.flags.garbage_collect then return end
    local itype = it:getType() or item_type_override
    local tname = df.item_type[itype]
    if not tname then return end
    -- Detach item_id from any other fortress squad position holding it first
    local gid = df.global.plotinfo.group_id
    for _, sq in ipairs(df.global.world.squads.all) do
        if sq.entity_id == gid then
            for _, pos in ipairs(sq.positions) do
                utils.erase_sorted(pos.equipment.assigned_items, item_id)
                for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                    local meta = UNIFORM_SLOT_META[skey]
                    for _, sp in ipairs(pos.equipment.uniform[meta.cat]) do
                        utils.erase_sorted(sp.assigned, item_id)
                    end
                end
            end
        end
    end
    local unasgn_vec = eq.items_unassigned[tname]
    local asgn_vec = eq.items_assigned[tname]
    if unasgn_vec then
        utils.erase_sorted(unasgn_vec, item_id)
    end
    if asgn_vec then
        utils.insert_sorted(asgn_vec, item_id)
    end
end

local function mark_equipment_updates(sq, categories)
    local eq_upd = df.global.plotinfo.equipment.update
    local sq_upd = sq and sq.ammo and sq.ammo.update or nil
    local keys = categories or {
        'weapon', 'armor', 'helm', 'pants', 'gloves', 'shoes', 'shield',
        'quiver', 'backpack', 'flask', 'ammo', 'buildings',
    }
    for _, k in ipairs(keys) do
        eq_upd[k] = true
        if sq_upd then sq_upd[k] = true end
    end
    if sq then
        for _, pos in ipairs(sq.positions) do
            local u = resolve_unit_from_hf(pos.occupant)
            if u and not dfhack.units.isDead(u) then
                u.uniform.pickup_flags.update = true
            end
        end
    end
end

local function archery_dir_label(dx, dy)
    if dx == 0 and dy == -1 then return 'north'
    elseif dx == 0 and dy == 1 then return 'south'
    elseif dx == 1 and dy == 0 then return 'east'
    elseif dx == -1 and dy == 0 then return 'west'
    else return 'none'
    end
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

local function count_burrow_tiles(burrow)
    local blocks = dfhack.burrows.listBlocks(burrow)
    local tiles = 0
    local z_min, z_max = nil, nil
    for _, blk in ipairs(blocks) do
        local bz = blk.map_pos.z
        local blk_has = false
        for bx = 0, 15 do
            for by = 0, 15 do
                if dfhack.burrows.isAssignedBlockTile(burrow, blk, bx, by) then
                    tiles = tiles + 1
                    blk_has = true
                end
            end
        end
        if blk_has then
            if z_min == nil or bz < z_min then z_min = bz end
            if z_max == nil or bz > z_max then z_max = bz end
        end
    end
    return tiles, #blocks, z_min, z_max
end

local function find_burrow(params)
    if params.burrow_id ~= nil then
        local bid = util.req_int(params, 'burrow_id')
        for idx, bw in ipairs(df.global.plotinfo.burrows.list) do
            if bw.id == bid then return bw, idx end
        end
        util.fail('NOT_FOUND', ('Burrow #%d not found'):format(bid))
    end
    local name = util.req_str(params, 'name')
    local target = name:lower()
    for idx, bw in ipairs(df.global.plotinfo.burrows.list) do
        if util.utf8(bw.name):lower() == target then
            return bw, idx
        end
    end
    util.fail('NOT_FOUND', ('Burrow "%s" not found'):format(name))
end

local function squad_is_off_map(sq)
    if sq.assigned_army_controller_id >= 0 then
        return true, ('assigned to army controller #%d'):format(sq.assigned_army_controller_id)
    end
    for _, pos in ipairs(sq.positions) do
        if pos.occupant >= 0 then
            local hf = df.historical_figure.find(pos.occupant)
            local aid = hf and hf.info and hf.info.whereabouts and hf.info.whereabouts.army_id or -1
            if aid >= 0 then
                return true, ('soldier histfig #%d is currently off-map in army #%d'):format(pos.occupant, aid)
            end
        end
    end
    return false, nil
end

local function check_soldier_labor_conflicts(unit)
    local conflicts = {}
    if not unit then return conflicts end
    for _, c in ipairs(MILITARY_CONFLICT_LABORS) do
        if unit.status.labors[c.id] then
            table.insert(conflicts, c.name)
        end
    end
    return conflicts
end

local function is_siege_ammo_item(item)
    return df.item_ammost:is_instance(item)
        or df.item_siegeammost:is_instance(item)
        or df.item_boulderst:is_instance(item)
end

-- ---------------------------------------------------------------------------
-- 1. barracks_assign(params): list | set (Barracks & ArcheryRange zone links)
-- ---------------------------------------------------------------------------

local function inspect_mil_zone(z)
    local furniture = {
        beds = 0,
        armor_stands = 0,
        weapon_racks = 0,
        cabinets = 0,
        boxes = 0,
        archery_targets = 0,
    }
    local function count_in(vec, key)
        for _, b in ipairs(vec) do
            if b.z == z.z and b:getBuildStage() == b:getMaxBuildStage()
               and dfhack.buildings.containsTile(z, b.centerx, b.centery) then
                furniture[key] = furniture[key] + 1
            end
        end
    end
    count_in(df.global.world.buildings.other.BED, 'beds')
    count_in(df.global.world.buildings.other.ARMOR_STAND, 'armor_stands')
    count_in(df.global.world.buildings.other.WEAPON_RACK, 'weapon_racks')
    count_in(df.global.world.buildings.other.CABINET, 'cabinets')
    count_in(df.global.world.buildings.other.BOX, 'boxes')
    count_in(df.global.world.buildings.other.ARCHERY_TARGET, 'archery_targets')

    local squads = {}
    for _, si in ipairs(z.squad_room_info) do
        local sq = df.squad.find(si.squad_id)
        table.insert(squads, {
            squad_id = si.squad_id,
            squad_name = sq and util.utf8(dfhack.military.getSquadName(sq.id)) or nil,
            exists = (sq ~= nil),
            train = not not si.mode.train,
            sleep = not not si.mode.sleep,
            indiv_eq = not not si.mode.indiv_eq,
            squad_eq = not not si.mode.squad_eq,
        })
    end

    local entry = {
        zone_id = z.id,
        type = df.civzone_type[z.type] or tostring(z.type),
        name = util.utf8(z.name),
        pos = {x1 = z.x1, y1 = z.y1, x2 = z.x2, y2 = z.y2, z = z.z},
        active = not not z.spec_sub_flag.active,
        furniture = furniture,
        squads = util.arr(squads),
    }
    if z.type == df.civzone_type.ArcheryRange then
        local dx = z.zone_settings.archery.dir_x
        local dy = z.zone_settings.archery.dir_y
        entry.archery_direction = archery_dir_label(dx, dy)
        entry.archery_vector = {dx = dx, dy = dy}
    end
    return entry
end

function barracks_assign(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local out = {}
        for _, z in ipairs(df.global.world.buildings.other.ZONE_BARRACKS) do
            table.insert(out, inspect_mil_zone(z))
        end
        for _, z in ipairs(df.global.world.buildings.other.ZONE_ARCHERY_RANGE) do
            table.insert(out, inspect_mil_zone(z))
        end
        table.sort(out, function(a, b) return a.zone_id < b.zone_id end)
        return {count = #out, zones = util.arr(out)}
    end

    if action ~= 'set' then
        util.fail('INVALID_ARG', 'barracks_assign action must be list|set')
    end

    local zone_id = util.req_int(params, 'zone_id')
    local squad_id = util.req_int(params, 'squad_id')
    local z = util.resolve_building(zone_id)
    if not df.building_civzonest:is_instance(z) or
       (z.type ~= df.civzone_type.Barracks and z.type ~= df.civzone_type.ArcheryRange) then
        util.fail('INVALID_ARG', ('Building #%d is not a Barracks or ArcheryRange zone'):format(zone_id))
    end
    local sq = resolve_fort_squad(squad_id)

    -- Preserve existing flags for any omitted flag unless unlink=true
    local cur = {train = false, sleep = false, indiv_eq = false, squad_eq = false}
    for _, si in ipairs(z.squad_room_info) do
        if si.squad_id == sq.id then
            cur.train = not not si.mode.train
            cur.sleep = not not si.mode.sleep
            cur.indiv_eq = not not si.mode.indiv_eq
            cur.squad_eq = not not si.mode.squad_eq
            break
        end
    end

    local flags
    if params.unlink == true then
        flags = {train = false, sleep = false, indiv_eq = false, squad_eq = false}
    else
        flags = {
            train = (params.train ~= nil) and (not not params.train) or cur.train,
            sleep = (params.sleep ~= nil) and (not not params.sleep) or cur.sleep,
            indiv_eq = (params.indiv_eq ~= nil) and (not not params.indiv_eq) or cur.indiv_eq,
            squad_eq = (params.squad_eq ~= nil) and (not not params.squad_eq) or cur.squad_eq,
        }
    end

    if z.type == df.civzone_type.ArcheryRange and (flags.sleep or flags.indiv_eq or flags.squad_eq) then
        util.fail('INVALID_ARG', 'ArcheryRange zones only support train=true|false (sleep/indiv_eq/squad_eq apply to Barracks only)')
    end

    dfhack.military.updateRoomAssignments(sq.id, z.id, flags)

    -- If all flags are false (unlink), ensure zeroed entries are cleanly purged from both reciprocal vectors.
    local any_on = flags.train or flags.sleep or flags.indiv_eq or flags.squad_eq
    if not any_on then
        for i = #z.squad_room_info - 1, 0, -1 do
            if z.squad_room_info[i].squad_id == sq.id then
                local old = z.squad_room_info[i]
                z.squad_room_info:erase(i)
                old:delete()
            end
        end
        for i = #sq.rooms - 1, 0, -1 do
            if sq.rooms[i].building_id == z.id then
                local old = sq.rooms[i]
                sq.rooms:erase(i)
                old:delete()
            end
        end
    end

    mark_equipment_updates(sq, {'buildings', 'armor', 'helm', 'pants', 'gloves', 'shoes', 'shield', 'weapon'})

    return {
        action = 'set',
        zone_id = z.id,
        zone_type = df.civzone_type[z.type] or tostring(z.type),
        zone_name = util.utf8(z.name),
        squad_id = sq.id,
        squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
        linked = any_on,
        flags = flags,
    }
end

-- ---------------------------------------------------------------------------
-- 2. squad_uniform(params): get | set | templates | save_template | delete_template | refresh
-- ---------------------------------------------------------------------------

local UNIFORM_PRESETS = {
    metal_armor = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {indiv_choice = 'melee'},
    },
    leather_armor = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Leather'},
        head = {material_class = 'Leather'},
        pants = {material_class = 'Leather'},
        gloves = {material_class = 'Leather'},
        shoes = {material_class = 'Leather'},
        shield = {material_class = 'Leather'},
        weapon = {indiv_choice = 'melee'},
    },
    ranged_crossbow = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Leather'},
        head = {material_class = 'Leather'},
        pants = {material_class = 'Leather'},
        gloves = {material_class = 'Leather'},
        shoes = {material_class = 'Leather'},
        shield = {material_class = 'Leather'},
        weapon = {subtype = 'ITEM_WEAPON_CROSSBOW'},
    },
    ranged_crossbow_metal = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_CROSSBOW'},
    },
    melee_axe = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_AXE_BATTLE', material_class = 'WeaponMelee'},
    },
    melee_hammer = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_HAMMER_WAR', material_class = 'WeaponMelee'},
    },
    melee_spear = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_SPEAR', material_class = 'WeaponMelee'},
    },
    melee_sword = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_SWORD_SHORT', material_class = 'WeaponMelee'},
    },
    melee_mace = {
        exact_matches = true,
        replace_clothing = false,
        body = {material_class = 'Armor'},
        head = {material_class = 'Armor'},
        pants = {material_class = 'Armor'},
        gloves = {material_class = 'Armor'},
        shoes = {material_class = 'Armor'},
        shield = {material_class = 'Armor'},
        weapon = {subtype = 'ITEM_WEAPON_MACE', material_class = 'WeaponMelee'},
    },
    empty = {
        exact_matches = false,
        replace_clothing = false,
        body = false, head = false, pants = false, gloves = false,
        shoes = false, shield = false, weapon = false,
    },
    none = {
        exact_matches = false,
        replace_clothing = false,
        body = false, head = false, pants = false, gloves = false,
        shoes = false, shield = false, weapon = false,
    },
}

local function normalize_slot_entry(slot_key, raw)
    local meta = UNIFORM_SLOT_META[slot_key]
    if raw == false or raw == 'none' or raw == 'empty' then
        return {}
    end
    local items_in
    if type(raw) == 'table' and (#raw > 0 or next(raw) == nil) then
        items_in = raw
    else
        items_in = {raw}
    end
    local parsed = {}
    for _, entry in ipairs(items_in) do
        local spec = {
            item = -1,
            item_type = meta.item_type,
            item_subtype = -1,
            material_class = -1,
            mattype = -1,
            matindex = -1,
            color = -1,
            ic_any = false,
            ic_melee = false,
            ic_ranged = false,
        }
        if type(entry) == 'string' then
            local low = entry:lower()
            if low == 'any' then
                if slot_key == 'weapon' then spec.ic_any = true end
            elseif low == 'melee' then
                if slot_key ~= 'weapon' then
                    util.fail('INVALID_ARG', 'indiv_choice "melee" is only valid for weapon slot')
                end
                spec.ic_melee = true
            elseif low == 'ranged' then
                if slot_key ~= 'weapon' then
                    util.fail('INVALID_ARG', 'indiv_choice "ranged" is only valid for weapon slot')
                end
                spec.ic_ranged = true
            elseif low == 'metal' or low == 'leather' or low == 'cloth' or low == 'wood' or low == 'bone' then
                spec.material_class = resolve_material_class(low, meta.metal_cls)
            else
                spec.item_subtype = resolve_subtype_index(meta.def_cls, entry)
            end
        elseif type(entry) == 'table' then
            if entry.item_id ~= nil then
                local iid = math.floor(tonumber(entry.item_id))
                local it = df.item.find(iid)
                if not it then util.fail('NOT_FOUND', ('Specific uniform item #%d not found'):format(iid)) end
                if it:getType() ~= meta.item_type then
                    util.fail('INVALID_ARG', ('Item #%d (%s) does not match uniform slot "%s" (%s)'):format(
                        iid, df.item_type[it:getType()] or tostring(it:getType()), slot_key, df.item_type[meta.item_type]))
                end
                spec.item = it.id
                spec.item_subtype = it:getSubtype()
            else
                if entry.subtype ~= nil or entry.item_subtype ~= nil then
                    spec.item_subtype = resolve_subtype_index(meta.def_cls, entry.subtype ~= nil and entry.subtype or entry.item_subtype)
                end
                if entry.material ~= nil then
                    spec.mattype, spec.matindex = resolve_specific_material(entry.material)
                elseif entry.material_class ~= nil then
                    spec.material_class = resolve_material_class(entry.material_class, meta.metal_cls)
                end
                if entry.indiv_choice ~= nil then
                    local ic = tostring(entry.indiv_choice):lower()
                    if ic == 'any' then spec.ic_any = true
                    elseif ic == 'melee' then spec.ic_melee = true
                    elseif ic == 'ranged' then spec.ic_ranged = true
                    elseif ic ~= 'none' and ic ~= '' then
                        util.fail('INVALID_ARG', 'indiv_choice must be any|melee|ranged|none')
                    end
                end
                if entry.color ~= nil then
                    spec.color = math.floor(tonumber(entry.color))
                end
            end
        else
            util.fail('INVALID_ARG', ('Invalid uniform spec for slot "%s"'):format(slot_key))
        end
        table.insert(parsed, spec)
    end
    return parsed
end

local function clear_position_slot_specs(pos, slot_key)
    local meta = UNIFORM_SLOT_META[slot_key]
    local vec = pos.equipment.uniform[meta.cat]
    for i = #vec - 1, 0, -1 do
        local sp = vec[i]
        for j = #sp.assigned - 1, 0, -1 do
            local iid = sp.assigned[j]
            utils.erase_sorted(pos.equipment.assigned_items, iid)
            release_assigned_item_global(iid, meta.item_type)
        end
        vec:erase(i)
        sp:delete()
    end
end

local function apply_slot_specs_to_position(pos, slot_key, parsed_specs)
    local meta = UNIFORM_SLOT_META[slot_key]
    clear_position_slot_specs(pos, slot_key)
    local vec = pos.equipment.uniform[meta.cat]
    for _, p in ipairs(parsed_specs) do
        local ns = df.squad_uniform_spec:new()
        ns.item = p.item
        ns.item_type = p.item_type
        ns.item_subtype = p.item_subtype
        ns.material_class = p.material_class
        ns.mattype = p.mattype
        ns.matindex = p.matindex
        ns.color = p.color
        ns.indiv_choice.any = p.ic_any
        ns.indiv_choice.melee = p.ic_melee
        ns.indiv_choice.ranged = p.ic_ranged
        if p.item >= 0 then
            -- Bind specific item directly in C++ squad/equipment vectors (Lesson #75)
            bind_assigned_item_global(p.item, meta.item_type)
            utils.insert_sorted(ns.assigned, p.item)
            utils.insert_sorted(pos.equipment.assigned_items, p.item)
        end
        vec:insert('#', ns)
    end
end

local function serialize_uniform_spec(slot_key, sp)
    local meta = UNIFORM_SLOT_META[slot_key]
    local asgn = {}
    for _, iid in ipairs(sp.assigned) do
        local it = df.item.find(iid)
        table.insert(asgn, {
            item_id = iid,
            desc = it and util.utf8(dfhack.items.getDescription(it, 0, true)) or nil,
        })
    end
    local ic = nil
    if sp.indiv_choice.any then ic = 'any'
    elseif sp.indiv_choice.melee then ic = 'melee'
    elseif sp.indiv_choice.ranged then ic = 'ranged'
    end
    return {
        item_type = df.item_type[sp.item_type] or tostring(sp.item_type),
        item_subtype = subtype_id_from_index(meta.def_cls, sp.item_subtype),
        material_class = (sp.material_class >= 0) and (df.entity_material_category[sp.material_class] or tostring(sp.material_class)) or nil,
        material = describe_material(sp.mattype, sp.matindex),
        specific_item_id = (sp.item >= 0) and sp.item or nil,
        indiv_choice = ic,
        assigned_count = #asgn,
        assigned = util.arr(asgn),
    }
end

local function serialize_squad_uniform(sq, position_idx, occupied_only)
    local positions_out = {}
    local start_i = position_idx or 0
    local end_i = position_idx or (#sq.positions - 1)
    if start_i < 0 or end_i >= #sq.positions then
        util.fail('INVALID_ARG', ('position_idx %d out of range (0..%d)'):format(start_i, #sq.positions - 1))
    end
    for i = start_i, end_i do
        local pos = sq.positions[i]
        local u = resolve_unit_from_hf(pos.occupant)
        if not occupied_only or pos.occupant >= 0 then
            local worn_set = {}
            if u and not dfhack.units.isDead(u) then
                for _, inv in ipairs(u.inventory) do
                    if inv.mode == df.inv_item_role_type.Worn
                       or inv.mode == df.inv_item_role_type.Weapon
                       or inv.mode == df.inv_item_role_type.Strapped
                       or inv.mode == df.inv_item_role_type.Flask then
                        worn_set[inv.item.id] = true
                    end
                end
            end
            local specs = {}
            local specs_total, specs_assigned, items_worn, items_missing = 0, 0, 0, 0
            for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                local meta = UNIFORM_SLOT_META[skey]
                local arr_s = {}
                for _, sp in ipairs(pos.equipment.uniform[meta.cat]) do
                    specs_total = specs_total + 1
                    if #sp.assigned > 0 then
                        specs_assigned = specs_assigned + 1
                        local any_worn = false
                        for _, iid in ipairs(sp.assigned) do
                            if worn_set[iid] then any_worn = true break end
                        end
                        if any_worn then items_worn = items_worn + 1 else items_missing = items_missing + 1 end
                    else
                        items_missing = items_missing + 1
                    end
                    table.insert(arr_s, serialize_uniform_spec(skey, sp))
                end
                specs[skey] = util.arr(arr_s)
            end
            table.insert(positions_out, {
                slot = i,
                occupied = (pos.occupant >= 0),
                unit_id = u and u.id or nil,
                name = u and util.visible_unit_name(u) or nil,
                nickname = util.utf8(pos.equipment.nickname),
                exact_matches = not not pos.equipment.flags.exact_matches,
                replace_clothing = not not pos.equipment.flags.replace_clothing,
                containers = {
                    quiver_id = (pos.equipment.quiver >= 0) and pos.equipment.quiver or nil,
                    backpack_id = (pos.equipment.backpack >= 0) and pos.equipment.backpack or nil,
                    flask_id = (pos.equipment.flask >= 0) and pos.equipment.flask or nil,
                },
                labor_conflicts = util.arr(check_soldier_labor_conflicts(u)),
                equipped_summary = {
                    specs_total = specs_total,
                    specs_assigned = specs_assigned,
                    items_worn = items_worn,
                    items_missing = items_missing,
                },
                specs = specs,
            })
        end
    end
    return {
        squad_id = sq.id,
        squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
        uniform_priority = sq.uniform_priority,
        supplies = {
            carry_food = sq.supplies.carry_food,
            carry_water = sq.supplies.carry_water,
            carry_water_name = df.squad_water_level_type[sq.supplies.carry_water] or tostring(sq.supplies.carry_water),
        },
        positions = util.arr(positions_out),
    }
end

local function find_entity_uniform(ent, params)
    if params.template_id ~= nil then
        local tid = util.req_int(params, 'template_id')
        for idx, eu in ipairs(ent.uniforms) do
            if eu.id == tid then return eu, idx end
        end
        util.fail('NOT_FOUND', ('Entity uniform template #%d not found'):format(tid))
    end
    if params.template_name ~= nil then
        local target = tostring(params.template_name):lower()
        for idx, eu in ipairs(ent.uniforms) do
            if util.utf8(eu.name):lower() == target then return eu, idx end
        end
        util.fail('NOT_FOUND', ('Entity uniform template "%s" not found'):format(tostring(params.template_name)))
    end
    return nil, nil
end

local function specs_from_entity_uniform(eu)
    local out = {}
    for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
        local meta = UNIFORM_SLOT_META[skey]
        local list = {}
        local types = eu.uniform_item_types[meta.cat]
        local subs = eu.uniform_item_subtypes[meta.cat]
        local infos = eu.uniform_item_info[meta.cat]
        for i = 0, #types - 1 do
            local inf = infos[i]
            table.insert(list, {
                item = -1,
                item_type = types[i],
                item_subtype = subs[i],
                material_class = inf.material_class,
                mattype = inf.mattype,
                matindex = inf.matindex,
                color = inf.item_color,
                ic_any = not not inf.indiv_choice.any,
                ic_melee = not not inf.indiv_choice.melee,
                ic_ranged = not not inf.indiv_choice.ranged,
            })
        end
        out[skey] = list
    end
    return out
end

function squad_uniform(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local ent = df.global.plotinfo.main.fortress_entity
    if not ent then util.fail('NO_FORT', 'Fortress entity not found') end

    if action == 'templates' then
        local list = {}
        for _, eu in ipairs(ent.uniforms) do
            local cats = {}
            for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                local meta = UNIFORM_SLOT_META[skey]
                local items = {}
                local types = eu.uniform_item_types[meta.cat]
                local subs = eu.uniform_item_subtypes[meta.cat]
                local infos = eu.uniform_item_info[meta.cat]
                for i = 0, #types - 1 do
                    local inf = infos[i]
                    local ic = nil
                    if inf.indiv_choice.any then ic = 'any'
                    elseif inf.indiv_choice.melee then ic = 'melee'
                    elseif inf.indiv_choice.ranged then ic = 'ranged'
                    end
                    table.insert(items, {
                        item_type = df.item_type[types[i]] or tostring(types[i]),
                        item_subtype = subtype_id_from_index(meta.def_cls, subs[i]),
                        material_class = (inf.material_class >= 0) and (df.entity_material_category[inf.material_class] or tostring(inf.material_class)) or nil,
                        material = describe_material(inf.mattype, inf.matindex),
                        indiv_choice = ic,
                    })
                end
                cats[skey] = util.arr(items)
            end
            table.insert(list, {
                id = eu.id,
                name = util.utf8(eu.name),
                exact_matches = not not eu.flags.exact_matches,
                replace_clothing = not not eu.flags.replace_clothing,
                specs = cats,
            })
        end
        local presets = {}
        for k in pairs(UNIFORM_PRESETS) do table.insert(presets, k) end
        table.sort(presets)
        return {
            templates = util.arr(list),
            builtin_presets = util.arr(presets),
        }
    end

    if action == 'save_template' then
        local tname = util.req_str(params, 'name')
        local slot_specs = {}
        local exact_m = (params.exact_matches ~= nil) and (not not params.exact_matches) or true
        local replace_c = (params.replace_clothing ~= nil) and (not not params.replace_clothing) or false

        if params.squad_id ~= nil then
            local sq = resolve_fort_squad(util.req_int(params, 'squad_id'))
            local pidx = util.opt_int(params, 'position_idx', 0)
            if pidx < 0 or pidx >= #sq.positions then
                util.fail('INVALID_ARG', ('position_idx %d out of range'):format(pidx))
            end
            local pos = sq.positions[pidx]
            if params.exact_matches == nil then exact_m = not not pos.equipment.flags.exact_matches end
            if params.replace_clothing == nil then replace_c = not not pos.equipment.flags.replace_clothing end
            for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                local meta = UNIFORM_SLOT_META[skey]
                local l = {}
                for _, sp in ipairs(pos.equipment.uniform[meta.cat]) do
                    table.insert(l, {
                        item_type = sp.item_type,
                        item_subtype = sp.item_subtype,
                        material_class = sp.material_class,
                        mattype = sp.mattype,
                        matindex = sp.matindex,
                        color = sp.color,
                        ic_any = not not sp.indiv_choice.any,
                        ic_melee = not not sp.indiv_choice.melee,
                        ic_ranged = not not sp.indiv_choice.ranged,
                    })
                end
                slot_specs[skey] = l
            end
        else
            if params.preset ~= nil then
                local pname = tostring(params.preset):lower()
                local pr = UNIFORM_PRESETS[pname]
                if not pr then util.fail('INVALID_ARG', ('Unknown uniform preset "%s"'):format(pname)) end
                if params.exact_matches == nil then exact_m = pr.exact_matches end
                if params.replace_clothing == nil then replace_c = pr.replace_clothing end
                for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                    if pr[skey] ~= nil then
                        slot_specs[skey] = normalize_slot_entry(skey, pr[skey])
                    end
                end
            end
            for alias, skey in pairs(UNIFORM_PARAM_ALIASES) do
                if params[alias] ~= nil then
                    slot_specs[skey] = normalize_slot_entry(skey, params[alias])
                end
            end
        end

        local eu = nil
        local target_low = tname:lower()
        for _, existing in ipairs(ent.uniforms) do
            if util.utf8(existing.name):lower() == target_low then
                eu = existing
                break
            end
        end
        local created = false
        if not eu then
            eu = df.entity_uniform:new()
            eu.id = ent.next_uniform_id
            ent.next_uniform_id = ent.next_uniform_id + 1
            eu.name = util.df_str(tname)
            ent.uniforms:insert('#', eu)
            created = true
        end
        eu.flags.exact_matches = exact_m
        eu.flags.replace_clothing = replace_c
        for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
            local meta = UNIFORM_SLOT_META[skey]
            local types = eu.uniform_item_types[meta.cat]
            local subs = eu.uniform_item_subtypes[meta.cat]
            local infos = eu.uniform_item_info[meta.cat]
            for i = #infos - 1, 0, -1 do
                local old = infos[i]
                infos:erase(i)
                old:delete()
            end
            types:resize(0)
            subs:resize(0)
            for _, p in ipairs(slot_specs[skey] or {}) do
                types:insert('#', p.item_type)
                subs:insert('#', p.item_subtype)
                local inf = df.entity_uniform_item:new()
                inf.armorlevel = -1
                inf.material_class = p.material_class
                inf.mattype = p.mattype
                inf.matindex = p.matindex
                inf.item_color = p.color
                inf.indiv_choice.any = p.ic_any
                inf.indiv_choice.melee = p.ic_melee
                inf.indiv_choice.ranged = p.ic_ranged
                infos:insert('#', inf)
            end
        end
        return {
            action = 'save_template',
            created = created,
            template_id = eu.id,
            name = util.utf8(eu.name),
            exact_matches = not not eu.flags.exact_matches,
            replace_clothing = not not eu.flags.replace_clothing,
        }
    end

    if action == 'delete_template' then
        local eu, idx = find_entity_uniform(ent, params)
        if not eu then
            util.fail('INVALID_ARG', 'delete_template requires template_id or template_name')
        end
        local tid, tname = eu.id, util.utf8(eu.name)
        for cat = 0, 6 do
            local infos = eu.uniform_item_info[cat]
            for i = #infos - 1, 0, -1 do
                local old = infos[i]
                infos:erase(i)
                old:delete()
            end
        end
        ent.uniforms:erase(idx)
        eu:delete()
        return {action = 'delete_template', template_id = tid, name = tname, deleted = true}
    end

    if action == 'refresh' then
        local targets = {}
        if params.squad_id ~= nil then
            table.insert(targets, resolve_fort_squad(util.req_int(params, 'squad_id')))
        else
            local gid = df.global.plotinfo.group_id
            for _, sq in ipairs(df.global.world.squads.all) do
                if sq.entity_id == gid then table.insert(targets, sq) end
            end
        end
        local reports = {}
        for _, sq in ipairs(targets) do
            local freed_claims, stale_assigned, labor_warnings = 0, 0, {}
            for slot_i, pos in ipairs(sq.positions) do
                local u = resolve_unit_from_hf(pos.occupant)
                local u_conflicts = check_soldier_labor_conflicts(u)
                if #u_conflicts > 0 then
                    table.insert(labor_warnings, {
                        slot = slot_i,
                        unit_id = u.id,
                        name = util.visible_unit_name(u),
                        labors = util.arr(u_conflicts),
                    })
                end
                local valid_claims = {}
                for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
                    local meta = UNIFORM_SLOT_META[skey]
                    for _, sp in ipairs(pos.equipment.uniform[meta.cat]) do
                        for j = #sp.assigned - 1, 0, -1 do
                            local iid = sp.assigned[j]
                            local it = df.item.find(iid)
                            local holder = it and dfhack.items.getHolderUnit(it) or nil
                            local bad = (not it) or it.flags.garbage_collect or it.flags.forbid or it.flags.dump
                                or (holder ~= nil and (not u or holder.id ~= u.id))
                            if bad then
                                sp.assigned:erase(j)
                                utils.erase_sorted(pos.equipment.assigned_items, iid)
                                release_assigned_item_global(iid, meta.item_type)
                                freed_claims = freed_claims + 1
                            else
                                valid_claims[iid] = true
                            end
                        end
                    end
                end
                for _, cfield in ipairs({'quiver', 'backpack', 'flask'}) do
                    local cid = pos.equipment[cfield]
                    if cid >= 0 then
                        local it = df.item.find(cid)
                        local holder = it and dfhack.items.getHolderUnit(it) or nil
                        if (not it) or it.flags.garbage_collect or (holder ~= nil and (not u or holder.id ~= u.id)) then
                            pos.equipment[cfield] = -1
                            utils.erase_sorted(pos.equipment.assigned_items, cid)
                            release_assigned_item_global(cid)
                            freed_claims = freed_claims + 1
                        else
                            valid_claims[cid] = true
                        end
                    end
                end
                for j = #pos.equipment.assigned_items - 1, 0, -1 do
                    local iid = pos.equipment.assigned_items[j]
                    if not valid_claims[iid] then
                        pos.equipment.assigned_items:erase(j)
                        release_assigned_item_global(iid)
                        stale_assigned = stale_assigned + 1
                    end
                end
            end
            mark_equipment_updates(sq)
            table.insert(reports, {
                squad_id = sq.id,
                squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
                freed_claims = freed_claims,
                purged_stale_assigned = stale_assigned,
                labor_warnings = util.arr(labor_warnings),
            })
        end
        return {action = 'refresh', squads = util.arr(reports)}
    end

    if action == 'get' then
        if params.squad_id == nil then
            local all_out = {}
            local gid = df.global.plotinfo.group_id
            for _, sq in ipairs(df.global.world.squads.all) do
                if sq.entity_id == gid then
                    table.insert(all_out, serialize_squad_uniform(sq, nil, params.occupied_only == true))
                end
            end
            return {squads = util.arr(all_out)}
        end
        local sq = resolve_fort_squad(util.req_int(params, 'squad_id'))
        local pidx = params.position_idx ~= nil and util.req_int(params, 'position_idx') or nil
        return serialize_squad_uniform(sq, pidx, params.occupied_only == true)
    end

    if action ~= 'set' then
        util.fail('INVALID_ARG', 'squad_uniform action must be get|set|templates|save_template|delete_template|refresh')
    end

    local sq = resolve_fort_squad(util.req_int(params, 'squad_id'))
    local pidx = params.position_idx ~= nil and util.req_int(params, 'position_idx') or nil
    local start_i = pidx or 0
    local end_i = pidx or (#sq.positions - 1)
    if start_i < 0 or end_i >= #sq.positions then
        util.fail('INVALID_ARG', ('position_idx %d out of range (0..%d)'):format(start_i, #sq.positions - 1))
    end

    local resolved_slots = {}
    local preset_exact, preset_replace = nil, nil

    if params.template_id ~= nil or params.template_name ~= nil then
        local eu = find_entity_uniform(ent, params)
        resolved_slots = specs_from_entity_uniform(eu)
        preset_exact = not not eu.flags.exact_matches
        preset_replace = not not eu.flags.replace_clothing
    elseif params.preset ~= nil then
        local pname = tostring(params.preset):lower()
        local pr = UNIFORM_PRESETS[pname]
        if not pr then
            local valid = {}
            for k in pairs(UNIFORM_PRESETS) do table.insert(valid, k) end
            table.sort(valid)
            util.fail('INVALID_ARG', ('Unknown uniform preset "%s". Valid: %s'):format(pname, table.concat(valid, ', ')))
        end
        preset_exact = pr.exact_matches
        preset_replace = pr.replace_clothing
        for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
            if pr[skey] ~= nil then
                resolved_slots[skey] = normalize_slot_entry(skey, pr[skey])
            end
        end
    end

    -- Explicit slot overrides (can be combined with preset/template or used standalone)
    for alias, skey in pairs(UNIFORM_PARAM_ALIASES) do
        if params[alias] ~= nil then
            resolved_slots[skey] = normalize_slot_entry(skey, params[alias])
        end
    end

    local exact_val = (params.exact_matches ~= nil) and (not not params.exact_matches) or preset_exact
    local replace_val = (params.replace_clothing ~= nil) and (not not params.replace_clothing) or preset_replace

    local updated_cats = {}
    for i = start_i, end_i do
        local pos = sq.positions[i]
        for skey, spec_list in pairs(resolved_slots) do
            apply_slot_specs_to_position(pos, skey, spec_list)
            updated_cats[UNIFORM_SLOT_META[skey].upd] = true
        end
        if exact_val ~= nil then
            pos.equipment.flags.exact_matches = exact_val
        end
        if replace_val ~= nil then
            pos.equipment.flags.replace_clothing = replace_val
        end
        if params.nickname ~= nil and pidx ~= nil then
            pos.equipment.nickname = util.df_str(params.nickname)
        end
    end

    -- Squad-level supplies (carry_food 0..2, carry_water 0..2 or enum name)
    if params.carry_food ~= nil then
        local cf = util.req_int(params, 'carry_food')
        if cf < 0 or cf > 2 then
            util.fail('INVALID_ARG', 'carry_food must be 0, 1, or 2')
        end
        sq.supplies.carry_food = cf
        updated_cats['backpack'] = true
    end
    if params.carry_water ~= nil then
        local cw
        if type(params.carry_water) == 'number' then
            cw = math.floor(params.carry_water)
            if df.squad_water_level_type[cw] == nil or cw < 0 then
                util.fail('INVALID_ARG', 'carry_water must be 0 (NoWater), 1 (Water), or 2 (AnyDrink)')
            end
        else
            cw = WATER_LEVELS[tostring(params.carry_water):lower()]
            if cw == nil then
                util.fail('INVALID_ARG', 'carry_water must be 0|1|2 or none|water|any_drink')
            end
        end
        sq.supplies.carry_water = cw
        updated_cats['flask'] = true
    end

    -- Trigger DF C++ equipment + quiver/ammo refresh
    local upd_list = {'quiver', 'ammo'}
    for k in pairs(updated_cats) do table.insert(upd_list, k) end
    if #upd_list == 2 then
        -- Flags-only update still requires re-evaluating all slots
        mark_equipment_updates(sq)
    else
        mark_equipment_updates(sq, upd_list)
    end

    local result = serialize_squad_uniform(sq, pidx, false)
    result.action = 'set'
    return result
end

-- ---------------------------------------------------------------------------
-- 3. squad_ammo(params): get | set | add | clear (Squad & Hunter Ammunition)
-- ---------------------------------------------------------------------------

local function serialize_ammo_vec(vec)
    local out = {}
    for i, a in ipairs(vec) do
        local total_bolts = 0
        for _, iid in ipairs(a.assigned) do
            local it = df.item.find(iid)
            if it then total_bolts = total_bolts + it:getStackSize() end
        end
        table.insert(out, {
            index = i,
            item_type = df.item_type[a.item_type] or tostring(a.item_type),
            item_subtype = subtype_id_from_index(df.itemdef_ammost, a.item_subtype),
            material_class = (a.material_class >= 0) and (df.entity_material_category[a.material_class] or tostring(a.material_class)) or nil,
            material = describe_material(a.mattype, a.matindex),
            amount = a.amount,
            use_combat = not not a.flags.use_combat,
            use_training = not not a.flags.use_training,
            assigned_stacks = #a.assigned,
            assigned_bolts_total = total_bolts,
        })
    end
    return out
end

local function clear_ammo_spec_at(vec, idx, sq)
    local spec = vec[idx]
    for j = #spec.assigned - 1, 0, -1 do
        local iid = spec.assigned[j]
        if sq then
            for k = #sq.ammo.ammo_items - 1, 0, -1 do
                if sq.ammo.ammo_items[k] == iid then
                    sq.ammo.ammo_items:erase(k)
                    if k < #sq.ammo.ammo_units then
                        sq.ammo.ammo_units:erase(k)
                    end
                end
            end
        end
        release_assigned_item_global(iid, df.item_type.AMMO)
    end
    vec:erase(idx)
    spec:delete()
end

local function parse_ammo_spec(raw)
    if type(raw) ~= 'table' then
        util.fail('INVALID_ARG', 'Ammo spec must be an object')
    end
    local amount = raw.amount ~= nil and math.floor(tonumber(raw.amount)) or nil
    if not amount or amount <= 0 then
        util.fail('INVALID_ARG', 'Ammo spec requires positive integer "amount"')
    end
    local sub_raw = raw.subtype ~= nil and raw.subtype or (raw.item_subtype ~= nil and raw.item_subtype or 'ITEM_AMMO_BOLTS')
    local sub_idx = resolve_subtype_index(df.itemdef_ammost, sub_raw)
    local mt, mi = -1, -1
    local mat_cls = -1
    if raw.material ~= nil then
        mt, mi = resolve_specific_material(raw.material)
    elseif raw.material_class ~= nil then
        mat_cls = resolve_material_class(raw.material_class, df.entity_material_category.AmmoMetal)
    end
    local use_combat = (raw.use_combat ~= nil) and (not not raw.use_combat)
        or ((raw.combat ~= nil) and (not not raw.combat))
    local use_training = (raw.use_training ~= nil) and (not not raw.use_training)
        or ((raw.training ~= nil) and (not not raw.training))
    if raw.use_combat == nil and raw.combat == nil and raw.use_training == nil and raw.training == nil then
        use_combat = true
        use_training = true
    end
    if not use_combat and not use_training then
        util.fail('INVALID_ARG', 'Ammo spec must enable at least one of use_combat/combat or use_training/training')
    end
    return {
        item_type = df.item_type.AMMO,
        item_subtype = sub_idx,
        material_class = mat_cls,
        mattype = mt,
        matindex = mi,
        amount = amount,
        use_combat = use_combat,
        use_training = use_training,
    }
end

local function append_ammo_spec(vec, parsed)
    local a = df.squad_ammo_spec:new()
    a.item_type = parsed.item_type
    a.item_subtype = parsed.item_subtype
    a.material_class = parsed.material_class
    a.mattype = parsed.mattype
    a.matindex = parsed.matindex
    a.amount = parsed.amount
    a.flags.use_combat = parsed.use_combat
    a.flags.use_training = parsed.use_training
    vec:insert('#', a)
end

function squad_ammo(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local is_hunters = (tostring(params.target or ''):lower() == 'hunters')
    local sq = nil
    local ammo_vec
    if is_hunters then
        ammo_vec = df.global.plotinfo.equipment.hunter_ammunition
    else
        sq = resolve_fort_squad(util.req_int(params, 'squad_id'))
        ammo_vec = sq.ammo.ammunition
    end

    if action == 'get' then
        local out = {
            target = is_hunters and 'hunters' or 'squad',
            squad_id = sq and sq.id or nil,
            squad_name = sq and util.utf8(dfhack.military.getSquadName(sq.id)) or nil,
            ammunition = util.arr(serialize_ammo_vec(ammo_vec)),
        }
        if sq then
            local quivers = {}
            for slot_i, pos in ipairs(sq.positions) do
                if pos.occupant >= 0 then
                    local u = resolve_unit_from_hf(pos.occupant)
                    local q = (pos.equipment.quiver >= 0) and df.item.find(pos.equipment.quiver) or nil
                    local bolts = 0
                    if q then
                        for _, ci in ipairs(dfhack.items.getContainedItems(q) or {}) do
                            if df.item_ammost:is_instance(ci) then
                                bolts = bolts + ci:getStackSize()
                            end
                        end
                    end
                    table.insert(quivers, {
                        slot = slot_i,
                        unit_id = u and u.id or nil,
                        name = u and util.visible_unit_name(u) or nil,
                        has_quiver = (q ~= nil),
                        bolts_in_quiver = bolts,
                    })
                end
            end
            out.quivers = util.arr(quivers)
        end
        return out
    end

    if action == 'clear' then
        if params.spec_idx ~= nil then
            local sidx = util.req_int(params, 'spec_idx')
            if sidx < 0 or sidx >= #ammo_vec then
                util.fail('INVALID_ARG', ('spec_idx %d out of bounds (0..%d)'):format(sidx, #ammo_vec - 1))
            end
            clear_ammo_spec_at(ammo_vec, sidx, sq)
        else
            for i = #ammo_vec - 1, 0, -1 do
                clear_ammo_spec_at(ammo_vec, i, sq)
            end
        end
        mark_equipment_updates(sq, {'ammo', 'quiver'})
        return {
            action = 'clear',
            target = is_hunters and 'hunters' or 'squad',
            squad_id = sq and sq.id or nil,
            ammunition = util.arr(serialize_ammo_vec(ammo_vec)),
        }
    end

    if action == 'add' then
        local parsed = parse_ammo_spec(params.spec or params)
        append_ammo_spec(ammo_vec, parsed)
        mark_equipment_updates(sq, {'ammo', 'quiver'})
        return {
            action = 'add',
            target = is_hunters and 'hunters' or 'squad',
            squad_id = sq and sq.id or nil,
            ammunition = util.arr(serialize_ammo_vec(ammo_vec)),
        }
    end

    if action == 'set' then
        local parsed_list = {}
        if type(params.specs) == 'table' then
            for _, raw in ipairs(params.specs) do
                table.insert(parsed_list, parse_ammo_spec(raw))
            end
        elseif params.combat_bolts ~= nil or params.training_bolts ~= nil then
            if params.combat_bolts ~= nil then
                local cb = params.combat_bolts
                if type(cb) == 'number' then
                    table.insert(parsed_list, parse_ammo_spec({amount = cb, material_class = 'AmmoMetal', use_combat = true, use_training = false}))
                else
                    local copy = {}
                    for k, v in pairs(cb) do copy[k] = v end
                    if copy.use_combat == nil and copy.combat == nil then copy.use_combat = true end
                    if copy.use_training == nil and copy.training == nil then copy.use_training = false end
                    table.insert(parsed_list, parse_ammo_spec(copy))
                end
            end
            if params.training_bolts ~= nil then
                local tb = params.training_bolts
                if type(tb) == 'number' then
                    table.insert(parsed_list, parse_ammo_spec({amount = tb, material_class = 'Wood', use_combat = false, use_training = true}))
                else
                    local copy = {}
                    for k, v in pairs(tb) do copy[k] = v end
                    if copy.use_combat == nil and copy.combat == nil then copy.use_combat = false end
                    if copy.use_training == nil and copy.training == nil then copy.use_training = true end
                    table.insert(parsed_list, parse_ammo_spec(copy))
                end
            end
        else
            table.insert(parsed_list, parse_ammo_spec(params))
        end

        for i = #ammo_vec - 1, 0, -1 do
            clear_ammo_spec_at(ammo_vec, i, sq)
        end
        for _, p in ipairs(parsed_list) do
            append_ammo_spec(ammo_vec, p)
        end
        mark_equipment_updates(sq, {'ammo', 'quiver'})
        return {
            action = 'set',
            target = is_hunters and 'hunters' or 'squad',
            squad_id = sq and sq.id or nil,
            ammunition = util.arr(serialize_ammo_vec(ammo_vec)),
        }
    end

    util.fail('INVALID_ARG', 'squad_ammo action must be get|set|add|clear')
end

-- ---------------------------------------------------------------------------
-- 4. squad_schedule(params): get | set | set_routine | create_routine | rename_routine | delete_routine
-- ---------------------------------------------------------------------------

local function resolve_routine_idx(sq, params, default_idx)
    local routines = df.global.plotinfo.alerts.routines
    if params.routine_idx ~= nil then
        local ri = util.req_int(params, 'routine_idx')
        if ri < 0 or ri >= #sq.schedule.routine then
            util.fail('INVALID_ARG', ('routine_idx %d out of range (0..%d)'):format(ri, #sq.schedule.routine - 1))
        end
        return ri
    end
    if params.routine_name ~= nil then
        local target = tostring(params.routine_name):lower()
        for idx, r in ipairs(routines) do
            if util.utf8(r.name):lower() == target and idx < #sq.schedule.routine then
                return idx
            end
        end
        util.fail('NOT_FOUND', ('Routine "%s" not found'):format(tostring(params.routine_name)))
    end
    if default_idx ~= nil then return default_idx end
    util.fail('INVALID_ARG', 'routine_idx or routine_name is required')
end

local function serialize_schedule_order(so)
    local o = so.order
    local info = {
        min_count = so.min_count,
        type = 'unknown',
    }
    local targeted = {}
    for i = 0, #so.positions - 1 do
        if so.positions[i] then table.insert(targeted, i) end
    end
    if #targeted > 0 then
        info.positions = util.arr(targeted)
    end
    if o then
        if df.squad_order_trainst:is_instance(o) then
            info.type = 'train'
        elseif df.squad_order_defend_burrowsst:is_instance(o) then
            info.type = 'defend_burrows'
            local b_list = {}
            for _, bid in ipairs(o.burrows) do
                local bw = df.burrow.find(bid)
                table.insert(b_list, {id = bid, name = bw and util.utf8(bw.name) or nil})
            end
            info.burrows = util.arr(b_list)
        elseif df.squad_order_patrol_routest:is_instance(o) then
            info.type = 'patrol_route'
            info.route_id = o.route_id
            for _, r in ipairs(df.global.plotinfo.waypoints.routes) do
                if r.id == o.route_id then info.route_name = util.utf8(r.name) break end
            end
        elseif df.squad_order_movest:is_instance(o) then
            info.type = 'move'
            info.pos = util.pos_tbl(o.pos)
        else
            info.type = tostring(o._type)
        end
    end
    return info
end

local function serialize_routine(sq, ri)
    local rt = sq.schedule.routine[ri]
    local g_rt = (ri < #df.global.plotinfo.alerts.routines) and df.global.plotinfo.alerts.routines[ri] or nil
    local months = {}
    for m = 0, #rt.month - 1 do
        local e = rt.month[m]
        local ords = {}
        for _, so in ipairs(e.orders) do
            table.insert(ords, serialize_schedule_order(so))
        end
        table.insert(months, {
            month_idx = m,
            month_name = MONTH_NAMES[m] or tostring(m),
            sleep_mode = df.squad_sleep_option_type[e.sleep_mode] or tostring(e.sleep_mode),
            uniform_mode = df.squad_civilian_uniform_type[e.uniform_mode] or tostring(e.uniform_mode),
            orders = util.arr(ords),
        })
    end
    return {
        routine_idx = ri,
        routine_name = g_rt and util.utf8(g_rt.name) or ('Routine #' .. tostring(ri)),
        active = (sq.cur_routine_idx == ri),
        months = util.arr(months),
    }
end

local function parse_month_list(raw_months, max_months)
    if raw_months == nil then
        local all = {}
        for m = 0, max_months - 1 do table.insert(all, m) end
        return all
    end
    if type(raw_months) == 'number' or type(raw_months) == 'string' then
        raw_months = {raw_months}
    end
    if type(raw_months) ~= 'table' or #raw_months == 0 then
        util.fail('INVALID_ARG', 'months must be a non-empty array of month indices (0..11) or names (Granite..Obsidian)')
    end
    local seen, out = {}, {}
    for _, v in ipairs(raw_months) do
        local idx
        if type(v) == 'number' then
            idx = math.floor(v)
        elseif MONTH_NAME_TO_IDX[tostring(v):lower()] ~= nil then
            idx = MONTH_NAME_TO_IDX[tostring(v):lower()]
        else
            idx = tonumber(v) and math.floor(tonumber(v)) or nil
        end
        if idx == nil or idx < 0 or idx >= max_months then
            util.fail('INVALID_ARG', ('Invalid month "%s" (expected 0..%d or Granite..Obsidian)'):format(tostring(v), max_months - 1))
        end
        if not seen[idx] then
            seen[idx] = true
            table.insert(out, idx)
        end
    end
    return out
end

local function build_schedule_order(sq, spec)
    local otype = tostring(spec.type or spec.order or ''):lower()
    local min_count = spec.min_count ~= nil and math.floor(tonumber(spec.min_count)) or #sq.positions
    if min_count < 0 or min_count > #sq.positions then
        util.fail('INVALID_ARG', ('min_count %d must be between 0 and %d'):format(min_count, #sq.positions))
    end

    local order_obj
    if otype == 'train' then
        order_obj = df.squad_order_trainst:new()
    elseif otype == 'defend_burrow' or otype == 'defend_burrows' then
        local b_ids = {}
        if type(spec.burrow_ids) == 'table' then
            for _, raw_id in ipairs(spec.burrow_ids) do
                local bw = find_burrow({burrow_id = raw_id})
                table.insert(b_ids, bw.id)
            end
        end
        if type(spec.burrow_names) == 'table' then
            for _, bn in ipairs(spec.burrow_names) do
                local bw = find_burrow({name = bn})
                table.insert(b_ids, bw.id)
            end
        end
        if spec.burrow_id ~= nil then
            local bw = find_burrow({burrow_id = spec.burrow_id})
            table.insert(b_ids, bw.id)
        end
        if spec.burrow_name ~= nil then
            local bw = find_burrow({name = spec.burrow_name})
            table.insert(b_ids, bw.id)
        end
        if #b_ids == 0 then
            util.fail('INVALID_ARG', 'defend_burrows schedule order requires burrow_name/burrow_id or burrow_names/burrow_ids')
        end
        order_obj = df.squad_order_defend_burrowsst:new()
        for _, bid in ipairs(b_ids) do
            order_obj.burrows:insert('#', bid)
        end
    elseif otype == 'patrol' or otype == 'patrol_route' then
        local rid = util.req_int(spec, 'route_id')
        local found = nil
        for _, r in ipairs(df.global.plotinfo.waypoints.routes) do
            if r.id == rid then found = r break end
        end
        if not found then util.fail('NOT_FOUND', ('Patrol route #%d not found'):format(rid)) end
        if #found.points == 0 then util.fail('BLOCKED', ('Patrol route #%d has no waypoints'):format(rid)) end
        order_obj = df.squad_order_patrol_routest:new()
        order_obj.route_id = found.id
    elseif otype == 'move' or otype == 'station' then
        local pos = util.req_pos(spec, 'pos')
        if not util.tile_visible(pos) then
            util.fail('BLOCKED', ('Position (%d,%d,%d) is hidden (fog of war)'):format(pos.x, pos.y, pos.z))
        end
        order_obj = df.squad_order_movest:new()
        order_obj.pos = pos
    else
        util.fail('INVALID_ARG', ('Unsupported schedule order type "%s" (valid: train|defend_burrows|patrol_route|move)'):format(otype))
    end

    local so = df.squad_schedule_order:new()
    so.order = order_obj
    so.min_count = min_count
    so.positions:resize(#sq.positions)
    for i = 0, #sq.positions - 1 do
        so.positions[i] = false
    end
    if type(spec.positions) == 'table' then
        for _, raw_slot in ipairs(spec.positions) do
            local slot = math.floor(tonumber(raw_slot))
            if slot < 0 or slot >= #sq.positions then
                so.order:delete()
                so:delete()
                util.fail('INVALID_ARG', ('Schedule order position slot %d out of range (0..%d)'):format(slot, #sq.positions - 1))
            end
            so.positions[slot] = true
        end
    end
    return so
end

local function clear_month_orders(entry)
    for i = #entry.orders - 1, 0, -1 do
        local old_so = entry.orders[i]
        entry.orders:erase(i)
        if old_so.order then old_so.order:delete() end
        old_so:delete()
    end
    for i = 0, #entry.order_assignments - 1 do
        entry.order_assignments[i].assigned_order_idx = -1
    end
end

function squad_schedule(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local alerts = df.global.plotinfo.alerts

    if action == 'create_routine' then
        local name = util.req_str(params, 'name')
        local mr = df.military_routinest:new()
        mr.id = alerts.next_routine_id
        alerts.next_routine_id = alerts.next_routine_id + 1
        mr.name = util.df_str(name)
        alerts.routines:insert('#', mr)
        local new_idx = #alerts.routines - 1

        local gid = df.global.plotinfo.group_id
        local synced = 0
        for _, sq in ipairs(df.global.world.squads.all) do
            if sq.entity_id == gid then
                while #sq.schedule.routine <= new_idx do
                    local srs = df.squad_routine_schedulest:new()
                    for m = 0, #srs.month - 1 do
                        srs.month[m].sleep_mode = df.squad_sleep_option_type.AnywhereAtWill
                        srs.month[m].uniform_mode = df.squad_civilian_uniform_type.Regular
                        while #srs.month[m].order_assignments < #sq.positions do
                            local mp = df.squad_month_positionst:new()
                            mp.assigned_order_idx = -1
                            srs.month[m].order_assignments:insert('#', mp)
                        end
                    end
                    sq.schedule.routine:insert('#', srs)
                end
                synced = synced + 1
            end
        end
        return {
            action = 'create_routine',
            routine_idx = new_idx,
            routine_id = mr.id,
            name = util.utf8(mr.name),
            squads_synced = synced,
        }
    end

    if action == 'rename_routine' then
        local ri = util.req_int(params, 'routine_idx')
        local name = util.req_str(params, 'name')
        if ri < 0 or ri >= #alerts.routines then
            util.fail('INVALID_ARG', ('routine_idx %d out of range (0..%d)'):format(ri, #alerts.routines - 1))
        end
        local old_name = util.utf8(alerts.routines[ri].name)
        alerts.routines[ri].name = util.df_str(name)
        return {
            action = 'rename_routine',
            routine_idx = ri,
            old_name = old_name,
            name = util.utf8(alerts.routines[ri].name),
        }
    end

    if action == 'delete_routine' then
        local ri = util.req_int(params, 'routine_idx')
        if ri < 4 then
            util.fail('BLOCKED', 'Cannot delete built-in DF routines 0..3 (Off duty, Staggered training, Constant training, Ready)')
        end
        if ri >= #alerts.routines then
            util.fail('NOT_FOUND', ('routine_idx %d out of range (0..%d)'):format(ri, #alerts.routines - 1))
        end
        local old = alerts.routines[ri]
        local old_name = util.utf8(old.name)
        alerts.routines:erase(ri)
        old:delete()

        local gid = df.global.plotinfo.group_id
        for _, sq in ipairs(df.global.world.squads.all) do
            if sq.entity_id == gid then
                if ri < #sq.schedule.routine then
                    local srs = sq.schedule.routine[ri]
                    for m = 0, #srs.month - 1 do
                        clear_month_orders(srs.month[m])
                    end
                    sq.schedule.routine:erase(ri)
                    srs:delete()
                end
                if sq.cur_routine_idx == ri then
                    sq.cur_routine_idx = 0
                elseif sq.cur_routine_idx > ri then
                    sq.cur_routine_idx = sq.cur_routine_idx - 1
                end
            end
        end
        return {action = 'delete_routine', routine_idx = ri, name = old_name, deleted = true}
    end

    local sq = resolve_fort_squad(util.req_int(params, 'squad_id'))

    if action == 'get' then
        local all_routines = {}
        for i, r in ipairs(alerts.routines) do
            table.insert(all_routines, {idx = i, id = r.id, name = util.utf8(r.name)})
        end
        local out = {
            squad_id = sq.id,
            squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
            cur_routine_idx = sq.cur_routine_idx,
            cur_routine_name = (sq.cur_routine_idx >= 0 and sq.cur_routine_idx < #alerts.routines)
                and util.utf8(alerts.routines[sq.cur_routine_idx].name) or nil,
            global_routines = util.arr(all_routines),
        }
        if params.routine_idx == 'all' then
            local rts = {}
            for ri = 0, #sq.schedule.routine - 1 do
                table.insert(rts, serialize_routine(sq, ri))
            end
            out.routines = util.arr(rts)
        else
            local ri = resolve_routine_idx(sq, params, sq.cur_routine_idx)
            out.routine = serialize_routine(sq, ri)
        end
        return out
    end

    if action == 'set_routine' then
        local ri = resolve_routine_idx(sq, params, nil)
        local prev = sq.cur_routine_idx
        sq.cur_routine_idx = ri
        return {
            action = 'set_routine',
            squad_id = sq.id,
            squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
            previous_routine_idx = prev,
            cur_routine_idx = ri,
            cur_routine_name = (ri < #alerts.routines) and util.utf8(alerts.routines[ri].name) or nil,
        }
    end

    if action ~= 'set' then
        util.fail('INVALID_ARG', 'squad_schedule action must be get|set|set_routine|create_routine|rename_routine|delete_routine')
    end

    local ri = resolve_routine_idx(sq, params, sq.cur_routine_idx)
    local rt = sq.schedule.routine[ri]
    local months = parse_month_list(params.months, #rt.month)

    local sleep_val = nil
    if params.sleep_mode ~= nil then
        sleep_val = SLEEP_MODES[tostring(params.sleep_mode):lower()]
        if sleep_val == nil then
            util.fail('INVALID_ARG', 'sleep_mode must be none|anywhere|barracks_at_will|barracks_at_need')
        end
    end

    local unif_val = nil
    if params.uniform_mode ~= nil then
        unif_val = UNIFORM_MODES[tostring(params.uniform_mode):lower()]
        if unif_val == nil then
            util.fail('INVALID_ARG', 'uniform_mode must be none|regular|civilian')
        end
    end

    -- Determine order update mode: explicit orders list, single shorthand order, or min_count-only patch
    local replace_orders = false
    local order_specs = nil
    if params.orders ~= nil then
        if type(params.orders) ~= 'table' then
            util.fail('INVALID_ARG', 'orders must be an array of order objects (or [] to clear)')
        end
        replace_orders = true
        order_specs = params.orders
    elseif params.order ~= nil then
        replace_orders = true
        local oname = tostring(params.order):lower()
        if oname == 'off_duty' or oname == 'clear' or oname == 'none' then
            order_specs = {}
        else
            order_specs = {{
                type = oname,
                min_count = params.min_count,
                burrow_name = params.burrow_name,
                burrow_id = params.burrow_id,
                burrow_names = params.burrow_names,
                burrow_ids = params.burrow_ids,
                route_id = params.route_id,
                pos = params.pos,
                positions = params.positions,
            }}
        end
    end

    local patch_min = nil
    if not replace_orders and params.min_count ~= nil then
        patch_min = util.req_int(params, 'min_count')
        if patch_min < 0 or patch_min > #sq.positions then
            util.fail('INVALID_ARG', ('min_count %d must be between 0 and %d'):format(patch_min, #sq.positions))
        end
    end

    -- Validate all order specs up front before mutating any month (Fail-Fast atomicity)
    if replace_orders then
        for _, m in ipairs(months) do
            local built = {}
            for _, spec in ipairs(order_specs) do
                table.insert(built, build_schedule_order(sq, spec))
            end
            local entry = rt.month[m]
            clear_month_orders(entry)
            for _, so in ipairs(built) do
                entry.orders:insert('#', so)
            end
        end
    elseif patch_min ~= nil then
        for _, m in ipairs(months) do
            local entry = rt.month[m]
            for _, so in ipairs(entry.orders) do
                so.min_count = patch_min
            end
        end
    end

    for _, m in ipairs(months) do
        local entry = rt.month[m]
        if sleep_val ~= nil then entry.sleep_mode = sleep_val end
        if unif_val ~= nil then entry.uniform_mode = unif_val end
    end

    if params.activate == true then
        sq.cur_routine_idx = ri
    end

    return {
        action = 'set',
        squad_id = sq.id,
        squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
        cur_routine_idx = sq.cur_routine_idx,
        months_updated = util.arr(months),
        routine = serialize_routine(sq, ri),
    }
end

-- ---------------------------------------------------------------------------
-- 5. archery_target_config(params): list/get | set shooting direction (N/S/E/W)
-- ---------------------------------------------------------------------------

local function find_archery_range_for_target(target_bld)
    for _, z in ipairs(df.global.world.buildings.other.ZONE_ARCHERY_RANGE) do
        if z.z == target_bld.z and dfhack.buildings.containsTile(z, target_bld.centerx, target_bld.centery) then
            return z
        end
    end
    return nil
end

local function inspect_archery_zone(z)
    local targets = {}
    for _, b in ipairs(df.global.world.buildings.other.ARCHERY_TARGET) do
        if b.z == z.z and dfhack.buildings.containsTile(z, b.centerx, b.centery) then
            table.insert(targets, {
                building_id = b.id,
                pos = {x = b.centerx, y = b.centery, z = b.z},
                built = (b:getBuildStage() == b:getMaxBuildStage()),
            })
        end
    end
    local dx = z.zone_settings.archery.dir_x
    local dy = z.zone_settings.archery.dir_y
    return {
        zone_id = z.id,
        name = util.utf8(z.name),
        pos = {x1 = z.x1, y1 = z.y1, x2 = z.x2, y2 = z.y2, z = z.z},
        direction = archery_dir_label(dx, dy),
        dir_x = dx,
        dir_y = dy,
        targets = util.arr(targets),
    }
end

function archery_target_config(params)
    params = params or {}
    local action = params.action and tostring(params.action):lower() or (params.direction ~= nil and 'set' or 'list')

    if action == 'list' or action == 'get' then
        if params.zone_id ~= nil or params.building_id ~= nil then
            local bid = params.zone_id ~= nil and util.req_int(params, 'zone_id') or util.req_int(params, 'building_id')
            local b = util.resolve_building(bid)
            local z = nil
            if df.building_civzonest:is_instance(b) and b.type == df.civzone_type.ArcheryRange then
                z = b
            elseif df.building_archerytargetst:is_instance(b) then
                z = find_archery_range_for_target(b)
                if not z then
                    util.fail('NOT_FOUND', ('ArcheryTarget #%d is not inside any ArcheryRange zone'):format(b.id))
                end
            else
                util.fail('INVALID_ARG', ('Building #%d is neither an ArcheryRange zone nor an ArcheryTarget'):format(bid))
            end
            return inspect_archery_zone(z)
        end
        local zones = {}
        for _, z in ipairs(df.global.world.buildings.other.ZONE_ARCHERY_RANGE) do
            table.insert(zones, inspect_archery_zone(z))
        end
        local orphan_targets = {}
        for _, t in ipairs(df.global.world.buildings.other.ARCHERY_TARGET) do
            if not find_archery_range_for_target(t) then
                table.insert(orphan_targets, {
                    building_id = t.id,
                    pos = {x = t.centerx, y = t.centery, z = t.z},
                    built = (t:getBuildStage() == t:getMaxBuildStage()),
                })
            end
        end
        return {
            archery_ranges = util.arr(zones),
            unassigned_targets = util.arr(orphan_targets),
        }
    end

    if action ~= 'set' then
        util.fail('INVALID_ARG', 'archery_target_config action must be list|get|set')
    end

    local dir_raw = util.req_str(params, 'direction'):lower()
    local dspec = ARCHERY_DIRS[dir_raw]
    if not dspec then
        util.fail('INVALID_ARG', 'direction must be north|south|east|west (or n|s|e|w)')
    end

    local bid = params.zone_id ~= nil and util.req_int(params, 'zone_id') or util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    local z = nil
    local resolved_from_target = nil
    if df.building_civzonest:is_instance(b) and b.type == df.civzone_type.ArcheryRange then
        z = b
    elseif df.building_archerytargetst:is_instance(b) then
        z = find_archery_range_for_target(b)
        if not z then
            util.fail('BLOCKED', ('ArcheryTarget #%d is not covered by any ArcheryRange zone; create an ArcheryRange zone over it first'):format(b.id))
        end
        resolved_from_target = b.id
    else
        util.fail('INVALID_ARG', ('Building #%d is neither an ArcheryRange zone nor an ArcheryTarget'):format(bid))
    end

    z.zone_settings.archery.dir_x = dspec.dx
    z.zone_settings.archery.dir_y = dspec.dy

    local out = inspect_archery_zone(z)
    out.action = 'set'
    out.resolved_from_target_id = resolved_from_target
    return out
end

-- ---------------------------------------------------------------------------
-- 6. siege_link(params): list | configure | set_all | link | unlink
-- ---------------------------------------------------------------------------

local function try_load_siege_plugin()
    local ok, mod = pcall(require, 'plugins.siege-engine')
    if ok and mod and mod.addStockpileLink and mod.removeStockpileLink and mod.getStockpileLinks then
        return mod
    end
    return nil
end

local function inspect_siege_engine(b, se_plugin)
    local loaded_ammo = 0
    for _, ci in ipairs(b.contained_items) do
        if ci.use_mode == df.building_item_role_type.TEMP and is_siege_ammo_item(ci.item) then
            loaded_ammo = loaded_ammo + ci.item:getStackSize()
        end
    end
    local active_job = nil
    for _, j in ipairs(b.jobs) do
        if j.job_type == df.job_type.LoadCatapult or j.job_type == df.job_type.LoadBallista or j.job_type == df.job_type.LoadBoltThrower then
            active_job = 'loading'
        elseif j.job_type == df.job_type.FireCatapult or j.job_type == df.job_type.FireBallista or j.job_type == df.job_type.FireBoltThrower then
            active_job = (b.action == df.siegeengine_action.PrepareToFire) and 'ready' or 'firing'
        end
    end

    local linked = {}
    if se_plugin then
        local pl = se_plugin.getStockpileLinks(b)
        if pl then
            for _, sp in ipairs(pl) do
                table.insert(linked, {stockpile_id = sp.id, name = util.utf8(sp.name)})
            end
        end
    elseif b:canLinkToStockpile() then
        local sl = b:getStockpileLinks()
        if sl then
            for _, sp in ipairs(sl.take_from_pile) do
                table.insert(linked, {stockpile_id = sp.id, name = util.utf8(sp.name)})
            end
        end
    end

    -- Report nearest matching ammo/stone stockpiles so the commander can optimize reload distance
    local nearby = {}
    for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
        local sflags = sp.settings.flags
        local relevant = false
        if b.type == df.siegeengine_type.BoltThrower then
            relevant = not not sflags.ammo
        elseif b.type == df.siegeengine_type.Ballista then
            relevant = not not (sflags.furniture or sflags.ammo)
        elseif b.type == df.siegeengine_type.Catapult then
            relevant = not not sflags.stone
        end
        if relevant then
            local dz = math.abs(sp.z - b.z)
            local dx = math.abs(sp.centerx - b.centerx)
            local dy = math.abs(sp.centery - b.centery)
            table.insert(nearby, {
                stockpile_id = sp.id,
                name = util.utf8(sp.name),
                pos = {x = sp.centerx, y = sp.centery, z = sp.z},
                same_z = (dz == 0),
                manhattan_dist = dx + dy + dz,
            })
        end
    end
    table.sort(nearby, function(a, b2)
        if a.same_z ~= b2.same_z then return a.same_z end
        if a.manhattan_dist ~= b2.manhattan_dist then return a.manhattan_dist < b2.manhattan_dist end
        return a.stockpile_id < b2.stockpile_id
    end)
    local top_nearby = {}
    for i = 1, math.min(#nearby, 5) do table.insert(top_nearby, nearby[i]) end

    return {
        building_id = b.id,
        type = df.siegeengine_type[b.type] or tostring(b.type),
        name = util.utf8(b.name),
        pos = {x = b.centerx, y = b.centery, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        action = df.siegeengine_action[b.action] or tostring(b.action),
        facing = df.siegeengine_orientation[b.facing] or tostring(b.facing),
        loaded_ammo = loaded_ammo,
        active_job = active_job,
        can_link_native = not not b:canLinkToStockpile(),
        linked_stockpiles = util.arr(linked),
        nearest_ammo_stockpiles = util.arr(top_nearby),
    }
end

local function ptr_vec_contains(vec, target_bld)
    for _, b in ipairs(vec) do
        if b and b.id == target_bld.id then return true end
    end
    return false
end

local function ptr_vec_erase(vec, target_bld)
    local removed = false
    for i = #vec - 1, 0, -1 do
        if vec[i] and vec[i].id == target_bld.id then
            vec:erase(i)
            removed = true
        end
    end
    return removed
end

function siege_link(params)
    params = params or {}
    local action = (params.action or 'list'):lower()
    local se_plugin = try_load_siege_plugin()

    if action == 'list' or action == 'status' then
        local engines = {}
        for _, b in ipairs(df.global.world.buildings.other.IN_PLAY) do
            if df.building_siegeenginest:is_instance(b) and b.flags.exists then
                table.insert(engines, inspect_siege_engine(b, se_plugin))
            end
        end
        local sp_links = {}
        for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
            local sf = sp.settings.flags
            if sf.ammo or sf.stone or sf.weapons or sf.armor or sf.furniture then
                local g2p, t2p, t2w = {}, {}, {}
                for _, p in ipairs(sp.links.give_to_pile) do
                    if p then table.insert(g2p, {id = p.id, name = util.utf8(p.name)}) end
                end
                for _, p in ipairs(sp.links.take_from_pile) do
                    if p then table.insert(t2p, {id = p.id, name = util.utf8(p.name)}) end
                end
                for _, w in ipairs(sp.links.take_from_workshop) do
                    if w then table.insert(t2w, {id = w.id, type = df.building_type[w:getType()] or tostring(w:getType())}) end
                end
                table.insert(sp_links, {
                    stockpile_id = sp.id,
                    name = util.utf8(sp.name),
                    pos = {x = sp.centerx, y = sp.centery, z = sp.z},
                    ammo = not not sf.ammo,
                    stone = not not sf.stone,
                    give_to_pile = util.arr(g2p),
                    take_from_pile = util.arr(t2p),
                    take_from_workshop = util.arr(t2w),
                })
            end
        end
        return {
            siege_engine_plugin_available = (se_plugin ~= nil),
            engines_count = #engines,
            engines = util.arr(engines),
            ammo_stockpiles = util.arr(sp_links),
        }
    end

    if action == 'configure' or action == 'set_all' then
        local new_act = nil
        if params.siege_action ~= nil then
            new_act = SIEGE_ACTIONS[tostring(params.siege_action):lower()]
            if new_act == nil then
                util.fail('INVALID_ARG', 'siege_action must be not_in_use|keep_loaded|prepare_to_fire|fire_at_will|practice_fire')
            end
        end
        local new_face = nil
        if params.facing ~= nil then
            new_face = SIEGE_FACINGS[tostring(params.facing):lower()]
            if new_face == nil then
                util.fail('INVALID_ARG', 'facing must be north|northeast|east|southeast|south|southwest|west|northwest')
            end
        end
        if new_act == nil and new_face == nil then
            util.fail('INVALID_ARG', 'siege_link configure/set_all requires siege_action and/or facing')
        end

        local targets = {}
        if params.building_id ~= nil then
            local b = util.resolve_building(util.req_int(params, 'building_id'))
            if not df.building_siegeenginest:is_instance(b) then
                util.fail('INVALID_ARG', ('Building #%d is not a SiegeEngine'):format(b.id))
            end
            table.insert(targets, b)
        elseif type(params.building_ids) == 'table' then
            for _, raw_id in ipairs(params.building_ids) do
                local b = util.resolve_building(math.floor(tonumber(raw_id)))
                if not df.building_siegeenginest:is_instance(b) then
                    util.fail('INVALID_ARG', ('Building #%d is not a SiegeEngine'):format(b.id))
                end
                table.insert(targets, b)
            end
        else
            local type_filter = nil
            if params.siege_type ~= nil then
                type_filter = SIEGE_TYPES[tostring(params.siege_type):lower()]
                if type_filter == nil then
                    util.fail('INVALID_ARG', 'siege_type must be bolt_thrower|ballista|catapult')
                end
            end
            for _, b in ipairs(df.global.world.buildings.other.IN_PLAY) do
                if df.building_siegeenginest:is_instance(b) and b.flags.exists
                   and b:getBuildStage() == b:getMaxBuildStage()
                   and (type_filter == nil or b.type == type_filter) then
                    table.insert(targets, b)
                end
            end
        end

        local updated = {}
        for _, b in ipairs(targets) do
            if new_act ~= nil then b.action = new_act end
            if new_face ~= nil then
                b.facing = new_face
                b.resting_orientation = new_face
            end
            table.insert(updated, inspect_siege_engine(b, se_plugin))
        end
        return {
            action = action,
            updated_count = #updated,
            engines = util.arr(updated),
        }
    end

    if action ~= 'link' and action ~= 'unlink' then
        util.fail('INVALID_ARG', 'siege_link action must be list|configure|set_all|link|unlink')
    end

    -- Path A: Direct SiegeEngine <-> Stockpile linking (plugins.siege-engine or native getStockpileLinks)
    if params.siege_id ~= nil or (params.building_id ~= nil and params.stockpile_id ~= nil) then
        local eng_id = params.siege_id ~= nil and util.req_int(params, 'siege_id') or util.req_int(params, 'building_id')
        local sp_id = util.req_int(params, 'stockpile_id')
        local eng = util.resolve_building(eng_id)
        if not df.building_siegeenginest:is_instance(eng) then
            util.fail('INVALID_ARG', ('Building #%d is not a SiegeEngine'):format(eng_id))
        end
        local sp = util.resolve_building(sp_id)
        if not df.building_stockpilest:is_instance(sp) then
            util.fail('INVALID_ARG', ('Building #%d is not a Stockpile'):format(sp_id))
        end

        if se_plugin then
            local ok_op
            if action == 'link' then
                ok_op = se_plugin.addStockpileLink(eng, sp)
            else
                ok_op = se_plugin.removeStockpileLink(eng, sp)
            end
            if not ok_op then
                util.fail('BLOCKED', ('plugins.siege-engine %s failed for engine #%d and stockpile #%d'):format(action, eng.id, sp.id))
            end
            return {
                action = action,
                mode = 'plugin_siege_engine',
                siege_id = eng.id,
                stockpile_id = sp.id,
                engine = inspect_siege_engine(eng, se_plugin),
            }
        end

        if eng:canLinkToStockpile() then
            local elinks = eng:getStockpileLinks()
            if elinks then
                if action == 'link' then
                    if not ptr_vec_contains(elinks.take_from_pile, sp) then
                        elinks.take_from_pile:insert('#', sp)
                    end
                    if not ptr_vec_contains(sp.links.give_to_workshop, eng) then
                        sp.links.give_to_workshop:insert('#', eng)
                    end
                else
                    ptr_vec_erase(elinks.take_from_pile, sp)
                    ptr_vec_erase(sp.links.give_to_workshop, eng)
                end
                return {
                    action = action,
                    mode = 'native_engine_links',
                    siege_id = eng.id,
                    stockpile_id = sp.id,
                    engine = inspect_siege_engine(eng, nil),
                }
            end
        end

        util.fail('UNSUPPORTED',
            'Direct SiegeEngine-to-Stockpile linking is not supported by DF v53.18 (building_siegeenginest:canLinkToStockpile() == false and DFHack plugins.siege-engine is unavailable). ' ..
            'Vanilla DF v53 siege engines reload automatically from the nearest valid ammo/boulder stockpile; ' ..
            'place a forward ammo stockpile beside the engine and call siege_link with source_id + target_stockpile_id to feed it from a main stockpile or workshop.')
    end

    -- Path B: Native DF v53.18 Ammo Supply Pipeline (Stockpile -> Stockpile or Workshop/Furnace -> Stockpile)
    local src_id = util.req_int(params, 'source_id')
    local dst_id = util.req_int(params, 'target_stockpile_id')
    if src_id == dst_id then
        util.fail('INVALID_ARG', 'source_id and target_stockpile_id must be distinct buildings')
    end
    local src = util.resolve_building(src_id)
    local dst = util.resolve_building(dst_id)
    if not df.building_stockpilest:is_instance(dst) then
        util.fail('INVALID_ARG', ('target_stockpile_id #%d is not a Stockpile'):format(dst_id))
    end

    if df.building_stockpilest:is_instance(src) then
        if action == 'link' then
            if not ptr_vec_contains(src.links.give_to_pile, dst) then
                src.links.give_to_pile:insert('#', dst)
            end
            if not ptr_vec_contains(dst.links.take_from_pile, src) then
                dst.links.take_from_pile:insert('#', src)
            end
        else
            ptr_vec_erase(src.links.give_to_pile, dst)
            ptr_vec_erase(dst.links.take_from_pile, src)
        end
        return {
            action = action,
            mode = 'stockpile_to_stockpile',
            source_id = src.id,
            source_name = util.utf8(src.name),
            target_stockpile_id = dst.id,
            target_name = util.utf8(dst.name),
        }
    end

    local src_links = src:getStockpileLinks()
    if src:canLinkToStockpile() and src_links then
        if action == 'link' then
            if not ptr_vec_contains(src_links.give_to_pile, dst) then
                src_links.give_to_pile:insert('#', dst)
            end
            if not ptr_vec_contains(dst.links.take_from_workshop, src) then
                dst.links.take_from_workshop:insert('#', src)
            end
        else
            ptr_vec_erase(src_links.give_to_pile, dst)
            ptr_vec_erase(dst.links.take_from_workshop, src)
        end
        return {
            action = action,
            mode = 'workshop_to_stockpile',
            source_id = src.id,
            source_type = df.building_type[src:getType()] or tostring(src:getType()),
            target_stockpile_id = dst.id,
            target_name = util.utf8(dst.name),
        }
    end

    util.fail('INVALID_ARG', ('Building #%d (%s) cannot give items to stockpile #%d'):format(
        src.id, df.building_type[src:getType()] or tostring(src:getType()), dst.id))
end

-- ---------------------------------------------------------------------------
-- 7. burrow_manage(params): list | assign_unit | unassign_unit | clear_units | set_flags | delete
-- ---------------------------------------------------------------------------

function burrow_manage(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local alert_burrows = {}
        local alerts = df.global.plotinfo.alerts
        for i = 1, #alerts.list - 1 do
            for _, bid in ipairs(alerts.list[i].burrows) do
                alert_burrows[bid] = true
            end
        end

        local out = {}
        for _, bw in ipairs(df.global.plotinfo.burrows.list) do
            local tiles, blocks, z_min, z_max = count_burrow_tiles(bw)
            local units_list = {}
            for _, uid in ipairs(bw.units) do
                local u = df.unit.find(uid)
                table.insert(units_list, {
                    unit_id = uid,
                    name = u and util.visible_unit_name(u) or nil,
                    alive = (u ~= nil) and (not dfhack.units.isDead(u)),
                    squad_id = (u and u.military.squad_id >= 0) and u.military.squad_id or nil,
                })
            end
            table.insert(out, {
                burrow_id = bw.id,
                name = util.utf8(bw.name),
                tile_count = tiles,
                block_count = blocks,
                z_min = z_min,
                z_max = z_max,
                flags = {
                    limit_workshops = not not bw.flags.limit_workshops,
                    suspended = not not bw.flags.suspended,
                },
                in_civ_alert = not not alert_burrows[bw.id],
                units_count = #units_list,
                units = util.arr(units_list),
            })
        end
        return {
            civ_alert_active = (alerts.civ_alert_idx ~= 0),
            count = #out,
            burrows = util.arr(out),
        }
    end

    local bw, bidx = find_burrow(params)

    if action == 'assign_unit' or action == 'unassign_unit' then
        local raw_ids = params.unit_ids
        if type(raw_ids) ~= 'table' or #raw_ids == 0 then
            raw_ids = {util.req_int(params, 'unit_id')}
        end
        local enable = (action == 'assign_unit')
        local modified = {}
        for _, raw_uid in ipairs(raw_ids) do
            local u = util.resolve_unit(math.floor(tonumber(raw_uid)))
            if enable and (dfhack.units.isDead(u) or not dfhack.units.isCitizen(u)) then
                util.fail('INVALID_ARG', ('Unit #%d is not a living fortress citizen'):format(u.id))
            end
            dfhack.burrows.setAssignedUnit(bw, u, enable)
            table.insert(modified, {
                unit_id = u.id,
                name = util.visible_unit_name(u),
                assigned = not not dfhack.burrows.isAssignedUnit(bw, u),
            })
        end
        return {
            action = action,
            burrow_id = bw.id,
            name = util.utf8(bw.name),
            units_count = #bw.units,
            modified = util.arr(modified),
        }
    end

    if action == 'clear_units' then
        local before = #bw.units
        dfhack.burrows.clearUnits(bw)
        return {
            action = 'clear_units',
            burrow_id = bw.id,
            name = util.utf8(bw.name),
            removed_count = before,
        }
    end

    if action == 'set_flags' then
        if params.limit_workshops == nil and params.suspended == nil then
            util.fail('INVALID_ARG', 'set_flags requires limit_workshops and/or suspended boolean')
        end
        if params.limit_workshops ~= nil then
            bw.flags.limit_workshops = not not params.limit_workshops
        end
        if params.suspended ~= nil then
            bw.flags.suspended = not not params.suspended
        end
        return {
            action = 'set_flags',
            burrow_id = bw.id,
            name = util.utf8(bw.name),
            flags = {
                limit_workshops = not not bw.flags.limit_workshops,
                suspended = not not bw.flags.suspended,
            },
        }
    end

    if action == 'delete' then
        local bid = bw.id
        local bname = util.utf8(bw.name)

        -- 1. Clear tiles and units from the map blocks & units
        dfhack.burrows.clearTiles(bw)
        dfhack.burrows.clearUnits(bw)

        -- 2. Detach from all civilian alerts (clear active alert if its last burrow is deleted)
        local alerts = df.global.plotinfo.alerts
        for i, al in ipairs(alerts.list) do
            for j = #al.burrows - 1, 0, -1 do
                if al.burrows[j] == bid then
                    al.burrows:erase(j)
                end
            end
            if i == alerts.civ_alert_idx and #al.burrows == 0 and alerts.civ_alert_idx ~= 0 then
                alerts.civ_alert_idx = 0
            end
        end

        -- 3. Detach from all fortress squad orders & monthly schedule defend_burrows orders
        local gid = df.global.plotinfo.group_id
        for _, sq in ipairs(df.global.world.squads.all) do
            if sq.entity_id == gid then
                for i = #sq.orders - 1, 0, -1 do
                    local ord = sq.orders[i]
                    if df.squad_order_defend_burrowsst:is_instance(ord) then
                        for j = #ord.burrows - 1, 0, -1 do
                            if ord.burrows[j] == bid then ord.burrows:erase(j) end
                        end
                        if #ord.burrows == 0 then
                            sq.orders:erase(i)
                            ord:delete()
                        end
                    end
                end
                for ri = 0, #sq.schedule.routine - 1 do
                    local rt = sq.schedule.routine[ri]
                    for m = 0, #rt.month - 1 do
                        local entry = rt.month[m]
                        for i = #entry.orders - 1, 0, -1 do
                            local so = entry.orders[i]
                            if so.order and df.squad_order_defend_burrowsst:is_instance(so.order) then
                                for j = #so.order.burrows - 1, 0, -1 do
                                    if so.order.burrows[j] == bid then so.order.burrows:erase(j) end
                                end
                                if #so.order.burrows == 0 then
                                    entry.orders:erase(i)
                                    so.order:delete()
                                    so:delete()
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 4. Erase from plotinfo.burrows.list and delete struct
        df.global.plotinfo.burrows.list:erase(bidx)
        bw:delete()

        return {
            action = 'delete',
            burrow_id = bid,
            name = bname,
            deleted = true,
        }
    end

    util.fail('INVALID_ARG', 'burrow_manage action must be list|assign_unit|unassign_unit|clear_units|set_flags|delete')
end

-- ---------------------------------------------------------------------------
-- 8. squad_disband(params) & 9. squad_set_leader(params)
-- ---------------------------------------------------------------------------

local function detach_hf_position_link(histfig_id, entity_id, assignment_id)
    if histfig_id == nil or histfig_id < 0 then return end
    local hf = df.historical_figure.find(histfig_id)
    if not hf then return end
    for i = #hf.entity_links - 1, 0, -1 do
        local link = hf.entity_links[i]
        if df.histfig_entity_link_positionst:is_instance(link)
           and link.entity_id == entity_id
           and link.assignment_id == assignment_id then
            hf.entity_links:erase(i)
            link:delete()
        end
    end
end

function squad_disband(params)
    local squad_id = util.req_int(params, 'squad_id')
    local sq = resolve_fort_squad(squad_id)
    local off_map, reason = squad_is_off_map(sq)
    if off_map then
        util.fail('BLOCKED', ('Cannot disband squad #%d while on off-map mission (%s); recall first'):format(sq.id, reason))
    end

    local sq_name = util.utf8(dfhack.military.getSquadName(sq.id))
    local vacate_captain = (params.vacate_captain == nil) and true or (not not params.vacate_captain)
    local ent = df.global.plotinfo.main.fortress_entity
    local removed_members = {}

    -- 1. Remove every member cleanly & release all equipment claims
    for i = #sq.positions - 1, 0, -1 do
        local pos = sq.positions[i]
        if pos.occupant >= 0 then
            local u = resolve_unit_from_hf(pos.occupant)
            if u then
                table.insert(removed_members, {slot = i, unit_id = u.id, name = util.visible_unit_name(u)})
                dfhack.military.removeFromSquad(u.id)
                u.uniform.pickup_flags.update = true
            end
            pos.occupant = -1
        end
        for _, skey in ipairs(UNIFORM_SLOT_ORDER) do
            clear_position_slot_specs(pos, skey)
        end
        for _, cfield in ipairs({'quiver', 'backpack', 'flask'}) do
            if pos.equipment[cfield] >= 0 then
                release_assigned_item_global(pos.equipment[cfield])
                pos.equipment[cfield] = -1
            end
        end
        for j = #pos.equipment.assigned_items - 1, 0, -1 do
            release_assigned_item_global(pos.equipment.assigned_items[j])
            pos.equipment.assigned_items:erase(j)
        end
    end

    -- 2. Release all squad ammo specs and item claims
    for i = #sq.ammo.ammunition - 1, 0, -1 do
        clear_ammo_spec_at(sq.ammo.ammunition, i, sq)
    end
    for i = #sq.ammo.ammo_items - 1, 0, -1 do
        release_assigned_item_global(sq.ammo.ammo_items[i], df.item_type.AMMO)
    end
    sq.ammo.ammo_items:resize(0)
    sq.ammo.ammo_units:resize(0)

    -- 3. Remove all room links (Barracks, ArcheryRange, WeaponRack, ArmorStand)
    for _, zvec in ipairs({df.global.world.buildings.other.ZONE_BARRACKS, df.global.world.buildings.other.ZONE_ARCHERY_RANGE}) do
        for _, z in ipairs(zvec) do
            for i = #z.squad_room_info - 1, 0, -1 do
                if z.squad_room_info[i].squad_id == sq.id then
                    local old = z.squad_room_info[i]
                    z.squad_room_info:erase(i)
                    old:delete()
                end
            end
        end
    end
    for _, b in ipairs(df.global.world.buildings.other.WEAPON_RACK) do
        if b.specific_squad == sq.id then b.specific_squad = -1 end
    end
    for _, b in ipairs(df.global.world.buildings.other.ARMOR_STAND) do
        if b.specific_squad == sq.id then b.specific_squad = -1 end
    end
    for i = #sq.rooms - 1, 0, -1 do
        local old = sq.rooms[i]
        sq.rooms:erase(i)
        old:delete()
    end

    -- 4. Clear orders & schedule orders
    for i = #sq.orders - 1, 0, -1 do
        local old = sq.orders[i]
        sq.orders:erase(i)
        old:delete()
    end
    for ri = 0, #sq.schedule.routine - 1 do
        local rt = sq.schedule.routine[ri]
        for m = 0, #rt.month - 1 do
            clear_month_orders(rt.month[m])
        end
    end

    -- 5. Detach leader_assignment and optionally vacate MILITIA_CAPTAIN
    local captain_vacated = false
    if ent and sq.leader_assignment >= 0 then
        local pos_codes = {}
        for _, p in ipairs(ent.positions.own) do pos_codes[p.id] = p.code end
        for _, a in ipairs(ent.positions.assignments) do
            if a.id == sq.leader_assignment then
                a.squad_id = -1
                if vacate_captain and pos_codes[a.position_id] == 'MILITIA_CAPTAIN' and a.histfig >= 0 then
                    detach_hf_position_link(a.histfig, ent.id, a.id)
                    a.histfig = -1
                    captain_vacated = true
                end
                break
            end
        end
    end

    -- 6. Remove from fortress_entity.squads and world.squads.all, then delete
    if ent then
        utils.erase_sorted(ent.squads, sq.id)
    end
    local all_sq = df.global.world.squads.all
    for i = #all_sq - 1, 0, -1 do
        if all_sq[i].id == sq.id then
            all_sq:erase(i)
            break
        end
    end
    sq:delete()

    mark_equipment_updates(nil)

    return {
        squad_id = squad_id,
        name = sq_name,
        disbanded = true,
        removed_members = util.arr(removed_members),
        captain_vacated = captain_vacated,
    }
end

function squad_set_leader(params)
    local squad_id = util.req_int(params, 'squad_id')
    local unit_id = util.req_int(params, 'unit_id')
    local keep_old_leader = (params.keep_old_leader == nil) and true or (not not params.keep_old_leader)

    local sq = resolve_fort_squad(squad_id)
    local off_map, reason = squad_is_off_map(sq)
    if off_map then
        util.fail('BLOCKED', ('Cannot change leader of squad #%d while on off-map mission (%s)'):format(sq.id, reason))
    end
    if #sq.positions == 0 then
        util.fail('BLOCKED', ('Squad #%d has 0 positions'):format(sq.id))
    end

    local u = util.resolve_unit(unit_id)
    if dfhack.units.isDead(u) or not dfhack.units.isAdult(u) or not dfhack.units.isCitizen(u) then
        util.fail('INVALID_ARG', ('Unit #%d must be a living adult citizen'):format(unit_id))
    end
    if u.hist_figure_id < 0 then
        util.fail('INVALID_ARG', ('Unit #%d has no historical figure ID'):format(unit_id))
    end
    if sq.positions[0].occupant == u.hist_figure_id then
        return {
            squad_id = sq.id,
            leader_unit_id = u.id,
            leader_name = util.visible_unit_name(u),
            already_leader = true,
        }
    end

    local ent = df.global.plotinfo.main.fortress_entity
    if not ent then util.fail('NO_FORT', 'Fortress entity not found') end

    -- Locate leader assignment on fortress_entity
    local assignment = nil
    for _, a in ipairs(ent.positions.assignments) do
        if a.id == sq.leader_assignment then assignment = a break end
    end
    if not assignment then
        util.fail('BLOCKED', ('Squad #%d leader assignment #%d not found in fortress entity'):format(sq.id, sq.leader_assignment))
    end

    -- Handle previous leader in slot 0
    local old_hf = sq.positions[0].occupant
    local old_u = resolve_unit_from_hf(old_hf)
    local old_leader_demoted_slot = nil

    -- Remove candidate from their current squad slot (if any) before promoting to slot 0
    if u.military.squad_id >= 0 then
        dfhack.military.removeFromSquad(u.id)
    end

    if old_hf >= 0 then
        detach_hf_position_link(old_hf, ent.id, assignment.id)
        if old_u and not dfhack.units.isDead(old_u) then
            dfhack.military.removeFromSquad(old_u.id)
        end
        sq.positions[0].occupant = -1
    end

    -- Seat new leader in slot 0 and update entity position assignment + responsibilities + histfig link
    assignment.histfig = u.hist_figure_id
    assignment.squad_id = sq.id
    if assignment.assigned_army_controller_id == 0 then
        assignment.assigned_army_controller_id = -1
    end
    local pos_def = nil
    for _, p in ipairs(ent.positions.own) do
        if p.id == assignment.position_id then pos_def = p break end
    end
    if pos_def then
        for resp_id, enabled in ipairs(pos_def.responsibilities) do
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
    local hf = df.historical_figure.find(u.hist_figure_id)
    if hf then
        local already = false
        for _, lk in ipairs(hf.entity_links) do
            if df.histfig_entity_link_positionst:is_instance(lk)
               and lk.entity_id == ent.id and lk.assignment_id == assignment.id then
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

    sq.positions[0].occupant = u.hist_figure_id
    u.military.squad_id = sq.id
    u.military.squad_position = 0

    -- Optionally re-seat living previous leader into the first open member slot 1..9
    if keep_old_leader and old_u and not dfhack.units.isDead(old_u) and old_u.id ~= u.id then
        for i = 1, #sq.positions - 1 do
            if sq.positions[i].occupant == -1 then
                if dfhack.military.addToSquad(old_u.id, sq.id, i) then
                    old_leader_demoted_slot = i
                end
                break
            end
        end
    end

    mark_equipment_updates(sq)

    return {
        squad_id = sq.id,
        squad_name = util.utf8(dfhack.military.getSquadName(sq.id)),
        leader_unit_id = u.id,
        leader_name = util.visible_unit_name(u),
        previous_leader_unit_id = old_u and old_u.id or nil,
        previous_leader_demoted_slot = old_leader_demoted_slot,
    }
end

-- ---------------------------------------------------------------------------
-- 10. door_lock(params): list | set (Vanilla Door & Floor Hatch Lockdown)
-- ---------------------------------------------------------------------------

local function serialize_door_like(b)
    return {
        building_id = b.id,
        type = df.building_doorst:is_instance(b) and 'Door' or 'Hatch',
        pos = {x = b.centerx, y = b.centery, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        locked = not not b.door_flags.forbidden,
        closed = not not b.door_flags.closed,
        operated_by_mechanisms = not not b.door_flags.operated_by_mechanisms,
        taken_by_invaders = not not b.door_flags.taken_by_invaders,
    }
end

function door_lock(params)
    params = params or {}
    local action = (params.action or (params.locked ~= nil and 'set' or 'list')):lower()

    if action == 'list' then
        local locked_only = params.locked_only == true
        local has_box = (params.x1 ~= nil and params.y1 ~= nil and params.z1 ~= nil)
        local x1, y1, z1, x2, y2, z2
        if has_box then x1, y1, z1, x2, y2, z2 = util.req_box(params) end
        local z_filter = (not has_box and params.z ~= nil) and util.req_int(params, 'z') or nil

        local out = {}
        local function scan(vec)
            for _, b in ipairs(vec) do
                if b:getBuildStage() == b:getMaxBuildStage() then
                    local ok = true
                    if locked_only and not b.door_flags.forbidden then ok = false end
                    if z_filter ~= nil and b.z ~= z_filter then ok = false end
                    if has_box and (b.centerx < x1 or b.centerx > x2 or b.centery < y1 or b.centery > y2 or b.z < z1 or b.z > z2) then
                        ok = false
                    end
                    if ok then table.insert(out, serialize_door_like(b)) end
                end
            end
        end
        scan(df.global.world.buildings.other.DOOR)
        scan(df.global.world.buildings.other.HATCH)
        table.sort(out, function(a, b2) return a.building_id < b2.building_id end)
        return {count = #out, doors = util.arr(out)}
    end

    if action ~= 'set' then
        util.fail('INVALID_ARG', 'door_lock action must be list|set')
    end
    if params.locked == nil then
        util.fail('INVALID_ARG', 'door_lock set requires boolean "locked"')
    end
    local locked = not not params.locked

    local explicit_targets = nil
    if params.building_id ~= nil then
        explicit_targets = {util.req_int(params, 'building_id')}
    elseif type(params.building_ids) == 'table' and #params.building_ids > 0 then
        explicit_targets = {}
        for _, raw_id in ipairs(params.building_ids) do
            table.insert(explicit_targets, math.floor(tonumber(raw_id)))
        end
    end

    local updated, skipped_mech = {}, {}
    if explicit_targets then
        local resolved = {}
        for _, bid in ipairs(explicit_targets) do
            local b = util.resolve_building(bid)
            if not (df.building_doorst:is_instance(b) or df.building_hatchst:is_instance(b)) then
                util.fail('INVALID_ARG', ('Building #%d is neither a Door nor a Hatch'):format(bid))
            end
            if b:getBuildStage() < b:getMaxBuildStage() then
                util.fail('BLOCKED', ('Building #%d is not yet constructed'):format(bid))
            end
            if b.door_flags.operated_by_mechanisms then
                util.fail('BLOCKED', ('Building #%d is linked to mechanisms and cannot be manually locked/unlocked in vanilla DF'):format(bid))
            end
            table.insert(resolved, b)
        end
        for _, b in ipairs(resolved) do
            b.door_flags.forbidden = locked
            table.insert(updated, serialize_door_like(b))
        end
    else
        local x1, y1, z1, x2, y2, z2 = util.req_box(params)
        local function apply_vec(vec)
            for _, b in ipairs(vec) do
                if b:getBuildStage() == b:getMaxBuildStage()
                   and b.centerx >= x1 and b.centerx <= x2
                   and b.centery >= y1 and b.centery <= y2
                   and b.z >= z1 and b.z <= z2 then
                    if b.door_flags.operated_by_mechanisms then
                        table.insert(skipped_mech, b.id)
                    else
                        b.door_flags.forbidden = locked
                        table.insert(updated, serialize_door_like(b))
                    end
                end
            end
        end
        apply_vec(df.global.world.buildings.other.DOOR)
        apply_vec(df.global.world.buildings.other.HATCH)
    end

    return {
        action = 'set',
        locked = locked,
        updated_count = #updated,
        updated = util.arr(updated),
        skipped_mechanized = util.arr(skipped_mech),
    }
end

-- ---------------------------------------------------------------------------
-- 11. cage_manage(params): list | assign_unit | unassign_unit | strip
-- ---------------------------------------------------------------------------

local function detach_unit_cage_assignment(unit)
    for i = #unit.general_refs - 1, 0, -1 do
        local ref = unit.general_refs[i]
        if ref:getType() == df.general_ref_type.BUILDING_CAGED then
            local old_bld = df.building.find(ref.building_id)
            if old_bld and df.building_cagest:is_instance(old_bld) then
                utils.erase_sorted(old_bld.assigned_units, unit.id)
            end
            unit.general_refs:erase(i)
            ref:delete()
        end
    end
end

local function list_caged_units_in_item(cage_item)
    local out = {}
    for _, ref in ipairs(cage_item.general_refs) do
        if df.general_ref_contains_unitst:is_instance(ref) then
            local u = df.unit.find(ref.unit_id)
            if u and not dfhack.units.isDead(u) and util.unit_visible(u) then
                local cr = df.creature_raw.find(u.race)
                local worn_cnt, weapon_cnt = 0, 0
                for _, inv in ipairs(u.inventory) do
                    if inv.mode == df.inv_item_role_type.Weapon then
                        weapon_cnt = weapon_cnt + 1
                    elseif inv.mode == df.inv_item_role_type.Worn or inv.mode == df.inv_item_role_type.Strapped then
                        worn_cnt = worn_cnt + 1
                    end
                end
                table.insert(out, {
                    unit_id = u.id,
                    race = cr and cr.creature_id or tostring(u.race),
                    name = util.visible_unit_name(u),
                    hostile = util.is_visible_threat(u),
                    tame = not not u.flags1.tame,
                    inventory_total = #u.inventory,
                    weapons_count = weapon_cnt,
                    worn_count = worn_cnt,
                })
            end
        end
    end
    return out
end

local function strip_caged_unit_items(u, mode)
    local marked = 0
    for _, inv in ipairs(u.inventory) do
        local match = (mode == 'all')
            or (mode == 'weapons' and inv.mode == df.inv_item_role_type.Weapon)
            or (mode == 'armor' and (inv.mode == df.inv_item_role_type.Worn or inv.mode == df.inv_item_role_type.Strapped))
        if match and inv.item and not df.item_verminst:is_instance(inv.item) and not df.item_petst:is_instance(inv.item) then
            inv.item.flags.forbid = false
            if not inv.item.flags.dump then
                inv.item.flags.dump = true
                marked = marked + 1
            end
        end
    end
    return marked
end

function cage_manage(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local built_cages = {}
        local built_item_ids = {}
        for _, b in ipairs(df.global.world.buildings.other.CAGE) do
            local item0 = (#b.contained_items > 0) and b.contained_items[0].item or nil
            if item0 then built_item_ids[item0.id] = b.id end
            local asgn = {}
            for _, uid in ipairs(b.assigned_units) do
                local u = df.unit.find(uid)
                if u and util.unit_visible(u) then
                    table.insert(asgn, {unit_id = uid, name = util.visible_unit_name(u)})
                end
            end
            table.insert(built_cages, {
                building_id = b.id,
                cage_item_id = item0 and item0.id or nil,
                pos = {x = b.centerx, y = b.centery, z = b.z},
                built = (b:getBuildStage() == b:getMaxBuildStage()),
                assigned_units = util.arr(asgn),
                occupants = util.arr(item0 and list_caged_units_in_item(item0) or {}),
            })
        end

        local occupied_items = {}
        for _, it in ipairs(df.global.world.items.other.CAGE) do
            if not it.flags.garbage_collect and not built_item_ids[it.id] then
                local occ = list_caged_units_in_item(it)
                if #occ > 0 then
                    local pos = xyz2pos(dfhack.items.getPosition(it))
                    table.insert(occupied_items, {
                        cage_item_id = it.id,
                        pos = util.pos_tbl(pos),
                        occupants = util.arr(occ),
                    })
                end
            end
        end
        return {
            built_cages = util.arr(built_cages),
            occupied_cage_items = util.arr(occupied_items),
        }
    end

    if action == 'assign_unit' or action == 'unassign_unit' then
        local bid = util.req_int(params, 'building_id')
        local uid = util.req_int(params, 'unit_id')
        local b = util.resolve_building(bid)
        if not df.building_cagest:is_instance(b) then
            util.fail('INVALID_ARG', ('Building #%d is not a built Cage'):format(bid))
        end
        if b:getBuildStage() < b:getMaxBuildStage() then
            util.fail('BLOCKED', ('Cage #%d is not yet constructed'):format(bid))
        end
        local u = util.resolve_unit(uid)
        if dfhack.units.isDead(u) then
            util.fail('INVALID_ARG', ('Unit #%d is dead'):format(uid))
        end
        if not dfhack.units.isCitizen(u) and not util.unit_visible(u) then
            util.fail('NOT_FOUND', ('Unit #%d is not visible'):format(uid))
        end

        if action == 'unassign_unit' then
            utils.erase_sorted(b.assigned_units, u.id)
            for i = #u.general_refs - 1, 0, -1 do
                local ref = u.general_refs[i]
                if ref:getType() == df.general_ref_type.BUILDING_CAGED and ref.building_id == b.id then
                    u.general_refs:erase(i)
                    ref:delete()
                end
            end
            return {
                action = 'unassign_unit',
                building_id = b.id,
                unit_id = u.id,
                unit_name = util.visible_unit_name(u),
                assigned_count = #b.assigned_units,
            }
        end

        -- Fair-play guard: vanilla DF allows assigning fort-controlled animals or already-caged captives to a built cage
        if not u.flags1.caged and not dfhack.units.isFortControlled(u) then
            util.fail('BLOCKED', ('Unit #%d (%s) is neither tame/fort-controlled nor currently captured in a cage'):format(u.id, util.visible_unit_name(u)))
        end
        detach_unit_civzone(u)
        detach_unit_cage_assignment(u)
        utils.insert_sorted(b.assigned_units, u.id)
        local ref = df.general_ref_building_cagedst:new()
        ref.building_id = b.id
        u.general_refs:insert('#', ref)
        return {
            action = 'assign_unit',
            building_id = b.id,
            unit_id = u.id,
            unit_name = util.visible_unit_name(u),
            assigned_count = #b.assigned_units,
        }
    end

    if action == 'strip' then
        local mode = (params.mode or 'all'):lower()
        if mode ~= 'all' and mode ~= 'weapons' and mode ~= 'armor' then
            util.fail('INVALID_ARG', 'cage_manage strip mode must be all|weapons|armor')
        end
        local targets = {}
        if params.unit_id ~= nil then
            local u = util.resolve_unit(util.req_int(params, 'unit_id'))
            if dfhack.units.isDead(u) or not u.flags1.caged then
                util.fail('BLOCKED', ('Unit #%d is not a living caged unit'):format(u.id))
            end
            if not util.unit_visible(u) then
                util.fail('NOT_FOUND', ('Unit #%d is not visible'):format(u.id))
            end
            table.insert(targets, u)
        elseif params.cage_item_id ~= nil then
            local it = df.item.find(util.req_int(params, 'cage_item_id'))
            if not it or not df.item_cagest:is_instance(it) then
                util.fail('NOT_FOUND', ('Cage item #%d not found'):format(util.req_int(params, 'cage_item_id')))
            end
            for _, ref in ipairs(it.general_refs) do
                if df.general_ref_contains_unitst:is_instance(ref) then
                    local u = df.unit.find(ref.unit_id)
                    if u and not dfhack.units.isDead(u) and util.unit_visible(u) then
                        table.insert(targets, u)
                    end
                end
            end
        elseif params.building_id ~= nil then
            local b = util.resolve_building(util.req_int(params, 'building_id'))
            if not df.building_cagest:is_instance(b) or #b.contained_items == 0 then
                util.fail('INVALID_ARG', ('Building #%d is not a built Cage'):format(b.id))
            end
            local it = b.contained_items[0].item
            for _, ref in ipairs(it.general_refs) do
                if df.general_ref_contains_unitst:is_instance(ref) then
                    local u = df.unit.find(ref.unit_id)
                    if u and not dfhack.units.isDead(u) and util.unit_visible(u) then
                        table.insert(targets, u)
                    end
                end
            end
        elseif params.all_hostiles == true then
            for _, it in ipairs(df.global.world.items.other.CAGE) do
                if not it.flags.garbage_collect then
                    for _, ref in ipairs(it.general_refs) do
                        if df.general_ref_contains_unitst:is_instance(ref) then
                            local u = df.unit.find(ref.unit_id)
                            if u and not dfhack.units.isDead(u) and util.unit_visible(u) and util.is_visible_threat(u) then
                                table.insert(targets, u)
                            end
                        end
                    end
                end
            end
        else
            util.fail('INVALID_ARG', 'cage_manage strip requires unit_id, cage_item_id, building_id, or all_hostiles=true')
        end

        local total_marked = 0
        local units_out = {}
        for _, u in ipairs(targets) do
            local m = strip_caged_unit_items(u, mode)
            total_marked = total_marked + m
            table.insert(units_out, {
                unit_id = u.id,
                name = util.visible_unit_name(u),
                items_marked_dump = m,
            })
        end
        return {
            action = 'strip',
            mode = mode,
            units_processed = #units_out,
            total_items_marked_dump = total_marked,
            units = util.arr(units_out),
        }
    end

    util.fail('INVALID_ARG', 'cage_manage action must be list|assign_unit|unassign_unit|strip')
end

-- ---------------------------------------------------------------------------
-- 12. restraint_assign(params): list | assign | unassign (Guard Animals on Chains/Ropes)
-- ---------------------------------------------------------------------------

local function detach_unit_restraint(unit)
    for i = #unit.general_refs - 1, 0, -1 do
        local ref = unit.general_refs[i]
        if ref:getType() == df.general_ref_type.BUILDING_CHAIN then
            local old_b = df.building.find(ref.building_id)
            if old_b and df.building_chainst:is_instance(old_b) and old_b.assigned and old_b.assigned.id == unit.id then
                old_b.assigned = nil
            end
            unit.general_refs:erase(i)
            ref:delete()
        end
    end
end

function restraint_assign(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local out = {}
        for _, b in ipairs(df.global.world.buildings.other.CHAIN) do
            table.insert(out, {
                building_id = b.id,
                pos = {x = b.centerx, y = b.centery, z = b.z},
                built = (b:getBuildStage() == b:getMaxBuildStage()),
                is_justice = not not b:isJusticeRestraint(),
                assigned_unit_id = b.assigned and b.assigned.id or nil,
                assigned_unit_name = b.assigned and util.visible_unit_name(b.assigned) or nil,
                chained_unit_id = b.chained and b.chained.id or nil,
                chained_unit_name = b.chained and util.visible_unit_name(b.chained) or nil,
            })
        end
        return {count = #out, restraints = util.arr(out)}
    end

    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    if not df.building_chainst:is_instance(b) then
        util.fail('INVALID_ARG', ('Building #%d is not a Chain/Restraint'):format(bid))
    end
    if b:getBuildStage() < b:getMaxBuildStage() then
        util.fail('BLOCKED', ('Restraint #%d is not yet constructed'):format(bid))
    end
    if b:isJusticeRestraint() then
        util.fail('BLOCKED', ('Restraint #%d belongs to a Dungeon zone (reserved for Justice prisoners)'):format(bid))
    end

    if action == 'unassign' then
        local prev_id = b.assigned and b.assigned.id or nil
        if b.assigned then
            detach_unit_restraint(b.assigned)
        end
        b.assigned = nil
        return {
            action = 'unassign',
            building_id = b.id,
            previous_unit_id = prev_id,
        }
    end

    if action ~= 'assign' then
        util.fail('INVALID_ARG', 'restraint_assign action must be list|assign|unassign')
    end

    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    if dfhack.units.isDead(u) or not dfhack.units.isAnimal(u) or not dfhack.units.isFortControlled(u) or not u.flags1.tame then
        util.fail('INVALID_ARG', ('Unit #%d must be a living tame fort-controlled animal'):format(uid))
    end
    if b.assigned and b.assigned.id ~= u.id then
        detach_unit_restraint(b.assigned)
        b.assigned = nil
    end
    detach_unit_civzone(u)
    detach_unit_cage_assignment(u)
    detach_unit_restraint(u)

    b.assigned = u
    local ref = df.general_ref_building_chainst:new()
    ref.building_id = b.id
    u.general_refs:insert('#', ref)

    return {
        action = 'assign',
        building_id = b.id,
        unit_id = u.id,
        unit_name = util.visible_unit_name(u),
    }
end

-- ---------------------------------------------------------------------------
-- 13. war_animal_assign(params): list | assign | unassign (Work Animal -> Soldier)
-- ---------------------------------------------------------------------------

function war_animal_assign(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local out = {}
        local my_civ = df.global.plotinfo.civ_id
        for _, u in ipairs(df.global.world.units.active) do
            if not dfhack.units.isDead(u) and u.civ_id == my_civ and u.flags1.tame
               and (u.profession == df.profession.TRAINED_WAR or u.profession == df.profession.TRAINED_HUNTER) then
                local cr = df.creature_raw.find(u.race)
                local fol = u.following
                local pref = dfhack.units.getGeneralRef(u, df.general_ref_type.BUILDING_CIVZONE_ASSIGNED)
                table.insert(out, {
                    animal_id = u.id,
                    race = cr and cr.creature_id or tostring(u.race),
                    name = util.visible_unit_name(u),
                    profession = df.profession[u.profession] or tostring(u.profession),
                    caged = not not u.flags1.caged,
                    pet_owner_id = (u.relationship_ids.PetOwner >= 0) and u.relationship_ids.PetOwner or nil,
                    following_unit_id = fol and fol.id or nil,
                    following_name = fol and util.visible_unit_name(fol) or nil,
                    following_squad_id = (fol and fol.military.squad_id >= 0) and fol.military.squad_id or nil,
                    owner_type = df.unit_owner_type[u.owner_type] or tostring(u.owner_type),
                    pasture_zone_id = pref and pref.building_id or nil,
                })
            end
        end
        return {count = #out, war_animals = util.arr(out)}
    end

    local aid = util.req_int(params, 'animal_id')
    local a = util.resolve_unit(aid)
    if dfhack.units.isDead(a) or not dfhack.units.isAnimal(a) or not a.flags1.tame or a.civ_id ~= df.global.plotinfo.civ_id then
        util.fail('INVALID_ARG', ('Unit #%d is not a living tame fort animal'):format(aid))
    end
    if a.profession ~= df.profession.TRAINED_WAR and a.profession ~= df.profession.TRAINED_HUNTER then
        util.fail('BLOCKED', ('Animal #%d must be trained as TRAINED_WAR or TRAINED_HUNTER first (use animal_train)'):format(aid))
    end

    if action == 'unassign' then
        local prev = a.following and a.following.id or nil
        a.following = nil
        a.owner_type = df.unit_owner_type.NONE
        a.follow_distance = 0
        return {
            action = 'unassign',
            animal_id = a.id,
            animal_name = util.visible_unit_name(a),
            previous_unit_id = prev,
        }
    end

    if action ~= 'assign' then
        util.fail('INVALID_ARG', 'war_animal_assign action must be list|assign|unassign')
    end

    if a.flags1.caged then
        util.fail('BLOCKED', ('Animal #%d is currently caged; release it before assigning to a soldier'):format(aid))
    end
    if a.relationship_ids.PetOwner >= 0 then
        util.fail('BLOCKED', ('Animal #%d is already bonded as a pet of unit #%d and cannot be reassigned in vanilla DF'):format(aid, a.relationship_ids.PetOwner))
    end

    local uid = util.req_int(params, 'unit_id')
    local target = util.resolve_unit(uid)
    if dfhack.units.isDead(target) or not dfhack.units.isAdult(target) or not dfhack.units.isCitizen(target) then
        util.fail('INVALID_ARG', ('Target unit #%d must be a living adult citizen'):format(uid))
    end

    if params.clear_pasture ~= false then
        detach_unit_civzone(a)
    end
    a.following = target
    a.owner_type = df.unit_owner_type.TRAINER
    a.follow_distance = 1

    return {
        action = 'assign',
        animal_id = a.id,
        animal_name = util.visible_unit_name(a),
        profession = df.profession[a.profession] or tostring(a.profession),
        unit_id = target.id,
        unit_name = util.visible_unit_name(target),
        squad_id = (target.military.squad_id >= 0) and target.military.squad_id or nil,
    }
end

-- ---------------------------------------------------------------------------
-- 14. military_overview(params): Full Fair-Play Military & Defense Dashboard
-- ---------------------------------------------------------------------------

function military_overview(params)
    local gid = df.global.plotinfo.group_id
    local alerts = df.global.plotinfo.alerts

    local squads_out = {}
    for _, sq in ipairs(df.global.world.squads.all) do
        if sq.entity_id == gid then
            local uni = serialize_squad_uniform(sq, nil, true)
            local members_total, worn_total, specs_total, conflicts_total = 0, 0, 0, 0
            for _, p in ipairs(uni.positions) do
                members_total = members_total + 1
                worn_total = worn_total + p.equipped_summary.items_worn
                specs_total = specs_total + p.equipped_summary.specs_total
                if #p.labor_conflicts > 0 then conflicts_total = conflicts_total + 1 end
            end
            local cur_orders = {}
            for _, o in ipairs(sq.orders) do
                table.insert(cur_orders, tostring(o._type))
            end
            local off_map = squad_is_off_map(sq)
            table.insert(squads_out, {
                squad_id = sq.id,
                name = util.utf8(dfhack.military.getSquadName(sq.id)),
                members = members_total,
                capacity = #sq.positions,
                leader_vacant = (#sq.positions == 0 or sq.positions[0].occupant < 0),
                off_map = off_map,
                cur_routine_idx = sq.cur_routine_idx,
                cur_routine_name = (sq.cur_routine_idx >= 0 and sq.cur_routine_idx < #alerts.routines)
                    and util.utf8(alerts.routines[sq.cur_routine_idx].name) or nil,
                direct_orders = util.arr(cur_orders),
                rooms_count = #sq.rooms,
                ammo_specs = util.arr(serialize_ammo_vec(sq.ammo.ammunition)),
                supplies = uni.supplies,
                uniform_worn_specs = worn_total,
                uniform_total_specs = specs_total,
                soldiers_with_labor_conflicts = conflicts_total,
            })
        end
    end

    -- Traps & defense infrastructure summary
    local traps_summary = {
        cage_traps_armed = 0,
        cage_traps_empty = 0,
        weapon_traps = 0,
        weapon_trap_weapons_total = 0,
        stone_fall_traps = 0,
        pressure_plates = 0,
        levers = 0,
        upright_spikes = #df.global.world.buildings.other.WEAPON_UPRIGHT,
    }
    for _, tr in ipairs(df.global.world.buildings.other.TRAP) do
        if tr:getBuildStage() == tr:getMaxBuildStage() then
            if tr.trap_type == df.trap_type.CageTrap then
                local has_cage = false
                for _, ci in ipairs(tr.contained_items) do
                    if ci.item and df.item_cagest:is_instance(ci.item) then has_cage = true break end
                end
                if has_cage then traps_summary.cage_traps_armed = traps_summary.cage_traps_armed + 1
                else traps_summary.cage_traps_empty = traps_summary.cage_traps_empty + 1 end
            elseif tr.trap_type == df.trap_type.WeaponTrap then
                traps_summary.weapon_traps = traps_summary.weapon_traps + 1
                for _, ci in ipairs(tr.contained_items) do
                    if ci.item and (df.item_weaponst:is_instance(ci.item) or df.item_trapcompst:is_instance(ci.item)) then
                        traps_summary.weapon_trap_weapons_total = traps_summary.weapon_trap_weapons_total + 1
                    end
                end
            elseif tr.trap_type == df.trap_type.StoneFallTrap then
                traps_summary.stone_fall_traps = traps_summary.stone_fall_traps + 1
            elseif tr.trap_type == df.trap_type.PressurePlate then
                traps_summary.pressure_plates = traps_summary.pressure_plates + 1
            elseif tr.trap_type == df.trap_type.Lever then
                traps_summary.levers = traps_summary.levers + 1
            end
        end
    end

    local locked_doors = door_lock({action = 'list', locked_only = true})
    local cages_info = cage_manage({action = 'list'})
    local hostile_caged, strippable_items = 0, 0
    for _, list in ipairs({cages_info.built_cages, cages_info.occupied_cage_items}) do
        for _, c in ipairs(list) do
            for _, occ in ipairs(c.occupants) do
                if occ.hostile then
                    hostile_caged = hostile_caged + 1
                    strippable_items = strippable_items + occ.inventory_total
                end
            end
        end
    end

    return {
        squads = util.arr(squads_out),
        hunter_ammunition = util.arr(serialize_ammo_vec(df.global.plotinfo.equipment.hunter_ammunition)),
        barracks_and_archery = barracks_assign({action = 'list'}).zones,
        siege_engines = siege_link({action = 'list'}).engines,
        traps = traps_summary,
        locked_doors_and_hatches = locked_doors.count,
        cages = {
            built_count = #cages_info.built_cages,
            occupied_items_count = #cages_info.occupied_cage_items,
            hostile_captives = hostile_caged,
            hostile_strippable_items = strippable_items,
        },
        restraints = restraint_assign({action = 'list'}).restraints,
        war_animals = war_animal_assign({action = 'list'}).war_animals,
        burrows = burrow_manage({action = 'list'}),
    }
end
