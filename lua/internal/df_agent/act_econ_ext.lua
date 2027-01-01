-- Extended fair-play Economy, Industry, Workshops, Stockpiles, Kitchen, Stone,
-- Standing Orders, Items, Livestock, Power Networks, Work Order Conditions,
-- Bookkeeper Precision, and Cage/Restraint Assignments for DF v53.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_econ_ext cannot be called directly')
end

local utils = require('utils')
local stockpiles_plugin = require('plugins.stockpiles')
local util = reqscript('internal/df_agent/util')

--------------------------------------------------------------------------------
-- Shared Helpers (Fail-Fast + Strict Fair-Play Fog-of-War)
--------------------------------------------------------------------------------

local function req_bool(params, key)
    local v = params[key]
    if type(v) ~= 'boolean' then
        util.fail('INVALID_ARG', ('Parameter "%s" must be a boolean'):format(tostring(key)))
    end
    return v
end

local function opt_bool(params, key, default_val)
    if params[key] == nil then return default_val end
    return req_bool(params, key)
end

local function item_cage_id(item)
    local cont = dfhack.items.getContainer(item)
    if cont and (df.item_cagest:is_instance(cont) or df.item_animaltrapst:is_instance(cont)) then
        return cont.id
    end
    local holder = dfhack.items.getHolderUnit(item)
    if holder and holder.flags1.caged then
        local cref = dfhack.units.getGeneralRef(holder, df.general_ref_type.CONTAINED_IN_ITEM)
        if cref then
            return cref.item_id
        end
    end
    return nil
end

local function item_visible(item)
    if not item then return false end
    local f = item.flags
    if f.hidden or f.removed or f.garbage_collect then
        return false
    end
    local holder = dfhack.items.getHolderUnit(item)
    if holder and not util.unit_visible(holder) then
        return false
    end
    local ix, iy, iz = dfhack.items.getPosition(item)
    if not ix then return false end
    local pos = xyz2pos(ix, iy, iz)
    if not dfhack.maps.isValidTilePos(pos) then return false end
    return util.tile_visible(pos)
end

local function resolve_quality(val, key)
    if type(val) == 'number' then
        local n = math.floor(val)
        if n ~= val or df.item_quality[n] == nil then
            util.fail('INVALID_ARG', ('Invalid item quality index "%s" for "%s"'):format(tostring(val), tostring(key)))
        end
        return n
    elseif type(val) == 'string' then
        local low = val:lower()
        for i, qname in ipairs(df.item_quality) do
            if qname and qname:lower() == low then
                return i
            end
        end
        util.fail('INVALID_ARG', ('Unknown item quality "%s" for "%s"'):format(val, tostring(key)))
    end
    util.fail('INVALID_ARG', ('Invalid item quality "%s" for "%s"'):format(tostring(val), tostring(key)))
end

local function resolve_skill_level(val, key, allow_any)
    if type(val) == 'number' then
        local n = math.floor(val)
        if n ~= val or n < 0 then
            util.fail('INVALID_ARG', ('"%s" must be a non-negative integer'):format(key))
        end
        return n
    elseif type(val) == 'string' then
        local low = val:lower()
        if allow_any and (low == 'any' or low == 'unlimited' or low == 'max' or low == 'none') then
            return 3000
        end
        for i, sname in ipairs(df.skill_rating) do
            if sname and sname:lower() == low then
                return i
            end
        end
        util.fail('INVALID_ARG', ('Unknown skill rating "%s" for "%s"'):format(val, key))
    end
    util.fail('INVALID_ARG', ('Invalid skill level "%s" for "%s"'):format(tostring(val), key))
end

local function skill_level_name(lv)
    if lv >= 3000 then return 'Any' end
    return df.skill_rating[lv] or ('Level ' .. tostring(lv))
end

local function is_workshop_or_furnace(b)
    return df.building_workshopst:is_instance(b) or df.building_furnacest:is_instance(b)
end

local function linkable_kind(b)
    if df.building_stockpilest:is_instance(b) then return 'pile' end
    if is_workshop_or_furnace(b) then return 'workshop' end
    return nil
end

local function building_label(b)
    local btype = df.building_type[b:getType()] or tostring(b:getType())
    if df.building_stockpilest:is_instance(b) then
        local nm = util.utf8(b.name)
        if #nm == 0 then nm = 'Stockpile #' .. tostring(b.stockpile_number) end
        return {id = b.id, kind = 'stockpile', stockpile_number = b.stockpile_number, name = nm}
    elseif df.building_workshopst:is_instance(b) then
        return {id = b.id, kind = 'workshop', subtype = df.workshop_type[b:getSubtype()] or tostring(b:getSubtype()), name = util.utf8(b.name)}
    elseif df.building_furnacest:is_instance(b) then
        return {id = b.id, kind = 'furnace', subtype = df.furnace_type[b:getSubtype()] or tostring(b:getSubtype()), name = util.utf8(b.name)}
    end
    return {id = b.id, kind = btype, name = util.utf8(b.name)}
end

local function vec_contains_bld(vec, bld_id)
    for idx, b in ipairs(vec) do
        if b and b.id == bld_id then
            return idx
        end
    end
    return nil
end

local function link_buildings_reciprocal(from_bld, to_bld)
    if from_bld.id == to_bld.id then
        util.fail('INVALID_ARG', ('Cannot link building #%d to itself'):format(from_bld.id))
    end
    local fk = linkable_kind(from_bld)
    local tk = linkable_kind(to_bld)
    if not fk then
        util.fail('INVALID_ARG', ('Source building #%d is not a stockpile, workshop, or furnace'):format(from_bld.id))
    end
    if not tk then
        util.fail('INVALID_ARG', ('Target building #%d is not a stockpile, workshop, or furnace'):format(to_bld.id))
    end
    local fl = from_bld:getStockpileLinks()
    local tl = to_bld:getStockpileLinks()
    if not fl or not tl then
        util.fail('LUA_ERROR', 'Building lacks native stockpile_links structure')
    end
    local give_vec = (tk == 'pile') and fl.give_to_pile or fl.give_to_workshop
    local take_vec = (fk == 'pile') and tl.take_from_pile or tl.take_from_workshop
    local added = false
    if not vec_contains_bld(give_vec, to_bld.id) then
        give_vec:insert('#', to_bld)
        added = true
    end
    if not vec_contains_bld(take_vec, from_bld.id) then
        take_vec:insert('#', from_bld)
        added = true
    end
    return added
end

local function unlink_buildings_reciprocal(from_bld, to_bld)
    local fk = linkable_kind(from_bld)
    local tk = linkable_kind(to_bld)
    if not fk then
        util.fail('INVALID_ARG', ('Source building #%d is not a stockpile, workshop, or furnace'):format(from_bld.id))
    end
    if not tk then
        util.fail('INVALID_ARG', ('Target building #%d is not a stockpile, workshop, or furnace'):format(to_bld.id))
    end
    local fl = from_bld:getStockpileLinks()
    local tl = to_bld:getStockpileLinks()
    local give_vec = (tk == 'pile') and fl.give_to_pile or fl.give_to_workshop
    local take_vec = (fk == 'pile') and tl.take_from_pile or tl.take_from_workshop
    local removed = false
    local gi = vec_contains_bld(give_vec, to_bld.id)
    if gi ~= nil then
        give_vec:erase(gi)
        removed = true
    end
    local ti = vec_contains_bld(take_vec, from_bld.id)
    if ti ~= nil then
        take_vec:erase(ti)
        removed = true
    end
    return removed
end

local function serialize_links(bld)
    local lk = bld:getStockpileLinks()
    if not lk then return nil end
    local function map_vec(v)
        local out = {}
        for _, target in ipairs(v) do
            if target then table.insert(out, building_label(target)) end
        end
        return util.arr(out)
    end
    return {
        give_to_pile = map_vec(lk.give_to_pile),
        take_from_pile = map_vec(lk.take_from_pile),
        give_to_workshop = map_vec(lk.give_to_workshop),
        take_from_workshop = map_vec(lk.take_from_workshop),
    }
end

--------------------------------------------------------------------------------
-- 1. Standing Orders, Chores, Stockpile Reserves & Traffic Costs
--------------------------------------------------------------------------------

local STANDING_ORDER_ALIASES = {
    zone_only_drink = 'zoneonly_drink',
    zone_only_fish = 'zoneonly_fish',
}

local AUTO_LOOM_MODES = {
    [0] = 'off',
    [1] = 'dyed_only',
    [2] = 'all',
}
local AUTO_LOOM_PARSE = {
    off = 0, none = 0, disabled = 0,
    dyed = 1, dyed_only = 1,
    all = 2, on = 2, enabled = 2,
}

local JOB_CANCEL_MODES = {
    [0] = 'none',
    [1] = 'some',
    [2] = 'most',
    [3] = 'all',
}
local JOB_CANCEL_PARSE = {
    none = 0, off = 0,
    some = 1,
    most = 2,
    all = 3,
}

local function discover_standing_order_globals()
    local map = {}
    for k, _ in pairs(df.global) do
        local name = tostring(k)
        if name:sub(1, 16) == 'standing_orders_' then
            map[name:sub(17)] = name
        end
    end
    return map
end

local function snapshot_standing_orders(so_map)
    local orders = {}
    local keys = {}
    for short in pairs(so_map) do table.insert(keys, short) end
    table.sort(keys)
    for _, short in ipairs(keys) do
        local raw_val = df.global[so_map[short]]
        if short == 'auto_loom' then
            orders[short] = {value = raw_val, mode = AUTO_LOOM_MODES[raw_val] or tostring(raw_val)}
        elseif short == 'job_cancel_announce' then
            orders[short] = {value = raw_val, mode = JOB_CANCEL_MODES[raw_val] or tostring(raw_val)}
        else
            orders[short] = (raw_val ~= 0)
        end
    end
    local li = df.global.plotinfo.labor_info
    local chores_on = {}
    for lid, on in ipairs(li.chores) do
        if on and df.unit_labor[lid] then
            table.insert(chores_on, df.unit_labor[lid])
        end
    end
    local exempted = {}
    for _, uid in ipairs(li.chores_exempted_children) do
        local u = df.unit.find(uid)
        table.insert(exempted, {id = uid, name = u and util.visible_unit_name(u) or tostring(uid)})
    end
    local pm = df.global.plotinfo.main
    local ps = df.global.plotinfo.stockpile
    return {
        orders = orders,
        reserved_barrels = ps.reserved_barrels,
        reserved_bins = ps.reserved_bins,
        children_do_chores = li.flags.children_do_chores,
        chores_enabled = util.arr(chores_on),
        chores_exempted_children = util.arr(exempted),
        traffic_costs = {
            high = pm.traffic_cost_high,
            normal = pm.traffic_cost_normal,
            low = pm.traffic_cost_low,
            restricted = pm.traffic_cost_restricted,
        },
    }
end

local function parse_standing_order_value(short, v)
    if short == 'auto_loom' then
        if type(v) == 'boolean' then return v and 2 or 0 end
        if type(v) == 'number' and math.floor(v) == v and AUTO_LOOM_MODES[v] ~= nil then return v end
        if type(v) == 'string' and AUTO_LOOM_PARSE[v:lower()] ~= nil then return AUTO_LOOM_PARSE[v:lower()] end
        util.fail('INVALID_ARG', 'auto_loom must be 0|1|2, bool, or "off"|"dyed_only"|"all"')
    elseif short == 'job_cancel_announce' then
        if type(v) == 'number' and math.floor(v) == v and JOB_CANCEL_MODES[v] ~= nil then return v end
        if type(v) == 'string' and JOB_CANCEL_PARSE[v:lower()] ~= nil then return JOB_CANCEL_PARSE[v:lower()] end
        util.fail('INVALID_ARG', 'job_cancel_announce must be 0|1|2|3 or "none"|"some"|"most"|"all"')
    else
        if type(v) == 'boolean' then return v and 1 or 0 end
        if type(v) == 'number' and (v == 0 or v == 1) then return v end
        util.fail('INVALID_ARG', ('Standing order "%s" must be a boolean or 0|1'):format(short))
    end
end

local STANDING_META_KEYS = {
    action = true, orders = true, reserved_barrels = true, reserved_bins = true,
    children_do_chores = true, chores = true, exempt_child = true, unexempt_child = true,
    traffic_costs = true,
}

function standing_orders(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local so_map = discover_standing_order_globals()

    if action == 'get' then
        return snapshot_standing_orders(so_map)
    elseif action ~= 'set' then
        util.fail('INVALID_ARG', 'standing_orders action must be get|set')
    end

    -- Collect and validate ALL mutations before applying any (atomic Fail-Fast).
    local pending_so = {}
    local function stage_so(raw_key, val)
        local k = tostring(raw_key):lower()
        if k:sub(1, 16) == 'standing_orders_' then k = k:sub(17) end
        k = STANDING_ORDER_ALIASES[k] or k
        local gname = so_map[k]
        if not gname then
            local valid = {}
            for s in pairs(so_map) do table.insert(valid, s) end
            table.sort(valid)
            util.fail('INVALID_ARG', ('Unknown standing order "%s". Valid: %s'):format(tostring(raw_key), table.concat(valid, ', ')))
        end
        pending_so[k] = {gname = gname, val = parse_standing_order_value(k, val)}
    end

    if params.orders ~= nil then
        if type(params.orders) ~= 'table' then
            util.fail('INVALID_ARG', 'standing_orders "orders" must be an object mapping flag -> value')
        end
        for k, v in pairs(params.orders) do
            stage_so(k, v)
        end
    end
    for k, v in pairs(params) do
        if not STANDING_META_KEYS[k] then
            stage_so(k, v)
        end
    end

    local new_barrels, new_bins
    if params.reserved_barrels ~= nil then
        new_barrels = util.req_int(params, 'reserved_barrels')
        if new_barrels < 0 then util.fail('INVALID_ARG', 'reserved_barrels must be >= 0') end
    end
    if params.reserved_bins ~= nil then
        new_bins = util.req_int(params, 'reserved_bins')
        if new_bins < 0 then util.fail('INVALID_ARG', 'reserved_bins must be >= 0') end
    end

    local new_children_chores = nil
    if params.children_do_chores ~= nil then
        new_children_chores = req_bool(params, 'children_do_chores')
    end

    local pending_chores = {}
    if params.chores ~= nil then
        if type(params.chores) ~= 'table' then
            util.fail('INVALID_ARG', 'chores must be an object mapping df.unit_labor name -> boolean')
        end
        for lname, flag in pairs(params.chores) do
            local lid = df.unit_labor[tostring(lname):upper()]
            if lid == nil or lid < 0 or lid >= #df.global.plotinfo.labor_info.chores then
                util.fail('INVALID_ARG', ('Unknown chore labor "%s"'):format(tostring(lname)))
            end
            if type(flag) ~= 'boolean' then
                util.fail('INVALID_ARG', ('Chore "%s" value must be boolean'):format(tostring(lname)))
            end
            pending_chores[lid] = flag
        end
    end

    local exempt_u, unexempt_u
    if params.exempt_child ~= nil then
        exempt_u = util.resolve_unit(util.req_int(params, 'exempt_child'))
        if not dfhack.units.isCitizen(exempt_u) or not dfhack.units.isChild(exempt_u) then
            util.fail('INVALID_ARG', ('Unit #%d is not a fortress child'):format(exempt_u.id))
        end
    end
    if params.unexempt_child ~= nil then
        unexempt_u = util.resolve_unit(util.req_int(params, 'unexempt_child'))
    end

    local pending_traffic = {}
    local TRAFFIC_MAP = {
        high = 'traffic_cost_high',
        normal = 'traffic_cost_normal',
        low = 'traffic_cost_low',
        restricted = 'traffic_cost_restricted',
    }
    if params.traffic_costs ~= nil then
        if type(params.traffic_costs) ~= 'table' then
            util.fail('INVALID_ARG', 'traffic_costs must be an object with keys high|normal|low|restricted')
        end
        for k, v in pairs(params.traffic_costs) do
            local field = TRAFFIC_MAP[tostring(k):lower()]
            if not field then
                util.fail('INVALID_ARG', ('Unknown traffic_costs key "%s" (valid: high, normal, low, restricted)'):format(tostring(k)))
            end
            local iv = tonumber(v)
            if not iv or math.floor(iv) ~= iv or iv < 1 then
                util.fail('INVALID_ARG', ('traffic_costs.%s must be an integer >= 1'):format(tostring(k)))
            end
            pending_traffic[field] = math.floor(iv)
        end
    end

    -- Apply validated changes
    local changed = {}
    for short, rec in pairs(pending_so) do
        local prev = df.global[rec.gname]
        df.global[rec.gname] = rec.val
        table.insert(changed, {key = short, from = prev, to = rec.val})
    end
    if new_barrels ~= nil then
        local prev = df.global.plotinfo.stockpile.reserved_barrels
        df.global.plotinfo.stockpile.reserved_barrels = new_barrels
        table.insert(changed, {key = 'reserved_barrels', from = prev, to = new_barrels})
    end
    if new_bins ~= nil then
        local prev = df.global.plotinfo.stockpile.reserved_bins
        df.global.plotinfo.stockpile.reserved_bins = new_bins
        table.insert(changed, {key = 'reserved_bins', from = prev, to = new_bins})
    end
    if new_children_chores ~= nil then
        local prev = df.global.plotinfo.labor_info.flags.children_do_chores
        df.global.plotinfo.labor_info.flags.children_do_chores = new_children_chores
        table.insert(changed, {key = 'children_do_chores', from = prev, to = new_children_chores})
    end
    for lid, flag in pairs(pending_chores) do
        local prev = df.global.plotinfo.labor_info.chores[lid]
        df.global.plotinfo.labor_info.chores[lid] = flag
        table.insert(changed, {key = 'chore:' .. df.unit_labor[lid], from = prev, to = flag})
    end
    if exempt_u then
        utils.insert_sorted(df.global.plotinfo.labor_info.chores_exempted_children, exempt_u.id)
        table.insert(changed, {key = 'exempt_child', unit_id = exempt_u.id})
    end
    if unexempt_u then
        utils.erase_sorted(df.global.plotinfo.labor_info.chores_exempted_children, unexempt_u.id)
        table.insert(changed, {key = 'unexempt_child', unit_id = unexempt_u.id})
    end
    for field, iv in pairs(pending_traffic) do
        local prev = df.global.plotinfo.main[field]
        df.global.plotinfo.main[field] = iv
        table.insert(changed, {key = field, from = prev, to = iv})
    end

    local snap = snapshot_standing_orders(so_map)
    snap.changed = util.arr(changed)
    return snap
end

--------------------------------------------------------------------------------
-- 2. Workshop & Furnace Profile Configuration
--------------------------------------------------------------------------------

local function snapshot_workshop(b)
    local prof = b:getWorkshopProfile()
    local workers = {}
    for _, uid in ipairs(prof.permitted_workers) do
        local u = df.unit.find(uid)
        table.insert(workers, {
            id = uid,
            name = u and util.visible_unit_name(u) or tostring(uid),
            alive = (u ~= nil) and not dfhack.units.isDead(u),
        })
    end
    local blocked = {}
    for lid, is_blk in ipairs(prof.blocked_labors) do
        if is_blk and df.unit_labor[lid] then
            table.insert(blocked, df.unit_labor[lid])
        end
    end
    local is_ws = df.building_workshopst:is_instance(b)
    return {
        building_id = b.id,
        kind = is_ws and 'Workshop' or 'Furnace',
        subtype = is_ws and (df.workshop_type[b:getSubtype()] or tostring(b:getSubtype()))
                        or (df.furnace_type[b:getSubtype()] or tostring(b:getSubtype())),
        name = util.utf8(b.name),
        pos = {x = b.x1, y = b.y1, z = b.z},
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        active_jobs = #b.jobs,
        min_level = prof.min_level,
        min_level_name = skill_level_name(prof.min_level),
        max_level = prof.max_level,
        max_level_name = skill_level_name(prof.max_level),
        max_general_orders = prof.max_general_orders,
        block_general_orders = prof.flags.block_general_orders,
        permitted_workers = util.arr(workers),
        blocked_labors = util.arr(blocked),
        links = serialize_links(b),
    }
end

local function normalize_id_list(val, key)
    if type(val) == 'number' then
        local n = math.floor(val)
        if n ~= val then util.fail('INVALID_ARG', ('"%s" must be integer ID(s)'):format(key)) end
        return {n}
    elseif type(val) == 'table' then
        local out = {}
        for _, v in ipairs(val) do
            local n = tonumber(v)
            if not n or math.floor(n) ~= n then
                util.fail('INVALID_ARG', ('"%s" must contain integer IDs'):format(key))
            end
            table.insert(out, math.floor(n))
        end
        return out
    end
    util.fail('INVALID_ARG', ('"%s" must be an integer ID or array of integer IDs'):format(key))
end

local function normalize_str_list(val, key)
    if type(val) == 'string' then return {val} end
    if type(val) == 'table' then
        local out = {}
        for _, v in ipairs(val) do
            if type(v) ~= 'string' or #v == 0 then
                util.fail('INVALID_ARG', ('"%s" must contain non-empty strings'):format(key))
            end
            table.insert(out, v)
        end
        return out
    end
    util.fail('INVALID_ARG', ('"%s" must be a string or array of strings'):format(key))
end

function workshop_config(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    if not is_workshop_or_furnace(b) then
        util.fail('INVALID_ARG', ('Building #%d (%s) is not a workshop or furnace'):format(
            bid, df.building_type[b:getType()] or tostring(b:getType())))
    end
    local prof = b:getWorkshopProfile()
    if not prof then
        util.fail('LUA_ERROR', ('Building #%d has no workshop_profile'):format(bid))
    end

    if action == 'get' then
        return snapshot_workshop(b)
    elseif action ~= 'set' then
        util.fail('INVALID_ARG', 'workshop_config action must be get|set')
    end

    local new_min = (params.min_level ~= nil) and resolve_skill_level(params.min_level, 'min_level', false) or prof.min_level
    local new_max = (params.max_level ~= nil) and resolve_skill_level(params.max_level, 'max_level', true) or prof.max_level
    if new_min > new_max then
        util.fail('INVALID_ARG', ('min_level (%d) cannot exceed max_level (%d)'):format(new_min, new_max))
    end

    local new_max_orders = nil
    if params.max_general_orders ~= nil then
        new_max_orders = util.req_int(params, 'max_general_orders')
        if new_max_orders < 0 then
            util.fail('INVALID_ARG', 'max_general_orders must be >= 0')
        end
    end

    local new_block_orders = nil
    if params.block_general_orders ~= nil then
        new_block_orders = req_bool(params, 'block_general_orders')
    end

    -- Validate worker changes before mutating
    local function validate_worker(uid)
        local u = util.resolve_unit(uid)
        if dfhack.units.isDead(u) or not dfhack.units.isCitizen(u) or not dfhack.units.isAdult(u) then
            util.fail('INVALID_ARG', ('Unit #%d is not a living adult citizen'):format(uid))
        end
        return u
    end

    local set_workers = nil
    if params.set_workers ~= nil then
        set_workers = normalize_id_list(params.set_workers, 'set_workers')
        for _, uid in ipairs(set_workers) do validate_worker(uid) end
    end
    local add_workers = {}
    if params.add_worker ~= nil then
        for _, uid in ipairs(normalize_id_list(params.add_worker, 'add_worker')) do
            validate_worker(uid)
            table.insert(add_workers, uid)
        end
    end
    if params.add_workers ~= nil then
        for _, uid in ipairs(normalize_id_list(params.add_workers, 'add_workers')) do
            validate_worker(uid)
            table.insert(add_workers, uid)
        end
    end
    local remove_workers = {}
    if params.remove_worker ~= nil then
        for _, uid in ipairs(normalize_id_list(params.remove_worker, 'remove_worker')) do
            table.insert(remove_workers, uid)
        end
    end
    if params.remove_workers ~= nil then
        for _, uid in ipairs(normalize_id_list(params.remove_workers, 'remove_workers')) do
            table.insert(remove_workers, uid)
        end
    end

    -- Validate blocked labor changes
    local block_lids, unblock_lids = {}, {}
    if params.block_labor ~= nil then
        for _, ln in ipairs(normalize_str_list(params.block_labor, 'block_labor')) do
            local lid = df.unit_labor[ln:upper()]
            if lid == nil or lid < 0 or lid >= #prof.blocked_labors then
                util.fail('INVALID_ARG', ('Unknown unit_labor "%s"'):format(ln))
            end
            table.insert(block_lids, lid)
        end
    end
    if params.unblock_labor ~= nil then
        for _, ln in ipairs(normalize_str_list(params.unblock_labor, 'unblock_labor')) do
            local lid = df.unit_labor[ln:upper()]
            if lid == nil or lid < 0 or lid >= #prof.blocked_labors then
                util.fail('INVALID_ARG', ('Unknown unit_labor "%s"'):format(ln))
            end
            table.insert(unblock_lids, lid)
        end
    end

    -- Validate link targets before mutating
    local function resolve_targets(key, expect_kind)
        if params[key] == nil then return {} end
        local ids = normalize_id_list(params[key], key)
        local out = {}
        for _, tid in ipairs(ids) do
            local tb = util.resolve_building(tid)
            if linkable_kind(tb) ~= expect_kind then
                util.fail('INVALID_ARG', ('"%s" target #%d must be a %s'):format(key, tid, expect_kind))
            end
            table.insert(out, tb)
        end
        return out
    end

    local give_piles = resolve_targets('give_to_pile', 'pile')
    local take_piles = resolve_targets('take_from_pile', 'pile')
    local un_give_piles = resolve_targets('unlink_give_pile', 'pile')
    local un_take_piles = resolve_targets('unlink_take_pile', 'pile')
    local give_ws = resolve_targets('give_to_workshop', 'workshop')
    local take_ws = resolve_targets('take_from_workshop', 'workshop')
    local un_give_ws = resolve_targets('unlink_give_workshop', 'workshop')
    local un_take_ws = resolve_targets('unlink_take_workshop', 'workshop')

    -- Commit mutations
    prof.min_level = new_min
    prof.max_level = new_max
    if new_max_orders ~= nil then prof.max_general_orders = new_max_orders end
    if new_block_orders ~= nil then prof.flags.block_general_orders = new_block_orders end

    if set_workers ~= nil then
        prof.permitted_workers:resize(0)
        for _, uid in ipairs(set_workers) do
            utils.insert_sorted(prof.permitted_workers, uid)
        end
    end
    for _, uid in ipairs(add_workers) do
        utils.insert_sorted(prof.permitted_workers, uid)
    end
    for _, uid in ipairs(remove_workers) do
        utils.erase_sorted(prof.permitted_workers, uid)
    end
    for _, lid in ipairs(block_lids) do prof.blocked_labors[lid] = true end
    for _, lid in ipairs(unblock_lids) do prof.blocked_labors[lid] = false end

    for _, sp in ipairs(give_piles) do link_buildings_reciprocal(b, sp) end
    for _, sp in ipairs(take_piles) do link_buildings_reciprocal(sp, b) end
    for _, sp in ipairs(un_give_piles) do unlink_buildings_reciprocal(b, sp) end
    for _, sp in ipairs(un_take_piles) do unlink_buildings_reciprocal(sp, b) end
    for _, tw in ipairs(give_ws) do link_buildings_reciprocal(b, tw) end
    for _, tw in ipairs(take_ws) do link_buildings_reciprocal(tw, b) end
    for _, tw in ipairs(un_give_ws) do unlink_buildings_reciprocal(b, tw) end
    for _, tw in ipairs(un_take_ws) do unlink_buildings_reciprocal(tw, b) end

    dfhack.job.checkBuildingsNow()
    return snapshot_workshop(b)
end

--------------------------------------------------------------------------------
-- 3. Workshop / Building Job Queue Inspection & Control
--------------------------------------------------------------------------------

local function serialize_building_job(idx, j)
    local worker = dfhack.job.getWorker(j)
    local mat = (j.mat_type >= 0) and dfhack.matinfo.decode(j.mat_type, j.mat_index) or nil
    return {
        index = idx,
        job_id = j.id,
        job_type = df.job_type[j.job_type] or tostring(j.job_type),
        name = util.utf8(dfhack.job.getName(j)),
        reaction_name = (j.reaction_name and #j.reaction_name > 0) and j.reaction_name or nil,
        material = mat and mat:toString() or nil,
        worker_id = worker and worker.id or nil,
        worker_name = worker and util.visible_unit_name(worker) or nil,
        suspend = j.flags.suspend,
        do_now = j.flags.do_now,
        ['repeat'] = j.flags['repeat'],
        working = j.flags.working,
        by_manager = j.flags.by_manager,
    }
end

function workshop_jobs(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        if params.building_id ~= nil then
            local b = util.resolve_building(util.req_int(params, 'building_id'))
            local jobs = {}
            for i, j in ipairs(b.jobs) do
                table.insert(jobs, serialize_building_job(i, j))
            end
            return {
                building = building_label(b),
                job_count = #jobs,
                jobs = util.arr(jobs),
            }
        end
        local by_bld = {}
        local total = 0
        for _, b in ipairs(df.global.world.buildings.all) do
            if #b.jobs > 0 then
                local bjobs = {}
                for i, j in ipairs(b.jobs) do
                    table.insert(bjobs, serialize_building_job(i, j))
                    total = total + 1
                end
                table.insert(by_bld, {
                    building = building_label(b),
                    pos = {x = b.x1, y = b.y1, z = b.z},
                    jobs = util.arr(bjobs),
                })
            end
        end
        return {total_jobs = total, buildings = util.arr(by_bld)}
    end

    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    local targets = {}

    if params.all == true then
        if action == 'promote' or action == 'demote' then
            util.fail('INVALID_ARG', 'promote/demote cannot be used with all=true')
        end
        for i, j in ipairs(b.jobs) do
            table.insert(targets, {idx = i, job = j})
        end
    elseif params.job_id ~= nil then
        local jid = util.req_int(params, 'job_id')
        for i, j in ipairs(b.jobs) do
            if j.id == jid then
                table.insert(targets, {idx = i, job = j})
                break
            end
        end
        if #targets == 0 then
            util.fail('NOT_FOUND', ('Job #%d not found on building #%d'):format(jid, bid))
        end
    elseif params.job_index ~= nil then
        local jidx = util.req_int(params, 'job_index')
        if jidx < 0 or jidx >= #b.jobs then
            util.fail('INVALID_ARG', ('job_index %d out of range [0..%d] for building #%d'):format(jidx, #b.jobs - 1, bid))
        end
        table.insert(targets, {idx = jidx, job = b.jobs[jidx]})
    else
        util.fail('INVALID_ARG', 'workshop_jobs requires job_id, job_index, or all=true')
    end

    local affected = {}
    if action == 'suspend' then
        for _, t in ipairs(targets) do
            t.job.flags.suspend = true
            t.job.flags.working = false
            dfhack.job.removeWorker(t.job, 0)
            table.insert(affected, t.job.id)
        end
    elseif action == 'unsuspend' then
        for _, t in ipairs(targets) do
            t.job.flags.suspend = false
            table.insert(affected, t.job.id)
        end
    elseif action == 'do_now' then
        local val = opt_bool(params, 'value', true)
        for _, t in ipairs(targets) do
            t.job.flags.do_now = val
            table.insert(affected, t.job.id)
        end
    elseif action == 'repeat' then
        local val = opt_bool(params, 'value', true)
        for _, t in ipairs(targets) do
            t.job.flags['repeat'] = val
            table.insert(affected, t.job.id)
        end
    elseif action == 'cancel' then
        -- Collect job pointers first because removeJob erases from b.jobs
        local to_rm = {}
        for _, t in ipairs(targets) do
            table.insert(to_rm, {id = t.job.id, job = t.job})
        end
        for _, r in ipairs(to_rm) do
            dfhack.job.removeJob(r.job)
            table.insert(affected, r.id)
        end
    elseif action == 'promote' then
        local t = targets[1]
        if t.idx > 0 then
            local prev = b.jobs[t.idx - 1]
            b.jobs[t.idx - 1] = t.job
            b.jobs[t.idx] = prev
        end
        table.insert(affected, t.job.id)
    elseif action == 'demote' then
        local t = targets[1]
        if t.idx < #b.jobs - 1 then
            local nxt = b.jobs[t.idx + 1]
            b.jobs[t.idx + 1] = t.job
            b.jobs[t.idx] = nxt
        end
        table.insert(affected, t.job.id)
    else
        util.fail('INVALID_ARG', 'workshop_jobs action must be list|suspend|unsuspend|do_now|repeat|cancel|promote|demote')
    end

    dfhack.job.checkBuildingsNow()
    local rem = {}
    for i, j in ipairs(b.jobs) do
        table.insert(rem, serialize_building_job(i, j))
    end
    return {
        action = action,
        building = building_label(b),
        affected_job_ids = util.arr(affected),
        jobs = util.arr(rem),
    }
end

--------------------------------------------------------------------------------
-- 4. Stockpile Links & Stockpile Filters
--------------------------------------------------------------------------------

function stockpile_link(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        if params.building_id ~= nil then
            local b = util.resolve_building(util.req_int(params, 'building_id'))
            if not linkable_kind(b) then
                util.fail('INVALID_ARG', ('Building #%d is not a stockpile, workshop, or furnace'):format(b.id))
            end
            local res = {
                building = building_label(b),
                links = serialize_links(b),
            }
            if df.building_stockpilest:is_instance(b) then
                res.take_from_links_only = b.stockpile_flag.use_links_only
            end
            return res
        end
        local linked = {}
        for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
            local lk = sp.links
            local n = #lk.give_to_pile + #lk.take_from_pile + #lk.give_to_workshop + #lk.take_from_workshop
            if n > 0 or sp.stockpile_flag.use_links_only then
                table.insert(linked, {
                    building = building_label(sp),
                    take_from_links_only = sp.stockpile_flag.use_links_only,
                    links = serialize_links(sp),
                })
            end
        end
        local function scan_ws(vec)
            for _, b in ipairs(vec) do
                local lk = b:getStockpileLinks()
                if lk then
                    local n = #lk.give_to_pile + #lk.take_from_pile + #lk.give_to_workshop + #lk.take_from_workshop
                    if n > 0 then
                        table.insert(linked, {
                            building = building_label(b),
                            links = serialize_links(b),
                        })
                    end
                end
            end
        end
        scan_ws(df.global.world.buildings.other.WORKSHOP_ANY)
        scan_ws(df.global.world.buildings.other.FURNACE_ANY)
        return {
            linked_count = #linked,
            stockpile_count = #df.global.world.buildings.other.STOCKPILE,
            linked = util.arr(linked),
        }
    elseif action == 'link' then
        local from_bld = util.resolve_building(util.req_int(params, 'from_id'))
        local to_bld = util.resolve_building(util.req_int(params, 'to_id'))
        local added = link_buildings_reciprocal(from_bld, to_bld)
        if params.take_from_links_only ~= nil then
            if not df.building_stockpilest:is_instance(to_bld) then
                util.fail('INVALID_ARG', 'take_from_links_only can only be set when target building is a stockpile')
            end
            to_bld.stockpile_flag.use_links_only = req_bool(params, 'take_from_links_only')
        end
        local to_lo = nil
        if df.building_stockpilest:is_instance(to_bld) then
            to_lo = to_bld.stockpile_flag.use_links_only
        end
        dfhack.job.checkBuildingsNow()
        return {
            action = 'link',
            added = added,
            from = building_label(from_bld),
            to = building_label(to_bld),
            to_take_from_links_only = to_lo,
        }
    elseif action == 'unlink' then
        local from_bld = util.resolve_building(util.req_int(params, 'from_id'))
        local to_bld = util.resolve_building(util.req_int(params, 'to_id'))
        local removed = unlink_buildings_reciprocal(from_bld, to_bld)
        dfhack.job.checkBuildingsNow()
        return {
            action = 'unlink',
            removed = removed,
            from = building_label(from_bld),
            to = building_label(to_bld),
        }
    elseif action == 'set_links_only' then
        local bid = util.req_int(params, 'building_id')
        local sp = util.resolve_building(bid)
        if not df.building_stockpilest:is_instance(sp) then
            util.fail('INVALID_ARG', ('Building #%d is not a stockpile'):format(bid))
        end
        local val
        if params.take_from_links_only ~= nil then
            val = req_bool(params, 'take_from_links_only')
        elseif params.enabled ~= nil then
            val = req_bool(params, 'enabled')
        else
            util.fail('INVALID_ARG', 'set_links_only requires boolean "take_from_links_only" or "enabled"')
        end
        sp.stockpile_flag.use_links_only = val
        dfhack.job.checkBuildingsNow()
        return {
            action = 'set_links_only',
            building = building_label(sp),
            take_from_links_only = sp.stockpile_flag.use_links_only,
        }
    else
        util.fail('INVALID_ARG', 'stockpile_link action must be list|link|unlink|set_links_only')
    end
end

local STOCKPILE_CATEGORY_FLAGS = {
    'animals', 'food', 'furniture', 'corpses', 'refuse', 'stone', 'ammo',
    'coins', 'bars_blocks', 'gems', 'finished_goods', 'leather', 'cloth',
    'wood', 'weapons', 'armor', 'sheet',
}
local STOCKPILE_CATEGORY_SET = utils.invert(STOCKPILE_CATEGORY_FLAGS)
local QUALITY_CATEGORIES = {'furniture', 'finished_goods', 'weapons', 'armor', 'ammo'}
local QUALITY_CATEGORY_SET = utils.invert(QUALITY_CATEGORIES)
local DYED_CATEGORIES = {'armor', 'cloth', 'leather', 'finished_goods'}
local DYED_CATEGORY_SET = utils.invert(DYED_CATEGORIES)
local USABLE_CATEGORIES = {'weapons', 'armor'}
local USABLE_CATEGORY_SET = utils.invert(USABLE_CATEGORIES)

local function read_quality_array(qarr)
    local out = {}
    for i = 0, #qarr - 1 do
        local qn = df.item_quality[i] or tostring(i)
        out[qn] = not not qarr[i]
    end
    return out
end

local function write_quality_array(qarr, spec, key)
    if type(spec) ~= 'table' then
        util.fail('INVALID_ARG', ('"%s" must be an array of quality names or object mapping quality -> boolean'):format(key))
    end
    -- Detect array vs map form
    local is_array = (#spec > 0)
    if is_array then
        local enabled = {}
        for _, q in ipairs(spec) do
            enabled[resolve_quality(q, key)] = true
        end
        for i = 0, #qarr - 1 do
            qarr[i] = not not enabled[i]
        end
    else
        for qk, qv in pairs(spec) do
            local qi = resolve_quality(qk, key)
            if type(qv) ~= 'boolean' then
                util.fail('INVALID_ARG', ('"%s.%s" must be a boolean'):format(key, tostring(qk)))
            end
            qarr[qi] = qv
        end
    end
end

local function snapshot_stockpile_filter(sp)
    local st = sp.settings
    local cats = {}
    local enabled_cats = {}
    for _, cname in ipairs(STOCKPILE_CATEGORY_FLAGS) do
        local on = not not st.flags[cname]
        cats[cname] = on
        if on then table.insert(enabled_cats, cname) end
    end
    return {
        building = building_label(sp),
        pos = {x = sp.x1, y = sp.y1, z = sp.z},
        take_from_links_only = sp.stockpile_flag.use_links_only,
        containers = {
            max_barrels = sp.storage.max_barrels,
            max_bins = sp.storage.max_bins,
            max_wheelbarrows = sp.storage.max_wheelbarrows,
        },
        categories = cats,
        enabled_categories = util.arr(enabled_cats),
        misc = {
            allow_organic = st.misc.allow_organic,
            allow_inorganic = st.misc.allow_inorganic,
        },
        animals = {
            empty_cages = st.animals.empty_cages,
            empty_traps = st.animals.empty_traps,
        },
        food = {
            prepared_meals = st.food.prepared_meals,
        },
        refuse = {
            fresh_raw_hide = st.refuse.fresh_raw_hide,
            rotten_raw_hide = st.refuse.rotten_raw_hide,
        },
        furniture = {
            quality_core = read_quality_array(st.furniture.quality_core),
            quality_total = read_quality_array(st.furniture.quality_total),
        },
        finished_goods = {
            dyed = st.finished_goods.dyed,
            undyed = st.finished_goods.undyed,
            quality_core = read_quality_array(st.finished_goods.quality_core),
            quality_total = read_quality_array(st.finished_goods.quality_total),
        },
        weapons = {
            usable = st.weapons.usable,
            unusable = st.weapons.unusable,
            quality_core = read_quality_array(st.weapons.quality_core),
            quality_total = read_quality_array(st.weapons.quality_total),
        },
        armor = {
            usable = st.armor.usable,
            unusable = st.armor.unusable,
            dyed = st.armor.dyed,
            undyed = st.armor.undyed,
            quality_core = read_quality_array(st.armor.quality_core),
            quality_total = read_quality_array(st.armor.quality_total),
        },
        ammo = {
            quality_core = read_quality_array(st.ammo.quality_core),
            quality_total = read_quality_array(st.ammo.quality_total),
        },
        cloth = {
            dyed = st.cloth.dyed,
            undyed = st.cloth.undyed,
        },
        leather = {
            dyed = st.leather.dyed,
            undyed = st.leather.undyed,
        },
    }
end

local function list_dfstock_presets(search)
    local out = {}
    local needle = search and search:lower() or nil
    local function scan(dir, prefix)
        local entries = dfhack.filesystem.listdir_recursive(dir, 0, false)
        if not entries then return end
        for _, e in ipairs(entries) do
            if not e.isdir and e.path:lower():endswith('.dfstock') then
                local name = prefix .. e.path:sub(1, -9)
                if not needle or name:lower():find(needle, 1, true) then
                    table.insert(out, name)
                end
            end
        end
    end
    scan(dfhack.getConfigPath() .. '/stockpiles', '')
    scan(dfhack.getHackPath() .. '/data/stockpiles', 'library/')
    table.sort(out)
    return out
end

function stockpile_filter(params)
    params = params or {}
    local action = (params.action or 'get'):lower()

    if action == 'list_presets' then
        local presets = list_dfstock_presets(params.search)
        return {count = #presets, presets = util.arr(presets)}
    end

    local bid = util.req_int(params, 'building_id')
    local sp = util.resolve_building(bid)
    if not df.building_stockpilest:is_instance(sp) then
        util.fail('INVALID_ARG', ('Building #%d is not a stockpile'):format(bid))
    end

    if action == 'get' then
        return snapshot_stockpile_filter(sp)
    elseif action == 'import_preset' then
        local raw_preset = util.req_str(params, 'preset')
        local mode = (params.mode or 'set'):lower()
        if mode ~= 'set' and mode ~= 'enable' and mode ~= 'disable' then
            util.fail('INVALID_ARG', 'import_preset mode must be set|enable|disable')
        end
        local filters = {}
        if params.filters ~= nil then
            filters = normalize_str_list(params.filters, 'filters')
        end
        local cfg_dir = dfhack.getConfigPath() .. '/stockpiles'
        local lib_dir = dfhack.getHackPath() .. '/data/stockpiles'
        local resolved_name = raw_preset
        local exists = false
        if raw_preset:startswith('library/') then
            exists = dfhack.filesystem.isfile(lib_dir .. '/' .. raw_preset:sub(9) .. '.dfstock')
        elseif dfhack.filesystem.isfile(cfg_dir .. '/' .. raw_preset .. '.dfstock') then
            exists = true
        elseif dfhack.filesystem.isfile(lib_dir .. '/' .. raw_preset .. '.dfstock') then
            resolved_name = 'library/' .. raw_preset
            exists = true
        end
        if not exists then
            util.fail('NOT_FOUND', ('Stockpile preset "%s" not found (use action="list_presets" to inspect available .dfstock files)'):format(raw_preset))
        end
        stockpiles_plugin.import_settings(resolved_name, {id = sp.id, mode = mode, filters = filters})
        dfhack.job.checkBuildingsNow()
        local snap = snapshot_stockpile_filter(sp)
        snap.imported_preset = resolved_name
        snap.import_mode = mode
        return snap
    elseif action == 'export_preset' then
        local name = util.req_str(params, 'name')
        local includes = params.includes and normalize_str_list(params.includes, 'includes') or nil
        stockpiles_plugin.export_settings(name, {id = sp.id, includes = includes})
        return {exported = true, name = name, building_id = sp.id}
    elseif action ~= 'set' then
        util.fail('INVALID_ARG', 'stockpile_filter action must be get|set|import_preset|export_preset|list_presets')
    end

    local st = sp.settings
    -- Validate category param if supplied
    local cat_target = params.category and tostring(params.category):lower() or nil
    if cat_target and not STOCKPILE_CATEGORY_SET[cat_target] then
        util.fail('INVALID_ARG', ('Unknown stockpile category "%s"'):format(cat_target))
    end
    if params.categories ~= nil then
        if type(params.categories) ~= 'table' then
            util.fail('INVALID_ARG', 'categories must be an object mapping category name -> boolean')
        end
        for ck, cv in pairs(params.categories) do
            local cl = tostring(ck):lower()
            if not STOCKPILE_CATEGORY_SET[cl] then
                util.fail('INVALID_ARG', ('Unknown stockpile category "%s"'):format(tostring(ck)))
            end
            if type(cv) ~= 'boolean' then
                util.fail('INVALID_ARG', ('categories.%s must be a boolean'):format(tostring(ck)))
            end
        end
    end

    -- Apply category flags
    if params.categories ~= nil then
        for ck, cv in pairs(params.categories) do
            st.flags[tostring(ck):lower()] = cv
        end
    end

    -- Apply top-level scalar toggles
    if params.empty_cages ~= nil then st.animals.empty_cages = req_bool(params, 'empty_cages') end
    if params.empty_traps ~= nil then st.animals.empty_traps = req_bool(params, 'empty_traps') end
    if params.prepared_meals ~= nil then st.food.prepared_meals = req_bool(params, 'prepared_meals') end
    if params.allow_organic ~= nil then st.misc.allow_organic = req_bool(params, 'allow_organic') end
    if params.allow_inorganic ~= nil then st.misc.allow_inorganic = req_bool(params, 'allow_inorganic') end
    if params.fresh_raw_hide ~= nil then st.refuse.fresh_raw_hide = req_bool(params, 'fresh_raw_hide') end
    if params.rotten_raw_hide ~= nil then st.refuse.rotten_raw_hide = req_bool(params, 'rotten_raw_hide') end
    if params.take_from_links_only ~= nil then sp.stockpile_flag.use_links_only = req_bool(params, 'take_from_links_only') end

    -- Usable / unusable (weapons, armor)
    if params.usable ~= nil or params.unusable ~= nil then
        local targets = cat_target and {cat_target} or USABLE_CATEGORIES
        for _, tc in ipairs(targets) do
            if not USABLE_CATEGORY_SET[tc] then
                util.fail('INVALID_ARG', ('Category "%s" does not have usable/unusable flags (use weapons|armor)'):format(tc))
            end
            if params.usable ~= nil then st[tc].usable = req_bool(params, 'usable') end
            if params.unusable ~= nil then st[tc].unusable = req_bool(params, 'unusable') end
        end
    end

    -- Dyed / undyed (armor, cloth, leather, finished_goods)
    if params.dyed ~= nil or params.undyed ~= nil then
        local targets = cat_target and {cat_target} or DYED_CATEGORIES
        for _, tc in ipairs(targets) do
            if not DYED_CATEGORY_SET[tc] then
                util.fail('INVALID_ARG', ('Category "%s" does not have dyed/undyed flags (use armor|cloth|leather|finished_goods)'):format(tc))
            end
            if params.dyed ~= nil then st[tc].dyed = req_bool(params, 'dyed') end
            if params.undyed ~= nil then st[tc].undyed = req_bool(params, 'undyed') end
        end
    end

    -- Quality filters (furniture, finished_goods, weapons, armor, ammo)
    if params.quality_core ~= nil or params.quality_total ~= nil then
        local targets = {}
        if cat_target then
            if not QUALITY_CATEGORY_SET[cat_target] then
                util.fail('INVALID_ARG', ('Category "%s" does not have quality filters (use furniture|finished_goods|weapons|armor|ammo)'):format(cat_target))
            end
            targets = {cat_target}
        else
            for _, qc in ipairs(QUALITY_CATEGORIES) do
                if st.flags[qc] then table.insert(targets, qc) end
            end
            if #targets == 0 then
                util.fail('INVALID_ARG', 'No quality-bearing category is enabled on this stockpile; pass "category" explicitly')
            end
        end
        for _, tc in ipairs(targets) do
            if params.quality_core ~= nil then
                write_quality_array(st[tc].quality_core, params.quality_core, 'quality_core')
            end
            if params.quality_total ~= nil then
                write_quality_array(st[tc].quality_total, params.quality_total, 'quality_total')
            end
        end
    end

    dfhack.job.checkBuildingsNow()
    return snapshot_stockpile_filter(sp)
end

--------------------------------------------------------------------------------
-- 5. Kitchen Cook/Brew Configuration
--------------------------------------------------------------------------------

local KITCHEN_ITEM_TYPES = {
    [df.item_type.PLANT] = true,
    [df.item_type.PLANT_GROWTH] = true,
    [df.item_type.SEEDS] = true,
    [df.item_type.DRINK] = true,
    [df.item_type.MEAT] = true,
    [df.item_type.FISH] = true,
    [df.item_type.FISH_RAW] = true,
    [df.item_type.EGG] = true,
    [df.item_type.CHEESE] = true,
    [df.item_type.GLOB] = true,
    [df.item_type.LIQUID_MISC] = true,
    [df.item_type.POWDER_MISC] = true,
}

local VALID_BAN_COOKING_CATEGORIES = utils.invert({
    'booze', 'honey', 'tallow', 'milk', 'oil', 'seeds', 'brew', 'mill', 'thread', 'fruit', 'all',
})

local function kitchen_exclusion_map()
    local k = df.global.plotinfo.kitchen
    local map = {}
    for i = 0, #k.item_types - 1 do
        local key = ('%d:%d:%d:%d'):format(k.item_types[i], k.item_subtypes[i], k.mat_types[i], k.mat_indices[i])
        local rec = map[key] or {cook_excluded = false, brew_excluded = false}
        if k.exc_types[i].Cook then rec.cook_excluded = true end
        if k.exc_types[i].Brew then rec.brew_excluded = true end
        map[key] = rec
    end
    return map
end

local function resolve_kitchen_material(item_type, mat_str)
    local mi = dfhack.matinfo.find(mat_str)
    if mi then return mi.type, mi.index, mi:toString() end
    local up = mat_str:upper()
    -- Smart shorthand resolution for PLANT / SEEDS / DRINK / GLOB / MEAT / CHEESE / LIQUID_MISC
    local plant_suffix = nil
    if item_type == df.item_type.PLANT then plant_suffix = 'STRUCTURAL'
    elseif item_type == df.item_type.SEEDS then plant_suffix = 'SEED'
    elseif item_type == df.item_type.DRINK then plant_suffix = 'DRINK'
    elseif item_type == df.item_type.POWDER_MISC then plant_suffix = 'MILL'
    end
    if plant_suffix then
        mi = dfhack.matinfo.find('PLANT_MAT:' .. up .. ':' .. plant_suffix)
        if mi then return mi.type, mi.index, mi:toString() end
    end
    if item_type == df.item_type.GLOB then
        for _, suf in ipairs({'TALLOW', 'FAT'}) do
            mi = dfhack.matinfo.find('CREATURE_MAT:' .. up .. ':' .. suf)
            if mi then return mi.type, mi.index, mi:toString() end
        end
    elseif item_type == df.item_type.MEAT then
        mi = dfhack.matinfo.find('CREATURE_MAT:' .. up .. ':MUSCLE')
        if mi then return mi.type, mi.index, mi:toString() end
    elseif item_type == df.item_type.LIQUID_MISC then
        for _, suf in ipairs({'MILK', 'HONEY'}) do
            mi = dfhack.matinfo.find('CREATURE_MAT:' .. up .. ':' .. suf)
            if mi then return mi.type, mi.index, mi:toString() end
        end
    elseif item_type == df.item_type.CHEESE then
        mi = dfhack.matinfo.find('CREATURE_MAT:' .. up .. ':CHEESE')
        if mi then return mi.type, mi.index, mi:toString() end
    end
    util.fail('NOT_FOUND', ('Could not resolve kitchen material "%s" for item_type %s (pass explicit DF mat token like PLANT_MAT:MUSHROOM_HELMET_PLUMP:STRUCTURAL or mat_type/mat_index)'):format(
        mat_str, df.item_type[item_type] or tostring(item_type)))
end

function kitchen_config(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local in_stock_only = opt_bool(params, 'in_stock_only', true)
        local type_filter = nil
        if params.item_type ~= nil then
            local it = df.item_type[tostring(params.item_type):upper()]
            if it == nil then util.fail('INVALID_ARG', ('Unknown item_type "%s"'):format(tostring(params.item_type))) end
            type_filter = it
        end
        local mat_needle = params.material and tostring(params.material):lower() or nil
        local exc_map = kitchen_exclusion_map()

        if in_stock_only then
            local agg = {}
            for _, item in ipairs(df.global.world.items.other.IN_PLAY) do
                if item_visible(item) then
                    local f = item.flags
                    local itype = item:getType()
                    if KITCHEN_ITEM_TYPES[itype] and not (f.rotten or f.dump or f.forbid or f.trader or f.construction) then
                        if not type_filter or itype == type_filter then
                            local isub = item:getSubtype()
                            local mt = item:getMaterial()
                            local mi = item:getMaterialIndex()
                            local key = ('%d:%d:%d:%d'):format(itype, isub, mt, mi)
                            local rec = agg[key]
                            if not rec then
                                local minfo = dfhack.matinfo.decode(mt, mi)
                                local mstr = minfo and minfo:toString() or (tostring(mt) .. ':' .. tostring(mi))
                                local token = minfo and minfo:getToken() or nil
                                local exc = exc_map[key]
                                    or exc_map[('%d:-1:%d:%d'):format(itype, mt, mi)]
                                    or {cook_excluded = false, brew_excluded = false}
                                rec = {
                                    item_type = df.item_type[itype] or tostring(itype),
                                    item_subtype = isub,
                                    mat_type = mt,
                                    mat_index = mi,
                                    material = util.utf8(mstr),
                                    material_token = token,
                                    count = 0,
                                    cook_allowed = not exc.cook_excluded,
                                    brew_allowed = not exc.brew_excluded,
                                }
                                agg[key] = rec
                            end
                            rec.count = rec.count + item:getStackSize()
                        end
                    end
                end
            end
            local rows = {}
            for _, rec in pairs(agg) do
                if not mat_needle
                   or rec.material:lower():find(mat_needle, 1, true)
                   or (rec.material_token and rec.material_token:lower():find(mat_needle, 1, true)) then
                    table.insert(rows, rec)
                end
            end
            table.sort(rows, function(a, b)
                if a.item_type ~= b.item_type then return a.item_type < b.item_type end
                if a.count ~= b.count then return a.count > b.count end
                return a.material < b.material
            end)
            return {
                mode = 'in_stock',
                total_exclusions_raw = #df.global.plotinfo.kitchen.item_types,
                count = #rows,
                items = util.arr(rows),
            }
        else
            local k = df.global.plotinfo.kitchen
            local limit = util.opt_int(params, 'limit', 200)
            local rows = {}
            local total_matched = 0
            for i = 0, #k.item_types - 1 do
                local it = k.item_types[i]
                local sub = k.item_subtypes[i]
                local mt = k.mat_types[i]
                local mi = k.mat_indices[i]
                local exc = k.exc_types[i]
                if (not type_filter or it == type_filter) then
                    local minfo = dfhack.matinfo.decode(mt, mi)
                    local mstr = minfo and minfo:toString() or (tostring(mt) .. ':' .. tostring(mi))
                    local token = minfo and minfo:getToken() or nil
                    if not mat_needle
                       or mstr:lower():find(mat_needle, 1, true)
                       or (token and token:lower():find(mat_needle, 1, true)) then
                        total_matched = total_matched + 1
                        if #rows < limit then
                            table.insert(rows, {
                                item_type = df.item_type[it] or tostring(it),
                                item_subtype = sub,
                                mat_type = mt,
                                mat_index = mi,
                                material = util.utf8(mstr),
                                material_token = token,
                                cook_allowed = not exc.Cook,
                                brew_allowed = not exc.Brew,
                            })
                        end
                    end
                end
            end
            return {
                mode = 'exclusions',
                total_exclusions_raw = #k.item_types,
                total_matched = total_matched,
                truncated = (total_matched > #rows),
                items = util.arr(rows),
            }
        end
    elseif action == 'set' then
        local it_str = util.req_str(params, 'item_type'):upper()
        local itype = df.item_type[it_str]
        if itype == nil or itype == df.item_type.NONE then
            util.fail('INVALID_ARG', ('Unknown item_type "%s"'):format(it_str))
        end
        local isub = util.opt_int(params, 'item_subtype', -1)
        local mt, mi, mstr
        if params.mat_type ~= nil and params.mat_index ~= nil then
            mt = util.req_int(params, 'mat_type')
            mi = util.req_int(params, 'mat_index')
            local info = dfhack.matinfo.decode(mt, mi)
            if not info then
                util.fail('NOT_FOUND', ('Invalid material pair (%d, %d)'):format(mt, mi))
            end
            mstr = info:toString()
        else
            mt, mi, mstr = resolve_kitchen_material(itype, util.req_str(params, 'material'))
        end

        if params.cook == nil and params.brew == nil then
            util.fail('INVALID_ARG', 'kitchen_config set requires at least one of boolean "cook" or "brew"')
        end
        if params.cook ~= nil then
            local allow_cook = req_bool(params, 'cook')
            if allow_cook then
                dfhack.kitchen.removeExclusion({Cook = true}, itype, isub, mt, mi)
            else
                dfhack.kitchen.addExclusion({Cook = true}, itype, isub, mt, mi)
            end
        end
        if params.brew ~= nil then
            local allow_brew = req_bool(params, 'brew')
            if allow_brew then
                dfhack.kitchen.removeExclusion({Brew = true}, itype, isub, mt, mi)
            else
                dfhack.kitchen.addExclusion({Brew = true}, itype, isub, mt, mi)
            end
        end

        local cook_idx = dfhack.kitchen.findExclusion({Cook = true}, itype, isub, mt, mi)
        local brew_idx = dfhack.kitchen.findExclusion({Brew = true}, itype, isub, mt, mi)
        return {
            action = 'set',
            item_type = it_str,
            item_subtype = isub,
            mat_type = mt,
            mat_index = mi,
            material = util.utf8(mstr),
            cook_allowed = (cook_idx == nil or cook_idx < 0),
            brew_allowed = (brew_idx == nil or brew_idx < 0),
        }
    elseif action == 'preset' then
        local cats = normalize_str_list(params.categories or params.category, 'categories')
        if #cats == 0 then
            util.fail('INVALID_ARG', 'kitchen_config preset requires non-empty "categories"')
        end
        local cmd = {'ban-cooking'}
        if params.unban == true then table.insert(cmd, '--unban') end
        for _, c in ipairs(cats) do
            local cl = c:lower()
            if not VALID_BAN_COOKING_CATEGORIES[cl] then
                util.fail('INVALID_ARG', ('Unknown ban-cooking category "%s" (valid: booze, tallow, seeds, honey, milk, oil, brew, mill, thread, fruit, all)'):format(c))
            end
            table.insert(cmd, cl)
        end
        local out, st = dfhack.run_command_silent(cmd)
        if st ~= CR_OK then
            util.fail('LUA_ERROR', ('ban-cooking failed: %s'):format(util.utf8(out or '')))
        end
        return {
            action = 'preset',
            unban = (params.unban == true),
            categories = util.arr(cats),
            output = util.utf8(out or ''),
            total_exclusions_raw = #df.global.plotinfo.kitchen.item_types,
        }
    else
        util.fail('INVALID_ARG', 'kitchen_config action must be list|set|preset')
    end
end

--------------------------------------------------------------------------------
-- 6. Stone / Economic Stone Masonry Restrictions
--------------------------------------------------------------------------------

local function classify_stone(raw, idx)
    local cats = {}
    local is_econ = false
    if raw.flags.METAL_ORE then
        table.insert(cats, 'ore')
        is_econ = true
    end
    for _, rc in ipairs(raw.material.reaction_class) do
        if rc.value == 'FLUX' then
            table.insert(cats, 'flux')
            is_econ = true
        elseif rc.value == 'GYPSUM' then
            table.insert(cats, 'gypsum')
            is_econ = true
        end
    end
    if raw.id == 'COAL_BITUMINOUS' or raw.id == 'LIGNITE' then
        table.insert(cats, 'coal')
        is_econ = true
    end
    for _, rp in ipairs(raw.material.reaction_product.id) do
        if rp.value == 'FIRED_MAT' then
            table.insert(cats, 'kaolinite')
            is_econ = true
            break
        end
    end
    if raw.id == 'OBSIDIAN' then
        table.insert(cats, 'obsidian')
        is_econ = true
    end
    if raw.flags.DEEP_SPECIAL or raw.id == 'RAW_ADAMANTINE' then
        table.insert(cats, 'adamantine')
        is_econ = true
    end
    local econ_vec = df.global.plotinfo.economic_stone
    if idx < #econ_vec and econ_vec[idx] ~= 0 then
        is_econ = true
    end
    return is_econ, cats
end

local function visible_boulder_counts()
    local counts = {}
    for _, it in ipairs(df.global.world.items.other.BOULDER) do
        local f = it.flags
        if not (f.in_building or f.construction or f.forbid or f.dump or f.trader) and item_visible(it) then
            counts[it.mat_index] = (counts[it.mat_index] or 0) + it:getStackSize()
        end
    end
    return counts
end

local VALID_STONE_CATEGORIES = utils.invert({
    'ore', 'flux', 'coal', 'gypsum', 'kaolinite', 'obsidian', 'adamantine', 'all_economic',
})

function stone_config(params)
    params = params or {}
    local action = (params.action or 'list'):lower()
    local econ_vec = df.global.plotinfo.economic_stone
    local inorgs = df.global.world.raws.inorganics.all

    if action == 'list' then
        local all_stones = (params.all_stones == true)
        local in_stock_only = (params.in_stock_only == true)
        local cat_filter = params.category and tostring(params.category):lower() or nil
        if cat_filter and not VALID_STONE_CATEGORIES[cat_filter] then
            util.fail('INVALID_ARG', ('Unknown stone category "%s"'):format(cat_filter))
        end
        local bcounts = visible_boulder_counts()
        local rows = {}
        local limit_idx = math.min(#inorgs, #econ_vec) - 1
        for i = 0, limit_idx do
            local raw = inorgs[i]
            if raw and raw.material and raw.material.flags.IS_STONE then
                local is_econ, cats = classify_stone(raw, i)
                local bcnt = bcounts[i] or 0
                local cat_ok = true
                if cat_filter and cat_filter ~= 'all_economic' then
                    cat_ok = false
                    for _, c in ipairs(cats) do
                        if c == cat_filter then cat_ok = true break end
                    end
                elseif cat_filter == 'all_economic' then
                    cat_ok = is_econ
                end
                if (all_stones or is_econ) and (not in_stock_only or bcnt > 0) and cat_ok then
                    local restricted = (econ_vec[i] ~= 0)
                    table.insert(rows, {
                        index = i,
                        id = raw.id,
                        name = util.utf8(raw.material.state_name.Solid),
                        categories = util.arr(cats),
                        boulder_count = bcnt,
                        allowed_for_masonry = not restricted,
                        restricted_for_masonry = restricted,
                    })
                end
            end
        end
        table.sort(rows, function(a, b)
            if a.boulder_count ~= b.boulder_count then return a.boulder_count > b.boulder_count end
            return a.id < b.id
        end)
        return {count = #rows, stones = util.arr(rows)}
    elseif action == 'set' then
        local allow
        if params.allow ~= nil then
            allow = req_bool(params, 'allow')
        elseif params.restrict ~= nil then
            allow = not req_bool(params, 'restrict')
        elseif params.forbid ~= nil then
            allow = not req_bool(params, 'forbid')
        else
            util.fail('INVALID_ARG', 'stone_config set requires boolean "allow" (or "restrict"/"forbid")')
        end

        local target_val = allow and 0 or 1
        local limit_idx = math.min(#inorgs, #econ_vec) - 1
        local target_indices = {}

        if params.category ~= nil then
            local cat = tostring(params.category):lower()
            if not VALID_STONE_CATEGORIES[cat] then
                util.fail('INVALID_ARG', ('Unknown stone category "%s" (valid: ore, flux, coal, gypsum, kaolinite, obsidian, adamantine, all_economic)'):format(cat))
            end
            for i = 0, limit_idx do
                local raw = inorgs[i]
                if raw and raw.material and raw.material.flags.IS_STONE then
                    local is_econ, cats = classify_stone(raw, i)
                    local match = (cat == 'all_economic' and is_econ)
                    if not match then
                        for _, c in ipairs(cats) do
                            if c == cat then match = true break end
                        end
                    end
                    if match then
                        target_indices[i] = raw
                    end
                end
            end
        else
            local names = normalize_str_list(params.stones or params.stone, 'stones')
            if #names == 0 then
                util.fail('INVALID_ARG', 'stone_config set requires "stone", "stones", or "category"')
            end
            local by_key = {}
            for i = 0, limit_idx do
                local raw = inorgs[i]
                if raw and raw.material and raw.material.flags.IS_STONE then
                    by_key[raw.id:upper()] = {idx = i, raw = raw}
                    by_key[raw.material.state_name.Solid:upper()] = {idx = i, raw = raw}
                end
            end
            for _, nm in ipairs(names) do
                local hit = by_key[nm:upper()]
                if not hit then
                    util.fail('NOT_FOUND', ('Unknown stone "%s" (use inorganic ID like LIMESTONE, HEMATITE, COAL_BITUMINOUS)'):format(nm))
                end
                target_indices[hit.idx] = hit.raw
            end
        end

        local updated = {}
        for idx, raw in pairs(target_indices) do
            local prev_restricted = (econ_vec[idx] ~= 0)
            econ_vec[idx] = target_val
            table.insert(updated, {
                index = idx,
                id = raw.id,
                name = util.utf8(raw.material.state_name.Solid),
                was_allowed_for_masonry = not prev_restricted,
                allowed_for_masonry = allow,
                restricted_for_masonry = not allow,
            })
        end
        table.sort(updated, function(a, b) return a.id < b.id end)
        return {
            action = 'set',
            allowed_for_masonry = allow,
            updated_count = #updated,
            updated = util.arr(updated),
        }
    else
        util.fail('INVALID_ARG', 'stone_config action must be list|set')
    end
end

--------------------------------------------------------------------------------
-- 7. Fair-Play Item Search, Designations (Forbid/Dump/Melt) & Cage Stripping
--------------------------------------------------------------------------------

local function serialize_item(it)
    local itype = it:getType()
    local isub = it:getSubtype()
    local subdef = dfhack.items.getSubtypeDef(itype, isub)
    local mi = dfhack.matinfo.decode(it)
    local q = it:getQuality()
    local ix, iy, iz = dfhack.items.getPosition(it)
    local holder = dfhack.items.getHolderUnit(it)
    local cid = item_cage_id(it)
    local f = it.flags
    return {
        id = it.id,
        type = df.item_type[itype] or tostring(itype),
        subtype = subdef and subdef.id or nil,
        desc = util.utf8(dfhack.items.getReadableDescription(it)),
        material = mi and util.utf8(mi:toString()) or nil,
        quality = q,
        quality_name = df.item_quality[q] or tostring(q),
        wear = it:getWear(),
        stack = it:getStackSize(),
        pos = ix and {x = ix, y = iy, z = iz} or nil,
        in_cage = (cid ~= nil),
        cage_id = cid,
        holder_unit_id = holder and holder.id or nil,
        can_melt = dfhack.items.canMelt(it),
        flags = {
            forbid = f.forbid,
            dump = f.dump,
            melt = f.melt,
            artifact = f.artifact,
            owned = f.owned,
            trader = f.trader,
            in_building = f.in_building,
            in_inventory = f.in_inventory,
            in_job = f.in_job,
            rotten = f.rotten,
        },
    }
end

local function parse_item_filters(params)
    local flt = {}
    if params.item_type ~= nil then
        local names = normalize_str_list(params.item_type, 'item_type')
        flt.types = {}
        for _, nm in ipairs(names) do
            local tid = df.item_type[nm:upper()]
            if tid == nil or tid == df.item_type.NONE then
                util.fail('INVALID_ARG', ('Unknown item_type "%s"'):format(nm))
            end
            flt.types[tid] = true
        end
    end
    if params.subtype ~= nil then flt.subtype = util.req_str(params, 'subtype'):lower() end
    if params.material ~= nil then flt.material = util.req_str(params, 'material'):lower() end
    if params.min_quality ~= nil then flt.min_q = resolve_quality(params.min_quality, 'min_quality') end
    if params.max_quality ~= nil then flt.max_q = resolve_quality(params.max_quality, 'max_quality') end
    if params.in_cage ~= nil then flt.in_cage = req_bool(params, 'in_cage') end
    if params.artifact ~= nil then flt.artifact = req_bool(params, 'artifact') end
    if params.forbid ~= nil then flt.forbid = req_bool(params, 'forbid') end
    if params.dump ~= nil then flt.dump = req_bool(params, 'dump') end
    if params.melt ~= nil then flt.melt = req_bool(params, 'melt') end
    if params.owned ~= nil then flt.owned = req_bool(params, 'owned') end
    if params.trader ~= nil then flt.trader = req_bool(params, 'trader') end
    if params.can_melt ~= nil then flt.can_melt = req_bool(params, 'can_melt') end
    if params.on_ground ~= nil then flt.on_ground = req_bool(params, 'on_ground') end
    if params.x1 ~= nil then
        local x1, y1, z1, x2, y2, z2 = util.req_box(params)
        flt.box = {x1 = x1, y1 = y1, z1 = z1, x2 = x2, y2 = y2, z2 = z2}
    end
    return flt
end

local function matches_item_filters(it, flt)
    if not item_visible(it) then return false end
    local itype = it:getType()
    if flt.types and not flt.types[itype] then return false end
    local f = it.flags
    if flt.artifact ~= nil and f.artifact ~= flt.artifact then return false end
    if flt.forbid ~= nil and f.forbid ~= flt.forbid then return false end
    if flt.dump ~= nil and f.dump ~= flt.dump then return false end
    if flt.melt ~= nil and f.melt ~= flt.melt then return false end
    if flt.owned ~= nil and f.owned ~= flt.owned then return false end
    if flt.trader ~= nil and f.trader ~= flt.trader then return false end
    if flt.on_ground ~= nil and f.on_ground ~= flt.on_ground then return false end
    if flt.min_q ~= nil or flt.max_q ~= nil then
        local q = it:getQuality()
        if flt.min_q ~= nil and q < flt.min_q then return false end
        if flt.max_q ~= nil and q > flt.max_q then return false end
    end
    if flt.box then
        local ix, iy, iz = dfhack.items.getPosition(it)
        if not ix or ix < flt.box.x1 or ix > flt.box.x2
           or iy < flt.box.y1 or iy > flt.box.y2
           or iz < flt.box.z1 or iz > flt.box.z2 then
            return false
        end
    end
    if flt.in_cage ~= nil then
        local inc = (item_cage_id(it) ~= nil)
        if inc ~= flt.in_cage then return false end
    end
    if flt.can_melt ~= nil and dfhack.items.canMelt(it) ~= flt.can_melt then return false end
    if flt.subtype then
        local subdef = dfhack.items.getSubtypeDef(itype, it:getSubtype())
        local sid = subdef and subdef.id:lower() or ''
        local sname = subdef and subdef.name:lower() or ''
        if not sid:find(flt.subtype, 1, true) and not sname:find(flt.subtype, 1, true) then
            return false
        end
    end
    if flt.material then
        local mi = dfhack.matinfo.decode(it)
        local mstr = mi and mi:toString():lower() or ''
        local desc = dfhack.items.getReadableDescription(it):lower()
        if not mstr:find(flt.material, 1, true) and not desc:find(flt.material, 1, true) then
            return false
        end
    end
    return true
end

local function resolve_cage_item(id)
    local it = df.item.find(id)
    if it and (df.item_cagest:is_instance(it) or df.item_animaltrapst:is_instance(it)) then
        return it
    end
    local b = df.building.find(id)
    if b and (df.building_cagest:is_instance(b) or df.building_animaltrapst:is_instance(b)) then
        if #b.contained_items > 0 and b.contained_items[0].item then
            return b.contained_items[0].item
        end
        util.fail('BLOCKED', ('Built cage #%d has no contained cage item'):format(id))
    end
    util.fail('NOT_FOUND', ('Cage item or built cage #%d not found'):format(id))
end

local function do_strip_cage(params)
    local mode = (params.mode or 'all'):lower()
    if mode ~= 'all' and mode ~= 'worn' and mode ~= 'weapons' and mode ~= 'items' then
        util.fail('INVALID_ARG', 'strip_cage mode must be all|worn|weapons|items')
    end
    local include_vermin = (params.include_vermin == true)
    local include_pets = (params.include_pets == true)
    local include_citizens = (params.include_citizens == true)
    local dry_run = (params.dry_run == true)

    local cages = {}
    if params.all_hostile == true then
        for _, c in ipairs(df.global.world.items.other.ANY_CAGE_OR_TRAP) do
            if item_visible(c) then
                local has_hostile = false
                for _, ref in ipairs(c.general_refs) do
                    if df.general_ref_contains_unitst:is_instance(ref) then
                        local u = df.unit.find(ref.unit_id)
                        if u and not dfhack.units.isDead(u) and not dfhack.units.isCitizen(u)
                           and (dfhack.units.isDanger(u) or u.flags1.active_invader or u.flags1.invader_origin) then
                            has_hostile = true
                            break
                        end
                    end
                end
                if has_hostile then table.insert(cages, c) end
            end
        end
    elseif params.cage_id ~= nil or params.cage_ids ~= nil then
        local ids = normalize_id_list(params.cage_ids or params.cage_id, 'cage_id')
        for _, cid in ipairs(ids) do
            local c = resolve_cage_item(cid)
            if not item_visible(c) then
                util.fail('BLOCKED', ('Cage #%d is not visible (fog of war)'):format(cid))
            end
            table.insert(cages, c)
        end
    else
        util.fail('INVALID_ARG', 'strip_cage requires cage_id, cage_ids, or all_hostile=true')
    end

    local function excluded_vermin(it)
        if df.item_verminst:is_instance(it) then return not include_vermin end
        if df.item_petst:is_instance(it) then return not include_pets end
        return false
    end

    local stripped_cages = {}
    local total_marked = 0
    for _, cage in ipairs(cages) do
        local marked_items = {}
        local function mark_item(it, role)
            if not it or excluded_vermin(it) or it.flags.garbage_collect or it.flags.removed then return end
            local changed = (not it.flags.dump) or it.flags.forbid
            if not dry_run then
                it.flags.dump = true
                it.flags.forbid = false
            end
            if changed then total_marked = total_marked + 1 end
            table.insert(marked_items, {
                id = it.id,
                role = role,
                desc = util.utf8(dfhack.items.getReadableDescription(it)),
                changed = changed,
            })
        end

        local occupants = {}
        for _, ref in ipairs(cage.general_refs) do
            if df.general_ref_contains_itemst:is_instance(ref) and (mode == 'all' or mode == 'items') then
                mark_item(df.item.find(ref.item_id), 'LooseInCage')
            elseif df.general_ref_contains_unitst:is_instance(ref) then
                local u = df.unit.find(ref.unit_id)
                if u and (include_citizens or not dfhack.units.isCitizen(u)) then
                    table.insert(occupants, {id = u.id, name = util.visible_unit_name(u)})
                    for _, inv in ipairs(u.inventory) do
                        local match = (mode == 'all')
                            or (mode == 'worn' and inv.mode == df.inv_item_role_type.Worn)
                            or (mode == 'weapons' and inv.mode == df.inv_item_role_type.Weapon)
                        if match then
                            mark_item(inv.item, df.inv_item_role_type[inv.mode] or tostring(inv.mode))
                        end
                    end
                end
            end
        end
        table.insert(stripped_cages, {
            cage_id = cage.id,
            occupants = util.arr(occupants),
            items_count = #marked_items,
            items = util.arr(marked_items),
        })
    end

    if not dry_run and total_marked > 0 then
        dfhack.job.checkDesignationsNow()
    end
    return {
        action = 'strip_cage',
        mode = mode,
        dry_run = dry_run,
        cages_processed = #stripped_cages,
        items_marked = total_marked,
        cages = util.arr(stripped_cages),
    }
end

function item_action(params)
    params = params or {}
    local action = (params.action or 'search'):lower()
    if action == 'claim' then action = 'unforbid' end

    if action == 'strip_cage' then
        return do_strip_cage(params)
    end

    if action == 'search' then
        local flt = parse_item_filters(params)
        local limit = util.opt_int(params, 'limit', 100)
        if limit < 1 then util.fail('INVALID_ARG', 'limit must be >= 1') end
        local rows = {}
        local total_matched = 0
        for _, it in ipairs(df.global.world.items.other.IN_PLAY) do
            if matches_item_filters(it, flt) then
                total_matched = total_matched + 1
                if #rows < limit then
                    table.insert(rows, serialize_item(it))
                end
            end
        end
        return {
            action = 'search',
            total_matched = total_matched,
            returned = #rows,
            truncated = (total_matched > #rows),
            items = util.arr(rows),
        }
    end

    if action ~= 'forbid' and action ~= 'unforbid' and action ~= 'dump'
       and action ~= 'undump' and action ~= 'melt' and action ~= 'unmelt' then
        util.fail('INVALID_ARG', 'item_action action must be search|forbid|unforbid|claim|dump|undump|melt|unmelt|strip_cage')
    end

    local targets = {}
    local from_box = false
    if params.item_ids ~= nil or params.item_id ~= nil then
        local ids = normalize_id_list(params.item_ids or params.item_id, 'item_ids')
        if #ids == 0 then util.fail('INVALID_ARG', 'item_ids must be non-empty') end
        for _, iid in ipairs(ids) do
            local it = df.item.find(iid)
            if not it then
                util.fail('NOT_FOUND', ('Item #%d not found'):format(iid))
            end
            if not item_visible(it) then
                util.fail('BLOCKED', ('Item #%d is not visible (fog of war)'):format(iid))
            end
            table.insert(targets, it)
        end
    elseif params.x1 ~= nil then
        from_box = true
        local flt = parse_item_filters(params)
        for _, it in ipairs(df.global.world.items.other.IN_PLAY) do
            if matches_item_filters(it, flt) then
                table.insert(targets, it)
            end
        end
    else
        util.fail('INVALID_ARG', ('item_action "%s" requires item_ids (or item_id) or 3D box (x1,y1,z1[,x2,y2,z2])'):format(action))
    end

    local exclude_artifacts = opt_bool(params, 'exclude_artifacts', (action == 'melt' or action == 'dump'))
    local exclude_masterworks = opt_bool(params, 'exclude_masterworks', (action == 'melt'))
    local exclude_owned = opt_bool(params, 'exclude_owned', (from_box and (action == 'melt' or action == 'dump')))
    local exclude_buildings = opt_bool(params, 'exclude_buildings', from_box)

    local changed, skipped = {}, {}
    for _, it in ipairs(targets) do
        local f = it.flags
        local skip_reason = nil
        if exclude_buildings and (f.in_building or f.construction) then
            skip_reason = 'in_building_or_construction'
        elseif exclude_artifacts and f.artifact then
            skip_reason = 'artifact_protected'
        elseif exclude_owned and f.owned then
            skip_reason = 'owned_by_dwarf'
        elseif exclude_masterworks and it:getQuality() >= df.item_quality.Masterful then
            skip_reason = 'masterwork_protected'
        elseif f.trader and (action == 'melt' or action == 'dump') then
            skip_reason = 'merchant_property'
        end

        if not skip_reason then
            if action == 'forbid' then
                f.forbid = true
            elseif action == 'unforbid' then
                f.forbid = false
            elseif action == 'dump' then
                f.dump = true
            elseif action == 'undump' then
                f.dump = false
            elseif action == 'melt' then
                if not dfhack.items.canMelt(it) then
                    skip_reason = 'not_meltable'
                elseif not dfhack.items.markForMelting(it) then
                    skip_reason = 'mark_for_melting_rejected'
                end
            elseif action == 'unmelt' then
                dfhack.items.cancelMelting(it)
            end
        end

        if skip_reason then
            table.insert(skipped, {id = it.id, desc = util.utf8(dfhack.items.getReadableDescription(it)), reason = skip_reason})
        else
            table.insert(changed, {id = it.id, desc = util.utf8(dfhack.items.getReadableDescription(it))})
        end
    end

    if #changed > 0 then
        dfhack.job.checkDesignationsNow()
    end
    return {
        action = action,
        changed_count = #changed,
        skipped_count = #skipped,
        changed = util.arr(changed),
        skipped = util.arr(skipped),
    }
end

--------------------------------------------------------------------------------
-- 8. Native Livestock Actions (Butcher / Geld / Adopt)
--------------------------------------------------------------------------------

local function is_fort_livestock(u)
    return u ~= nil
        and not dfhack.units.isDead(u)
        and not dfhack.units.isCitizen(u)
        and dfhack.units.isAnimal(u)
        and dfhack.units.isFortControlled(u)
        and u.flags1.tame
        and not u.flags1.merchant
        and not u.flags1.diplomat
end

local function has_geldable_part(u)
    if u.sex ~= df.pronoun_type.he then return false end
    for _, part in ipairs(u.body.body_plan.body_parts) do
        if part.flags.GELDABLE then return true end
    end
    return false
end

local function serialize_livestock(u)
    local cr = df.creature_raw.find(u.race)
    local pet_owner = u.relationship_ids[df.unit_relationship_type.PetOwner]
    local sex_str = (u.sex == df.pronoun_type.he) and 'M' or ((u.sex == df.pronoun_type.she) and 'F' or 'N')
    return {
        id = u.id,
        race = cr and cr.creature_id or tostring(u.race),
        name = util.visible_unit_name(u),
        sex = sex_str,
        adult = dfhack.units.isAdult(u),
        caged = u.flags1.caged,
        is_pet = (pet_owner ~= nil and pet_owner >= 0),
        pet_owner_id = (pet_owner ~= nil and pet_owner >= 0) and pet_owner or nil,
        slaughter = u.flags2.slaughter,
        gelded = u.flags3.gelded,
        marked_for_gelding = u.flags3.marked_for_gelding,
        geldable = (not u.flags3.gelded) and has_geldable_part(u),
        available_for_adoption = u.flags3.available_for_adoption,
        milkable = dfhack.units.isMilkable(u),
        egg_layer = dfhack.units.isEggLayer(u),
        grazer = dfhack.units.isGrazer(u),
    }
end

function animal_action(params)
    params = params or {}
    local action = (params.action or 'list'):lower()
    if action == 'slaughter' then action = 'butcher' end

    if action == 'list' then
        local race_f = params.race and tostring(params.race):upper() or nil
        local sex_f = params.sex and tostring(params.sex):upper() or nil
        if sex_f and sex_f ~= 'M' and sex_f ~= 'F' then
            util.fail('INVALID_ARG', 'sex filter must be "M" or "F"')
        end
        local f_caged = opt_bool(params, 'caged', nil)
        local f_slaughter = opt_bool(params, 'slaughter', nil)
        local f_mark_geld = opt_bool(params, 'marked_for_gelding', nil)
        local f_gelded = opt_bool(params, 'gelded', nil)
        local f_adopt = opt_bool(params, 'available_for_adoption', nil)
        local f_pet = opt_bool(params, 'is_pet', nil)
        local rows = {}
        for _, u in ipairs(df.global.world.units.active) do
            if is_fort_livestock(u) and util.unit_visible(u) then
                local rec = serialize_livestock(u)
                local ok = true
                if race_f and rec.race:upper() ~= race_f then ok = false end
                if sex_f and rec.sex ~= sex_f then ok = false end
                if f_caged ~= nil and rec.caged ~= f_caged then ok = false end
                if f_slaughter ~= nil and rec.slaughter ~= f_slaughter then ok = false end
                if f_mark_geld ~= nil and rec.marked_for_gelding ~= f_mark_geld then ok = false end
                if f_gelded ~= nil and rec.gelded ~= f_gelded then ok = false end
                if f_adopt ~= nil and rec.available_for_adoption ~= f_adopt then ok = false end
                if f_pet ~= nil and rec.is_pet ~= f_pet then ok = false end
                if ok then table.insert(rows, rec) end
            end
        end
        table.sort(rows, function(a, b)
            if a.race ~= b.race then return a.race < b.race end
            return a.id < b.id
        end)
        return {count = #rows, animals = util.arr(rows)}
    end

    if action ~= 'butcher' and action ~= 'geld' and action ~= 'adopt' then
        util.fail('INVALID_ARG', 'animal_action action must be list|butcher|slaughter|geld|adopt')
    end

    local ids = normalize_id_list(params.unit_ids or params.unit_id, 'unit_id')
    if #ids == 0 then
        util.fail('INVALID_ARG', 'animal_action requires unit_id or non-empty unit_ids')
    end
    local val = opt_bool(params, 'value', true)

    -- Validate all targets before mutating (Fail-Fast)
    local units = {}
    for _, uid in ipairs(ids) do
        local u = util.resolve_unit(uid)
        if not is_fort_livestock(u) then
            util.fail('BLOCKED', ('Unit #%d (%s) is not a living tame fortress animal'):format(uid, util.visible_unit_name(u)))
        end
        local pet_owner = u.relationship_ids[df.unit_relationship_type.PetOwner]
        local is_pet = (pet_owner ~= nil and pet_owner >= 0)
        if action == 'butcher' and val and is_pet then
            util.fail('BLOCKED', ('Animal #%d (%s) is an adopted pet and cannot be marked for slaughter in vanilla DF'):format(uid, util.visible_unit_name(u)))
        elseif action == 'geld' then
            if u.sex ~= df.pronoun_type.he then
                util.fail('BLOCKED', ('Animal #%d (%s) is not male and cannot be gelded'):format(uid, util.visible_unit_name(u)))
            end
            if not has_geldable_part(u) then
                util.fail('BLOCKED', ('Animal #%d (%s) has no geldable body part'):format(uid, util.visible_unit_name(u)))
            end
            if val and u.flags3.gelded then
                util.fail('BLOCKED', ('Animal #%d (%s) is already gelded'):format(uid, util.visible_unit_name(u)))
            end
        elseif action == 'adopt' and is_pet then
            util.fail('BLOCKED', ('Animal #%d (%s) is already adopted by unit #%d'):format(uid, util.visible_unit_name(u), pet_owner))
        end
        table.insert(units, u)
    end

    local updated = {}
    for _, u in ipairs(units) do
        if action == 'butcher' then
            u.flags2.slaughter = val
        elseif action == 'geld' then
            u.flags3.marked_for_gelding = val
        elseif action == 'adopt' then
            u.flags3.available_for_adoption = val
        end
        table.insert(updated, serialize_livestock(u))
    end
    return {
        action = action,
        value = val,
        updated_count = #updated,
        animals = util.arr(updated),
    }
end

--------------------------------------------------------------------------------
-- 9. Mechanical Power Networks & Native Machine Controls
--------------------------------------------------------------------------------

local POWER_BUILDING_VECTORS = {
    {'WATER_WHEEL', 'WaterWheel'},
    {'WINDMILL', 'Windmill'},
    {'SCREW_PUMP', 'ScrewPump'},
    {'GEAR_ASSEMBLY', 'GearAssembly'},
    {'AXLE_HORIZONTAL', 'AxleHorizontal'},
    {'AXLE_VERTICAL', 'AxleVertical'},
    {'ROLLERS', 'Rollers'},
    {'WORKSHOP_MILLSTONE', 'Millstone'},
}

local function describe_power_building(b, pi)
    pi.produced = 0
    pi.consumed = 0
    b:getPowerInfo(pi)
    local btype = df.building_type[b:getType()] or tostring(b:getType())
    local sub = nil
    if df.building_workshopst:is_instance(b) then
        sub = df.workshop_type[b:getSubtype()] or tostring(b:getSubtype())
    end
    local rec = {
        id = b.id,
        type = btype,
        subtype = sub,
        pos = {x = b.x1, y = b.y1, z = b.z},
        w = b.x2 - b.x1 + 1,
        h = b.y2 - b.y1 + 1,
        built = (b:getBuildStage() == b:getMaxBuildStage()),
        power_produced = pi.produced,
        power_consumed = pi.consumed,
        unpowered = b:isUnpowered(),
    }
    local mi = b:getMachineInfo()
    if mi then
        rec.machine_id = mi.machine_id
        rec.frozen = mi.flags.frozen
    end
    if df.building_water_wheelst:is_instance(b) then
        rec.gives_power = b.gives_power
        rec.is_vertical = b.is_vertical
    elseif df.building_windmillst:is_instance(b) then
        rec.orient_x = b.orient_x
        rec.orient_y = b.orient_y
    elseif df.building_gear_assemblyst:is_instance(b) then
        rec.disengaged = b.gear_flags.disengaged
    elseif df.building_screw_pumpst:is_instance(b) then
        rec.pump_manually = b.pump_manually
        rec.direction = df.screw_pump_direction[b.direction] or tostring(b.direction)
        rec.pump_energy = b.pump_energy
    elseif df.building_axle_horizontalst:is_instance(b) then
        rec.is_vertical = b.is_vertical
    elseif df.building_rollersst:is_instance(b) then
        rec.speed = b.speed
        rec.direction = df.screw_pump_direction[b.direction] or tostring(b.direction)
    end
    return rec
end

function power_status(params)
    local pi = df.power_info:new()
    return dfhack.with_finalize(
        function() pi:delete() end,
        function()
            local networks = {}
            local seen_bld_ids = {}
            local total_prod, total_need = 0, 0

            for _, m in ipairs(df.global.world.machines.all) do
                local comps = {}
                local by_type = {}
                for _, node in ipairs(m.components) do
                    local b = df.building.find(node.building_id)
                    if b then
                        seen_bld_ids[b.id] = true
                        local desc = describe_power_building(b, pi)
                        table.insert(comps, desc)
                        local key = desc.subtype or desc.type
                        by_type[key] = (by_type[key] or 0) + 1
                    end
                end
                total_prod = total_prod + m.cur_power
                total_need = total_need + m.min_power
                table.insert(networks, {
                    machine_id = m.id,
                    active = m.flags.active,
                    frozen = m.flags.frozen,
                    power_produced = m.cur_power,
                    power_needed = m.min_power,
                    power_surplus = m.cur_power - m.min_power,
                    powered = (m.cur_power >= m.min_power and m.cur_power > 0),
                    origin = {x = m.x, y = m.y, z = m.z},
                    component_count = #comps,
                    summary_by_type = by_type,
                    components = util.arr(comps),
                })
            end

            local standalone = {}
            local totals_by_type = {}
            for _, spec in ipairs(POWER_BUILDING_VECTORS) do
                local vec = df.global.world.buildings.other[spec[1]]
                totals_by_type[spec[2]] = #vec
                for _, b in ipairs(vec) do
                    if not seen_bld_ids[b.id] then
                        table.insert(standalone, describe_power_building(b, pi))
                    end
                end
            end

            return {
                network_count = #networks,
                total_power_produced = total_prod,
                total_power_needed = total_need,
                total_power_surplus = total_prod - total_need,
                buildings_by_type = totals_by_type,
                networks = util.arr(networks),
                standalone_power_buildings = util.arr(standalone),
            }
        end
    )
end

local ROLLER_SPEED_ALIASES = {
    lowest = 10000, low = 20000, medium = 30000, high = 40000, highest = 50000,
}
local VALID_ROLLER_SPEEDS = {
    [10000] = true, [20000] = true, [30000] = true, [40000] = true, [50000] = true,
}
local PUMP_DIRS = {
    north = df.screw_pump_direction.FromNorth, n = df.screw_pump_direction.FromNorth, fromnorth = df.screw_pump_direction.FromNorth,
    east = df.screw_pump_direction.FromEast, e = df.screw_pump_direction.FromEast, fromeast = df.screw_pump_direction.FromEast,
    south = df.screw_pump_direction.FromSouth, s = df.screw_pump_direction.FromSouth, fromsouth = df.screw_pump_direction.FromSouth,
    west = df.screw_pump_direction.FromWest, w = df.screw_pump_direction.FromWest, fromwest = df.screw_pump_direction.FromWest,
}

function machine_control(params)
    params = params or {}
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)

    if df.building_screw_pumpst:is_instance(b) then
        if params.pump_manually ~= nil then
            b.pump_manually = req_bool(params, 'pump_manually')
            dfhack.job.checkBuildingsNow()
        end
        return {
            building_id = b.id,
            kind = 'ScrewPump',
            pump_manually = b.pump_manually,
            direction = df.screw_pump_direction[b.direction] or tostring(b.direction),
            unpowered = b:isUnpowered(),
        }
    elseif df.building_rollersst:is_instance(b) then
        if params.speed ~= nil then
            local sp
            if type(params.speed) == 'string' then
                sp = ROLLER_SPEED_ALIASES[params.speed:lower()]
            elseif type(params.speed) == 'number' and VALID_ROLLER_SPEEDS[params.speed] then
                sp = params.speed
            end
            if not sp then
                util.fail('INVALID_ARG', 'Rollers speed must be 10000|20000|30000|40000|50000 or lowest|low|medium|high|highest')
            end
            b.speed = sp
        end
        if params.direction ~= nil then
            local d = PUMP_DIRS[tostring(params.direction):lower()]
            if d == nil then
                util.fail('INVALID_ARG', 'Rollers direction must be north|east|south|west')
            end
            b.direction = d
        end
        return {
            building_id = b.id,
            kind = 'Rollers',
            speed = b.speed,
            direction = df.screw_pump_direction[b.direction] or tostring(b.direction),
            unpowered = b:isUnpowered(),
        }
    elseif df.building_gear_assemblyst:is_instance(b) then
        util.fail('BLOCKED', 'In vanilla DF, Gear Assemblies can only be engaged/disengaged via a linked lever or pressure plate (use link_lever + pull_lever)')
    else
        util.fail('INVALID_ARG', ('Building #%d (%s) is not a ScrewPump or Rollers'):format(
            bid, df.building_type[b:getType()] or tostring(b:getType())))
    end
end

--------------------------------------------------------------------------------
-- 10. Work Order Inspection, Updating & Item/Order Conditions
--------------------------------------------------------------------------------

local function find_manager_order(oid)
    for i, o in ipairs(df.global.world.manager_orders.all) do
        if o.id == oid then return o, i end
    end
    util.fail('NOT_FOUND', ('Manager order #%d not found'):format(oid))
end

local function resolve_enum_ci(enum_tbl, val, key)
    if type(val) == 'number' and math.floor(val) == val and enum_tbl[val] ~= nil then
        return val
    elseif type(val) == 'string' then
        local low = val:lower()
        for i, nm in ipairs(enum_tbl) do
            if nm and nm:lower() == low then return i end
        end
    end
    util.fail('INVALID_ARG', ('Invalid value "%s" for "%s"'):format(tostring(val), tostring(key)))
end

local function collect_true_flags(out, bf)
    for k, v in pairs(bf) do
        if type(k) == 'string' and v then table.insert(out, k) end
    end
end

local function serialize_manager_order(o, order_name_map)
    local mat = (o.mat_type >= 0) and dfhack.matinfo.decode(o.mat_type, o.mat_index) or nil
    local iconds = {}
    for idx, c in ipairs(o.item_conditions) do
        local cmat = (c.mat_type >= 0) and dfhack.matinfo.decode(c.mat_type, c.mat_index) or nil
        local bear = (c.metal_ore >= 0) and df.inorganic_raw.find(c.metal_ore) or nil
        local fl = {}
        collect_true_flags(fl, c.flags1)
        collect_true_flags(fl, c.flags2)
        collect_true_flags(fl, c.flags3)
        local subdef = (c.item_type >= 0 and c.item_subtype >= 0) and dfhack.items.getSubtypeDef(c.item_type, c.item_subtype) or nil
        table.insert(iconds, {
            index = idx + 1,
            condition = df.logic_condition_type[c.compare_type] or tostring(c.compare_type),
            value = c.compare_val,
            item_type = (c.item_type >= 0) and (df.item_type[c.item_type] or tostring(c.item_type)) or nil,
            item_subtype = subdef and subdef.id or ((c.item_subtype >= 0) and c.item_subtype or nil),
            material = cmat and util.utf8(cmat:toString()) or nil,
            bearing = bear and bear.id or nil,
            reaction_class = (#c.reaction_class > 0) and c.reaction_class or nil,
            reaction_product = (#c.has_material_reaction_product > 0) and c.has_material_reaction_product or nil,
            tool = (c.has_tool_use >= 0) and (df.tool_uses[c.has_tool_use] or tostring(c.has_tool_use)) or nil,
            flags = util.arr(fl),
        })
    end
    local oconds = {}
    for idx, c in ipairs(o.order_conditions) do
        table.insert(oconds, {
            index = idx + 1,
            target_order_id = c.order_id,
            target_order_name = order_name_map and order_name_map[c.order_id] or nil,
            condition = df.workquota_order_condition_type[c.condition] or tostring(c.condition),
        })
    end
    return {
        order_id = o.id,
        name = util.utf8(dfhack.job.getManagerOrderName(o)),
        job_type = df.job_type[o.job_type] or tostring(o.job_type),
        reaction_name = (#o.reaction_name > 0) and o.reaction_name or nil,
        material = mat and util.utf8(mat:toString()) or nil,
        amount_left = o.amount_left,
        amount_total = o.amount_total,
        frequency = df.workquota_frequency_type[o.frequency] or tostring(o.frequency),
        workshop_id = (o.workshop_id >= 0) and o.workshop_id or nil,
        max_workshops = o.max_workshops,
        validated = o.status.validated,
        active = o.status.active,
        item_conditions = util.arr(iconds),
        order_conditions = util.arr(oconds),
    }
end

local function build_order_name_map()
    local m = {}
    for _, o in ipairs(df.global.world.manager_orders.all) do
        m[o.id] = util.utf8(dfhack.job.getManagerOrderName(o))
    end
    return m
end

local function build_item_condition(spec)
    local cmp = resolve_enum_ci(df.logic_condition_type, spec.condition, 'condition')
    if cmp == df.logic_condition_type.NONE then
        util.fail('INVALID_ARG', 'condition cannot be NONE (use AtLeast|AtMost|GreaterThan|LessThan|Exactly|Not)')
    end
    local val = util.req_int(spec, 'value')
    if val < 0 then util.fail('INVALID_ARG', 'condition value must be >= 0') end

    local cond = df.manager_order_condition_item:new()
    return dfhack.with_onerror(
        function() cond:delete() end,
        function()
            cond.compare_type = cmp
            cond.compare_val = val
            cond.min_dimension = -1
            cond.reaction_id = -1

            if spec.item_type ~= nil then
                local it = resolve_enum_ci(df.item_type, spec.item_type, 'item_type')
                if it == df.item_type.NONE then
                    util.fail('INVALID_ARG', 'item_type cannot be NONE')
                end
                cond.item_type = it
            end

            if spec.item_subtype ~= nil then
                if cond.item_type < 0 then
                    util.fail('INVALID_ARG', 'item_subtype requires item_type')
                end
                local it_name = df.item_type[cond.item_type]
                local def = it_name and df['itemdef_' .. it_name:lower() .. 'st'] or nil
                if not def then
                    util.fail('INVALID_ARG', ('item_type "%s" has no subtype definitions'):format(tostring(it_name)))
                end
                local found_sub = nil
                if type(spec.item_subtype) == 'number' then
                    local d = def.find(math.floor(spec.item_subtype))
                    if d then found_sub = d.subtype end
                else
                    local target = tostring(spec.item_subtype):upper()
                    for _, d in ipairs(def.get_vector()) do
                        if d.id:upper() == target then found_sub = d.subtype break end
                    end
                end
                if found_sub == nil then
                    util.fail('NOT_FOUND', ('Unknown item_subtype "%s" for %s'):format(tostring(spec.item_subtype), tostring(it_name)))
                end
                cond.item_subtype = found_sub
            end

            if spec.material ~= nil then
                local mi = dfhack.matinfo.find(util.req_str(spec, 'material'))
                if not mi then
                    util.fail('NOT_FOUND', ('Unknown material "%s"'):format(tostring(spec.material)))
                end
                cond.mat_type = mi.type
                cond.mat_index = mi.index
            end

            if spec.bearing ~= nil then
                local bear = util.req_str(spec, 'bearing'):upper()
                local found = nil
                for i, raw in ipairs(df.global.world.raws.inorganics.all) do
                    if raw.id:upper() == bear then found = i break end
                end
                if found == nil then
                    util.fail('NOT_FOUND', ('Unknown bearing inorganic "%s"'):format(bear))
                end
                cond.metal_ore = found
            end

            if spec.reaction_class ~= nil then
                cond.reaction_class = util.req_str(spec, 'reaction_class')
            end
            if spec.reaction_product ~= nil then
                cond.has_material_reaction_product = util.req_str(spec, 'reaction_product')
            end
            if spec.tool ~= nil then
                local tu = resolve_enum_ci(df.tool_uses, spec.tool, 'tool')
                if tu == df.tool_uses.NONE then util.fail('INVALID_ARG', 'tool cannot be NONE') end
                cond.has_tool_use = tu
            end
            if spec.flags ~= nil then
                local flist = normalize_str_list(spec.flags, 'flags')
                local rem = utils.invert(flist)
                for _, bf in ipairs({cond.flags1, cond.flags2, cond.flags3}) do
                    for k in pairs(bf) do
                        if rem[k] then
                            bf[k] = true
                            rem[k] = nil
                        end
                    end
                end
                local bad = {}
                for k in pairs(rem) do table.insert(bad, k) end
                if #bad > 0 then
                    util.fail('INVALID_ARG', 'Unknown item_condition flag(s): ' .. table.concat(bad, ', '))
                end
            end
            return cond
        end
    )
end

function order_config(params)
    params = params or {}
    local action = (params.action or 'list'):lower()
    local name_map = build_order_name_map()

    if action == 'list' then
        local out = {}
        for _, o in ipairs(df.global.world.manager_orders.all) do
            table.insert(out, serialize_manager_order(o, name_map))
        end
        return {count = #out, orders = util.arr(out)}
    end

    local oid = util.req_int(params, 'order_id')
    local o = find_manager_order(oid)

    if action == 'get' then
        return serialize_manager_order(o, name_map)
    elseif action == 'update' then
        if params.amount_total ~= nil then
            local amt = util.req_int(params, 'amount_total')
            if amt < 0 then util.fail('INVALID_ARG', 'amount_total must be >= 0 (0 = infinite)') end
            o.amount_total = amt
            if params.amount_left == nil then o.amount_left = amt end
        end
        if params.amount_left ~= nil then
            local al = util.req_int(params, 'amount_left')
            if al < 0 then util.fail('INVALID_ARG', 'amount_left must be >= 0') end
            o.amount_left = al
        end
        if params.restart == true then
            o.amount_left = o.amount_total
        end
        if params.frequency ~= nil then
            local fr = resolve_enum_ci(df.workquota_frequency_type, params.frequency, 'frequency')
            if fr == df.workquota_frequency_type.NONE then
                util.fail('INVALID_ARG', 'frequency cannot be NONE')
            end
            o.frequency = fr
        end
        if params.workshop_id ~= nil then
            local wid = util.req_int(params, 'workshop_id')
            if wid < 0 then
                o.workshop_id = -1
            else
                local wb = util.resolve_building(wid)
                if not is_workshop_or_furnace(wb) then
                    util.fail('INVALID_ARG', ('Building #%d is not a workshop or furnace'):format(wid))
                end
                o.workshop_id = wid
            end
        end
        if params.max_workshops ~= nil then
            local mw = util.req_int(params, 'max_workshops')
            if mw < 0 then util.fail('INVALID_ARG', 'max_workshops must be >= 0') end
            o.max_workshops = mw
        end
        if params.active ~= nil then
            o.status.active = req_bool(params, 'active')
        end
        return serialize_manager_order(o, name_map)
    elseif action == 'add_item_condition' then
        local cond = build_item_condition(params)
        o.item_conditions:insert('#', cond)
        return serialize_manager_order(o, name_map)
    elseif action == 'remove_item_condition' then
        local cidx = util.req_int(params, 'condition_index')
        if cidx < 1 or cidx > #o.item_conditions then
            util.fail('INVALID_ARG', ('condition_index %d out of range [1..%d]'):format(cidx, #o.item_conditions))
        end
        local c = o.item_conditions[cidx - 1]
        o.item_conditions:erase(cidx - 1)
        c:delete()
        return serialize_manager_order(o, name_map)
    elseif action == 'clear_item_conditions' then
        for i = #o.item_conditions - 1, 0, -1 do
            local c = o.item_conditions[i]
            o.item_conditions:erase(i)
            c:delete()
        end
        return serialize_manager_order(o, name_map)
    elseif action == 'add_order_condition' then
        local tid = util.req_int(params, 'target_order_id')
        if tid == oid then
            util.fail('INVALID_ARG', 'An order cannot depend on itself')
        end
        find_manager_order(tid)
        local ctype = resolve_enum_ci(df.workquota_order_condition_type, params.condition or 'Completed', 'condition')
        if ctype == df.workquota_order_condition_type.NONE then
            util.fail('INVALID_ARG', 'order condition must be Completed|Activated')
        end
        for _, existing in ipairs(o.order_conditions) do
            if existing.order_id == tid and existing.condition == ctype then
                return serialize_manager_order(o, name_map)
            end
        end
        local c = df.manager_order_condition_order:new()
        c.order_id = tid
        c.condition = ctype
        o.order_conditions:insert('#', c)
        return serialize_manager_order(o, name_map)
    elseif action == 'remove_order_condition' then
        if params.condition_index ~= nil then
            local cidx = util.req_int(params, 'condition_index')
            if cidx < 1 or cidx > #o.order_conditions then
                util.fail('INVALID_ARG', ('condition_index %d out of range [1..%d]'):format(cidx, #o.order_conditions))
            end
            local c = o.order_conditions[cidx - 1]
            o.order_conditions:erase(cidx - 1)
            c:delete()
        elseif params.target_order_id ~= nil then
            local tid = util.req_int(params, 'target_order_id')
            local removed = false
            for i = #o.order_conditions - 1, 0, -1 do
                if o.order_conditions[i].order_id == tid then
                    local c = o.order_conditions[i]
                    o.order_conditions:erase(i)
                    c:delete()
                    removed = true
                end
            end
            if not removed then
                util.fail('NOT_FOUND', ('No order condition targeting order #%d on order #%d'):format(tid, oid))
            end
        else
            util.fail('INVALID_ARG', 'remove_order_condition requires condition_index or target_order_id')
        end
        return serialize_manager_order(o, name_map)
    elseif action == 'clear_order_conditions' then
        for i = #o.order_conditions - 1, 0, -1 do
            local c = o.order_conditions[i]
            o.order_conditions:erase(i)
            c:delete()
        end
        return serialize_manager_order(o, name_map)
    else
        util.fail('INVALID_ARG', 'order_config action must be list|get|update|add_item_condition|remove_item_condition|clear_item_conditions|add_order_condition|remove_order_condition|clear_order_conditions')
    end
end

--------------------------------------------------------------------------------
-- 11. Bookkeeper Precision Settings (Vanilla DF Nobles -> Bookkeeper)
--------------------------------------------------------------------------------

local BOOKKEEPER_ALIASES = {
    off = df.record_precision_level_type.NONE,
    none = df.record_precision_level_type.NONE,
    lowest = df.record_precision_level_type.nearest_10000,
    low = df.record_precision_level_type.nearest_1000,
    medium = df.record_precision_level_type.nearest_100,
    high = df.record_precision_level_type.nearest_10,
    highest = df.record_precision_level_type.all_accurate,
    max = df.record_precision_level_type.all_accurate,
    all_accurate = df.record_precision_level_type.all_accurate,
    nearest_10 = df.record_precision_level_type.nearest_10,
    nearest_100 = df.record_precision_level_type.nearest_100,
    nearest_1000 = df.record_precision_level_type.nearest_1000,
    nearest_10000 = df.record_precision_level_type.nearest_10000,
}

function bookkeeper_config(params)
    params = params or {}
    local action = (params.action or 'get'):lower()
    local nb = df.global.plotinfo.nobles
    if action == 'get' then
        return {
            setting = nb.bookkeeper_settings,
            setting_name = df.record_precision_level_type[nb.bookkeeper_settings] or tostring(nb.bookkeeper_settings),
            precision_ticks = nb.bookkeeper_precision,
            cooldown = nb.bookkeeper_cooldown,
        }
    elseif action == 'set' then
        local raw = params.precision or params.setting
        if raw == nil then
            util.fail('INVALID_ARG', 'bookkeeper_config set requires "precision" (NONE|nearest_10|nearest_100|nearest_1000|nearest_10000|all_accurate|highest|off or integer -1..4)')
        end
        local val = nil
        if type(raw) == 'number' and math.floor(raw) == raw and df.record_precision_level_type[raw] ~= nil then
            val = raw
        elseif type(raw) == 'string' then
            val = BOOKKEEPER_ALIASES[raw:lower()]
        end
        if val == nil then
            util.fail('INVALID_ARG', ('Invalid bookkeeper precision "%s"'):format(tostring(raw)))
        end
        local prev = nb.bookkeeper_settings
        nb.bookkeeper_settings = val
        return {
            previous_setting = prev,
            previous_name = df.record_precision_level_type[prev] or tostring(prev),
            setting = nb.bookkeeper_settings,
            setting_name = df.record_precision_level_type[nb.bookkeeper_settings] or tostring(nb.bookkeeper_settings),
            precision_ticks = nb.bookkeeper_precision,
        }
    else
        util.fail('INVALID_ARG', 'bookkeeper_config action must be get|set')
    end
end

--------------------------------------------------------------------------------
-- 12. Built Cage & Restraint (Chain/Rope) Animal Assignment
--------------------------------------------------------------------------------

local function is_dungeon_building(b)
    for _, z in ipairs(b.relations) do
        if z.type == df.civzone_type.Dungeon then return true end
    end
    return false
end

local function detach_unit_from_assignments(u)
    -- Detach from civzones (pasture/pit)
    for i = #u.general_refs - 1, 0, -1 do
        local ref = u.general_refs[i]
        if df.general_ref_building_civzone_assignedst:is_instance(ref) then
            local oz = df.building.find(ref.building_id)
            if oz and df.building_civzonest:is_instance(oz) then
                utils.erase_sorted(oz.assigned_units, u.id)
            end
            u.general_refs:erase(i)
            ref:delete()
        end
    end
    -- Detach from other built cages
    for _, cb in ipairs(df.global.world.buildings.other.CAGE) do
        for i = #cb.assigned_units - 1, 0, -1 do
            if cb.assigned_units[i] == u.id then
                cb.assigned_units:erase(i)
            end
        end
    end
    -- Detach from other restraints
    for _, ch in ipairs(df.global.world.buildings.other.CHAIN) do
        if ch.assigned == u then
            ch.assigned = nil
        end
    end
end

local function serialize_cage_or_chain(b)
    if df.building_cagest:is_instance(b) then
        local assigned = {}
        for _, uid in ipairs(b.assigned_units) do
            local u = df.unit.find(uid)
            table.insert(assigned, {id = uid, name = u and util.visible_unit_name(u) or tostring(uid)})
        end
        local occs = {}
        for _, u in ipairs(dfhack.buildings.getCageOccupants(b) or {}) do
            table.insert(occs, {id = u.id, name = util.visible_unit_name(u)})
        end
        return {
            building_id = b.id,
            kind = 'Cage',
            pos = {x = b.x1, y = b.y1, z = b.z},
            built = (b:getBuildStage() == b:getMaxBuildStage()),
            dungeon = is_dungeon_building(b),
            assigned_units = util.arr(assigned),
            assigned_items_count = #b.assigned_items,
            occupants = util.arr(occs),
        }
    else
        return {
            building_id = b.id,
            kind = 'Chain',
            pos = {x = b.x1, y = b.y1, z = b.z},
            built = (b:getBuildStage() == b:getMaxBuildStage()),
            dungeon = is_dungeon_building(b),
            assigned_unit = b.assigned and {id = b.assigned.id, name = util.visible_unit_name(b.assigned)} or nil,
            chained_unit = b.chained and {id = b.chained.id, name = util.visible_unit_name(b.chained)} or nil,
        }
    end
end

function cage_assign(params)
    params = params or {}
    local action = (params.action or 'list'):lower()

    if action == 'list' then
        local cages, chains = {}, {}
        for _, b in ipairs(df.global.world.buildings.other.CAGE) do
            table.insert(cages, serialize_cage_or_chain(b))
        end
        for _, b in ipairs(df.global.world.buildings.other.CHAIN) do
            table.insert(chains, serialize_cage_or_chain(b))
        end
        return {
            cages_count = #cages,
            chains_count = #chains,
            cages = util.arr(cages),
            chains = util.arr(chains),
        }
    end

    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    local is_cage = df.building_cagest:is_instance(b)
    local is_chain = df.building_chainst:is_instance(b)
    if not is_cage and not is_chain then
        util.fail('INVALID_ARG', ('Building #%d is neither a built Cage nor a Chain/Restraint'):format(bid))
    end
    if b:getBuildStage() ~= b:getMaxBuildStage() then
        util.fail('BLOCKED', ('Building #%d is not yet constructed'):format(bid))
    end
    if is_dungeon_building(b) then
        util.fail('BLOCKED', ('Building #%d is part of a Dungeon zone and managed by Justice, not animal assignment'):format(bid))
    end

    if action == 'unassign' then
        if is_chain then
            b.assigned = nil
        else
            if params.unit_id ~= nil then
                local uid = util.req_int(params, 'unit_id')
                for i = #b.assigned_units - 1, 0, -1 do
                    if b.assigned_units[i] == uid then b.assigned_units:erase(i) end
                end
            else
                b.assigned_units:resize(0)
            end
        end
        dfhack.job.checkBuildingsNow()
        return serialize_cage_or_chain(b)
    elseif action == 'assign' then
        local ids = normalize_id_list(params.unit_ids or params.unit_id, 'unit_id')
        if #ids == 0 then util.fail('INVALID_ARG', 'cage_assign assign requires unit_id or unit_ids') end
        if is_chain and #ids > 1 then
            util.fail('INVALID_ARG', 'A Chain/Restraint can only hold 1 assigned unit')
        end
        local targets = {}
        for _, uid in ipairs(ids) do
            local u = util.resolve_unit(uid)
            if dfhack.units.isDead(u) or dfhack.units.isCitizen(u) then
                util.fail('BLOCKED', ('Unit #%d (%s) cannot be assigned to an animal cage/restraint'):format(uid, util.visible_unit_name(u)))
            end
            if not util.unit_visible(u) then
                util.fail('BLOCKED', ('Unit #%d is not visible (fog of war)'):format(uid))
            end
            if u.relationship_ids[df.unit_relationship_type.PetOwner] ~= -1 then
                util.fail('BLOCKED', ('Unit #%d (%s) is an adopted pet; its owner would immediately release it'):format(uid, util.visible_unit_name(u)))
            end
            if not (u.flags1.tame or u.flags1.caged) then
                util.fail('BLOCKED', ('Unit #%d (%s) must be tame or already caged'):format(uid, util.visible_unit_name(u)))
            end
            table.insert(targets, u)
        end

        for _, u in ipairs(targets) do
            detach_unit_from_assignments(u)
            if is_cage then
                local dup = false
                for _, eid in ipairs(b.assigned_units) do
                    if eid == u.id then dup = true break end
                end
                if not dup then b.assigned_units:insert('#', u.id) end
            else
                b.assigned = u
            end
        end
        dfhack.job.checkBuildingsNow()
        return serialize_cage_or_chain(b)
    else
        util.fail('INVALID_ARG', 'cage_assign action must be list|assign|unassign')
    end
end
