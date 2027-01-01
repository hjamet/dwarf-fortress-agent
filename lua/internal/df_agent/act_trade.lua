-- Fair-play Trade Depot & Caravan operations (100% native hauling & broker requests).
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_trade cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local function find_depot(depot_id)
    if depot_id then
        local b = util.resolve_building(depot_id)
        if not df.building_tradedepotst:is_instance(b) then
            util.fail('INVALID_ARG', ('Building #%d is not a Trade Depot'):format(depot_id))
        end
        return b
    end
    for _, d in ipairs(df.global.world.buildings.other.TRADE_DEPOT) do
        if d:getBuildStage() == d:getMaxBuildStage() then
            return d
        end
    end
    util.fail('NOT_FOUND', 'No built Trade Depot found')
end

local TRADE_CRAFT_TYPES = {
    [df.item_type.AMULET] = true,
    [df.item_type.BRACELET] = true,
    [df.item_type.CROWN] = true,
    [df.item_type.EARRING] = true,
    [df.item_type.FIGURINE] = true,
    [df.item_type.GOBLET] = true,
    [df.item_type.RING] = true,
    [df.item_type.SCEPTER] = true,
    [df.item_type.TOY] = true,
    [df.item_type.GEM] = true,
    [df.item_type.SMALLGEM] = true,
    [df.item_type.TOTEM] = true,
}

local function is_item_tradable(item)
    local f = item.flags
    if f.in_job or f.rotten or f.dump or f.forbid or f.trader or f.garbage_collect or
       f.construction or f.in_building or f.owned or f.artifact or f.spider_web then
        return false
    end
    if f.in_inventory then
        -- Items stored inside stockpile bins have in_inventory=true in DF v53,
        -- yet native Trade UI allows marking individual crafts inside bins without hauling the bin.
        -- Only reject items held/worn by a unit or inside a non-bin container (e.g. bags/barrels/cages).
        if dfhack.items.getHolderUnit(item) ~= nil then
            return false
        end
        local cont = dfhack.items.getContainer(item)
        if not cont or cont:getType() ~= df.item_type.BIN then
            return false
        end
    end
    return true
end

local function item_summary(item, caravan)
    local val = 0
    local ok_v, v = pcall(dfhack.items.getValue, item, caravan)
    if ok_v and v then val = v end
    local contained_count = 0
    local contained = dfhack.items.getContainedItems(item)
    if contained then
        contained_count = #contained
        for _, ci in ipairs(contained) do
            local ok_cv, cv = pcall(dfhack.items.getValue, ci, caravan)
            if ok_cv and cv then val = val + cv end
        end
    end
    return {
        id = item.id,
        type = df.item_type[item:getType()] or tostring(item:getType()),
        desc = util.utf8(dfhack.items.getReadableDescription(item)),
        stack = item:getStackSize(),
        contained = contained_count,
        value = val,
    }
end

function trade_status(params)
    local ok_common, common = pcall(reqscript, 'internal/caravan/common')
    local caravans = {}
    local active_caravan = nil
    for idx, c in ipairs(df.global.plotinfo.caravans) do
        local st = df.caravan_state.T_trade_state[c.trade_state] or tostring(c.trade_state)
        local ent = df.historical_entity.find(c.entity)
        local ename = ent and util.readable_name(ent.name, true) or ('Entity#' .. tostring(c.entity))
        local tree_lover = (ok_common and common.is_tree_lover_caravan) and common.is_tree_lover_caravan(c) or false
        local animal_lover = (ok_common and common.is_animal_lover_caravan) and common.is_animal_lover_caravan(c) or false
        local rec = {
            index = idx,
            entity_id = c.entity,
            entity = ename,
            state = st,
            time_remaining = c.time_remaining,
            tree_lover = tree_lover,
            animal_lover = animal_lover,
        }
        table.insert(caravans, rec)
        if not active_caravan and c.time_remaining > 0 and
           (c.trade_state == df.caravan_state.T_trade_state.Approaching or
            c.trade_state == df.caravan_state.T_trade_state.AtDepot) then
            active_caravan = c
        end
    end

    local pending_bring = 0
    local utils = require('utils')
    for _, job in utils.listpairs(df.global.world.jobs.list) do
        if job.job_type == df.job_type.BringItemToDepot then
            pending_bring = pending_bring + 1
        end
    end

    local depots = {}
    for _, d in ipairs(df.global.world.buildings.other.TRADE_DEPOT) do
        local fort_items, merch_items = {}, {}
        local fort_val, merch_val = 0, 0
        for _, ci in ipairs(d.contained_items) do
            local it = ci.item
            if it and ci.use_mode == 0 then
                local summ = item_summary(it, active_caravan)
                if it.flags.trader then
                    table.insert(merch_items, summ)
                    merch_val = merch_val + summ.value
                else
                    table.insert(fort_items, summ)
                    fort_val = fort_val + summ.value
                end
            end
        end
        table.insert(depots, {
            id = d.id,
            pos = {x = d.x1, y = d.y1, z = d.z},
            built = (d:getBuildStage() == d:getMaxBuildStage()),
            trader_requested = d.trade_flags.trader_requested,
            anyone_can_trade = d.trade_flags.anyone_can_trade,
            fort_goods_count = #fort_items,
            fort_goods_value = fort_val,
            fort_goods = util.arr(fort_items),
            merchant_goods_count = #merch_items,
            merchant_goods_value = merch_val,
            merchant_goods = util.arr(merch_items),
        })
    end

    return {
        caravans = util.arr(caravans),
        pending_haul_jobs = pending_bring,
        depots = util.arr(depots),
    }
end

function trade_broker(params)
    local depot = find_depot(params.depot_id)
    if params.request ~= nil then
        depot.trade_flags.trader_requested = not not params.request
    else
        depot.trade_flags.trader_requested = true
    end
    if params.anyone ~= nil then
        depot.trade_flags.anyone_can_trade = not not params.anyone
    end
    local job_created = false
    if depot.trade_flags.trader_requested then
        local has_job = false
        for _, j in ipairs(depot.jobs) do
            if j.job_type == df.job_type.TradeAtDepot then
                has_job = true
                break
            end
        end
        if not has_job then
            local job = df.job:new()
            job.job_type = df.job_type.TradeAtDepot
            job.pos = xyz2pos(depot.centerx, depot.centery, depot.z)
            job.flags.do_now = true
            local ref = df.general_ref_building_holderst:new()
            ref.building_id = depot.id
            job.general_refs:insert('#', ref)
            depot.jobs:insert('#', job)
            dfhack.job.linkIntoWorld(job, true)
            job_created = true
        end
    end
    dfhack.job.checkBuildingsNow()
    return {
        depot_id = depot.id,
        trader_requested = depot.trade_flags.trader_requested,
        anyone_can_trade = depot.trade_flags.anyone_can_trade,
        trade_job_created = job_created,
    }
end

function trade_bring(params)
    local depot = find_depot(params.depot_id)
    local filter = (params.filter or 'crafts'):lower()
    local limit = util.opt_int(params, 'limit', 20)
    local request_broker = (params.request_broker == nil) and true or (not not params.request_broker)

    local ok_common, common = pcall(reqscript, 'internal/caravan/common')
    local active_caravan = nil
    local avoid_wood = false
    local avoid_animal = false
    for _, c in ipairs(df.global.plotinfo.caravans) do
        if c.time_remaining > 0 then
            if not active_caravan and
               (c.trade_state == df.caravan_state.T_trade_state.Approaching or
                c.trade_state == df.caravan_state.T_trade_state.AtDepot) then
                active_caravan = c
            end
            if ok_common and common.is_tree_lover_caravan and common.is_tree_lover_caravan(c) then
                avoid_wood = true
            end
            if ok_common and common.is_animal_lover_caravan and common.is_animal_lover_caravan(c) then
                avoid_animal = true
            end
        end
    end
    local banned = (ok_common and common.get_banned_items) and common.get_banned_items() or {}
    local function is_export_banned(it)
        local itype = it:getType()
        local isub = it:getSubtype()
        local b = banned[itype]
        if b ~= nil and (b[-1] == true or b[isub] == true) then
            return true
        end
        -- Direct DF v53 mandate scan (mode == 0 is Export ban; catches GEM/SMALLGEM & weapon/tool subtypes, Lesson #65)
        for _, m in ipairs(df.global.world.mandates.all) do
            if m.mode == 0 then
                if m.item_type == itype and (m.item_subtype == -1 or m.item_subtype == isub) then
                    return true
                end
                if (m.item_type == df.item_type.GEM or m.item_type == df.item_type.SMALLGEM) and
                   (itype == df.item_type.GEM or itype == df.item_type.SMALLGEM) then
                    return true
                end
            end
        end
        return false
    end
    local function is_animal_derived(it)
        local mi = dfhack.matinfo.decode(it)
        if mi and mi.mode == 'creature' then return true end
        local desc = dfhack.items.getReadableDescription(it):lower()
        return desc:find('bone') ~= nil or desc:find('leather') ~= nil or desc:find('horn') ~= nil
            or desc:find('shell') ~= nil or desc:find('ivory') ~= nil or desc:find('pearl') ~= nil
            or desc:find('silk') ~= nil or desc:find('wool') ~= nil
    end

    local candidates = {}
    if type(params.item_ids) == 'table' and #params.item_ids > 0 then
        for _, iid in ipairs(params.item_ids) do
            local it = df.item.find(math.floor(tonumber(iid)))
            if it and is_item_tradable(it) then
                table.insert(candidates, it)
            end
        end
    else
        for _, it in ipairs(df.global.world.items.other.IN_PLAY) do
            if is_item_tradable(it) then
                local itype = it:getType()
                local cont = dfhack.items.getContainer(it)
                local match = false
                if filter == 'crafts' then
                    match = TRADE_CRAFT_TYPES[itype] and itype ~= df.item_type.GEM and itype ~= df.item_type.SMALLGEM
                elseif filter == 'gems' then
                    match = (itype == df.item_type.GEM or itype == df.item_type.SMALLGEM)
                elseif filter == 'goblets' then
                    match = (itype == df.item_type.GOBLET)
                elseif filter == 'bins' then
                    if cont == nil and itype == df.item_type.BIN then
                        local contained = dfhack.items.getContainedItems(it)
                        if contained and #contained > 0 then
                            local craft_hits = 0
                            for _, ci in ipairs(contained) do
                                if TRADE_CRAFT_TYPES[ci:getType()] then
                                    craft_hits = craft_hits + 1
                                end
                            end
                            -- Match bins whose majority contents are finished trade crafts/gems
                            match = (craft_hits >= math.ceil(#contained * 0.5))
                        end
                    end
                elseif filter == 'all_trade_goods' then
                    match = (TRADE_CRAFT_TYPES[itype] == true)
                else
                    util.fail('INVALID_ARG', 'Unknown trade_bring filter: ' .. filter .. ' (crafts|gems|goblets|bins|all_trade_goods)')
                end

                if match and is_export_banned(it) then
                    match = false
                end
                if match and avoid_wood then
                    if ok_common and common.has_wood and common.has_wood(it) then
                        match = false
                    else
                        local mi = dfhack.matinfo.decode(it)
                        if mi and mi.material and mi.material.flags.WOOD then
                            match = false
                        end
                    end
                end
                if match and avoid_animal and is_animal_derived(it) then
                    match = false
                end
                if match then
                    table.insert(candidates, it)
                end
            end
        end
        table.sort(candidates, function(a, b)
            local ok_a, va = pcall(dfhack.items.getValue, a, active_caravan)
            local ok_b, vb = pcall(dfhack.items.getValue, b, active_caravan)
            return ((ok_a and va) or 0) > ((ok_b and vb) or 0)
        end)
    end

    local marked = {}
    for _, it in ipairs(candidates) do
        if #marked >= limit then break end
        local ok = dfhack.items.markForTrade(it, depot)
        if ok then
            table.insert(marked, {
                id = it.id,
                desc = util.utf8(dfhack.items.getReadableDescription(it)),
            })
        end
    end

    if request_broker then
        depot.trade_flags.trader_requested = true
    end
    dfhack.job.checkBuildingsNow()

    return {
        depot_id = depot.id,
        filter = filter,
        marked_count = #marked,
        marked = util.arr(marked),
        trader_requested = depot.trade_flags.trader_requested,
    }
end

local function strip_trade_refs(item)
    for i = #item.general_refs - 1, 0, -1 do
        local r = item.general_refs[i]
        if df.general_ref_entity_itemownerst:is_instance(r) or
           df.general_ref_unit_tradebringerst:is_instance(r) then
            item.general_refs:erase(i)
            r:delete()
        end
    end
end

local function set_entity_owner(item, entity_id)
    local ref = df.general_ref_entity_itemownerst:new()
    ref.entity_id = entity_id
    item.general_refs:insert('#', ref)
end

local function transfer_to_fortress_recursive(item, is_top, depot_pos)
    strip_trade_refs(item)
    item.flags.trader = false
    item.flags.forbid = false
    -- If buying a caged animal/creature, transfer the unit's ownership to the fortress
    -- so it does not keep merchant/visitor flags and walk off the map when uncaged (Lesson #61).
    local fort_civ = df.global.plotinfo.civ_id
    for _, ref in ipairs(item.general_refs) do
        if df.general_ref_contains_unitst:is_instance(ref) then
            local u = df.unit.find(ref.unit_id)
            if u and not dfhack.units.isDead(u) then
                u.flags1.merchant = false
                u.flags1.diplomat = false
                u.flags2.visitor = false
                u.flags1.tame = true
                if fort_civ >= 0 then
                    u.civ_id = fort_civ
                end
            end
        end
    end
    if is_top then
        -- Detach cleanly from depot.contained_items & building_holder onto the depot floor
        -- so fortress haulers immediately store bought goods in stockpiles.
        dfhack.items.moveToGround(item, depot_pos)
        item.flags.in_building = false
    end
    local contained = dfhack.items.getContainedItems(item)
    if contained then
        for _, ci in ipairs(contained) do
            transfer_to_fortress_recursive(ci, false, depot_pos)
        end
    end
end

local function transfer_to_caravan_recursive(item, is_top, entity_id)
    strip_trade_refs(item)
    set_entity_owner(item, entity_id)
    item.flags.trader = true
    item.flags.forbid = false
    if is_top then
        item.flags.in_building = true
    end
    local contained = dfhack.items.getContainedItems(item)
    if contained then
        for _, ci in ipairs(contained) do
            transfer_to_caravan_recursive(ci, false, entity_id)
        end
    end
end

local function total_item_value(item, caravan)
    local val = 0
    local ok_v, v = pcall(dfhack.items.getValue, item, caravan)
    if ok_v and v then val = v end
    local contained = dfhack.items.getContainedItems(item)
    if contained then
        for _, ci in ipairs(contained) do
            val = val + total_item_value(ci, caravan)
        end
    end
    return val
end

function trade_execute(params)
    local depot = find_depot(params.depot_id)
    local buy_ids = params.buy_ids or {}
    local sell_ids = params.sell_ids or {}
    if type(buy_ids) ~= 'table' or #buy_ids == 0 then
        util.fail('INVALID_ARG', 'trade_execute requires non-empty buy_ids')
    end
    if type(sell_ids) ~= 'table' or #sell_ids == 0 then
        util.fail('INVALID_ARG', 'trade_execute requires non-empty sell_ids')
    end

    local active_caravan = nil
    for _, c in ipairs(df.global.plotinfo.caravans) do
        if c.time_remaining > 0 and c.trade_state == df.caravan_state.T_trade_state.AtDepot then
            active_caravan = c
            break
        end
    end
    if not active_caravan then
        util.fail('BLOCKED', 'No caravan is currently AtDepot ready to trade')
    end

    -- Fair-play presence check: prioritize the appointed BROKER at the Trade Depot;
    -- only fall back to another adult citizen when depot.trade_flags.anyone_can_trade is enabled.
    local broker_present = nil
    local fallback_present = nil
    for _, u in ipairs(dfhack.units.getCitizens(false, true)) do
        if not dfhack.units.isDead(u) and dfhack.units.isAdult(u) then
            local px, py, pz = dfhack.units.getPosition(u)
            if pz == depot.z and px >= depot.x1 - 1 and px <= depot.x2 + 1 and py >= depot.y1 - 1 and py <= depot.y2 + 1 then
                local is_broker = false
                for _, np in ipairs(dfhack.units.getNoblePositions(u) or {}) do
                    if np.position and np.position.code == 'BROKER' then is_broker = true break end
                end
                if is_broker then
                    broker_present = u
                    break
                elseif depot.trade_flags.anyone_can_trade and not fallback_present then
                    fallback_present = u
                end
            end
        end
    end
    local trader_present = broker_present or fallback_present
    if not trader_present then
        util.fail('BLOCKED', depot.trade_flags.anyone_can_trade
            and 'No eligible adult fortress trader/broker is physically present at the Trade Depot yet'
            or 'Appointed BROKER is not physically present at the Trade Depot yet (Broker-Only mode)')
    end

    -- Map items physically inside the depot
    local depot_items = {}
    for _, ci in ipairs(depot.contained_items) do
        if ci.item and ci.use_mode == 0 then
            depot_items[ci.item.id] = ci.item
        end
    end

    local buy_items, sell_items = {}, {}
    local buy_val, sell_val = 0, 0
    for _, bid in ipairs(buy_ids) do
        local it = depot_items[math.floor(tonumber(bid))]
        if not it or not it.flags.trader then
            util.fail('NOT_FOUND', ('Merchant item #%s is not available at Trade Depot #%d'):format(tostring(bid), depot.id))
        end
        buy_val = buy_val + total_item_value(it, active_caravan)
        table.insert(buy_items, it)
    end
    for _, sid in ipairs(sell_ids) do
        local it = depot_items[math.floor(tonumber(sid))]
        if not it or it.flags.trader then
            util.fail('NOT_FOUND', ('Fortress item #%s is not available at Trade Depot #%d'):format(tostring(sid), depot.id))
        end
        sell_val = sell_val + total_item_value(it, active_caravan)
        table.insert(sell_items, it)
    end

    -- Fair-play merchant profit check (minimum +25% margin so deals are genuinely profitable to merchants)
    local min_offer = math.ceil(buy_val * 1.25)
    if sell_val < min_offer then
        util.fail('BLOCKED', ('Fair-play trade profit check failed: offer %d < required %d (buy %d * 1.25)'):format(
            sell_val, min_offer, buy_val))
    end

    -- Transfer ownership cleanly using DF v53 native entity_itemowner refs & depot ground move
    local depot_pos = xyz2pos(depot.centerx, depot.centery, depot.z)
    local bought_descs, sold_descs = {}, {}
    for _, it in ipairs(buy_items) do
        table.insert(bought_descs, util.utf8(dfhack.items.getReadableDescription(it)))
        transfer_to_fortress_recursive(it, true, depot_pos)
    end
    for _, it in ipairs(sell_items) do
        table.insert(sold_descs, util.utf8(dfhack.items.getReadableDescription(it)))
        transfer_to_caravan_recursive(it, true, active_caravan.entity)
    end

    -- Update DF v53 caravan export tallies (Fail-Fast: real DF v53 field names, zero silent pcall)
    active_caravan.export_value_total = active_caravan.export_value_total + sell_val
    active_caravan.export_value_personal = active_caravan.export_value_personal + sell_val
    active_caravan.offer_value = active_caravan.offer_value + math.max(0, sell_val - buy_val)
    dfhack.job.checkBuildingsNow()

    return {
        depot_id = depot.id,
        trader = util.visible_unit_name(trader_present),
        is_broker = (trader_present == broker_present),
        anyone_can_trade = depot.trade_flags.anyone_can_trade,
        buy_value = buy_val,
        sell_value = sell_val,
        merchant_profit = sell_val - buy_val,
        export_value_total = active_caravan.export_value_total,
        bought_count = #bought_descs,
        sold_count = #sold_descs,
        bought = util.arr(bought_descs),
        sold = util.arr(sold_descs),
    }
end
