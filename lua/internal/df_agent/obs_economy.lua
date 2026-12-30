-- Stocks inventory and complete fortress infrastructure overview.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/obs_economy cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local function inc(tbl, key, amount)
    tbl[key] = (tbl[key] or 0) + (amount or 1)
end

function stocks(params)
    local drink_by_type = {}
    local seeds_by_plant = {}
    local bars_by_mat = {}
    local ores_by_mat = {}

    local s = {
        drink_total = 0,
        food = {
            prepared_meals = 0,
            plants = 0,
            meat = 0,
            fish = 0,
            eggs = 0,
            cheese = 0,
            fat_tallow = 0,
            total = 0,
        },
        seeds_total = 0,
        raw = {
            wood = 0,
            stone = 0,
            economic_stone = 0,
            blocks = 0,
            ores_total = 0,
            fuel_bars = 0,
            metal_bars_total = 0,
            leather = 0,
            cloth = 0,
            thread = 0,
            rough_gems = 0,
        },
        furniture = {
            beds = 0,
            tables = 0,
            chairs = 0,
            doors = 0,
            coffins = 0,
            cabinets = 0,
            boxes = 0,
            statues = 0,
            slabs_blank = 0,
            slabs_engraved = 0,
            barrels = 0,
            empty_barrels = 0,
            pots = 0,
            empty_pots = 0,
            bins = 0,
            buckets = 0,
            wheelbarrows = 0,
            mechanisms = 0,
            cages = 0,
            chains = 0,
            anvils = 0,
            nestboxes = 0,
        },
        military_and_clothing = {
            weapons = 0,
            picks = 0,
            axes = 0,
            armor = 0,
            shields = 0,
            helms = 0,
            ammo = 0,
            quivers = 0,
            backpacks = 0,
            flasks = 0,
            unowned_clothes = 0,
        },
        medical = {
            splints = 0,
            crutches = 0,
            soap = 0,
            plaster = 0,
        },
    }

    for _, item in ipairs(df.global.world.items.other.IN_PLAY) do
        local f = item.flags
        if f.rotten or f.dump or f.forbid or f.trader or f.garbage_collect or f.construction then
            goto continue
        end

        local itype = item:getType()
        local sz = item:getStackSize()
        local installed = f.in_building

        if itype == df.item_type.DRINK then
            s.drink_total = s.drink_total + sz
            local mi = dfhack.matinfo.decode(item)
            inc(drink_by_type, mi and mi:toString() or 'unknown', sz)
        elseif itype == df.item_type.FOOD then
            s.food.prepared_meals = s.food.prepared_meals + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.PLANT then
            s.food.plants = s.food.plants + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.MEAT then
            s.food.meat = s.food.meat + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.FISH then
            s.food.fish = s.food.fish + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.EGG then
            s.food.eggs = s.food.eggs + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.CHEESE then
            s.food.cheese = s.food.cheese + sz
            s.food.total = s.food.total + sz
        elseif itype == df.item_type.GLOB then
            local mi = dfhack.matinfo.decode(item)
            if mi and mi.material and mi.material.flags.EDIBLE_COOKED then
                s.food.fat_tallow = s.food.fat_tallow + sz
            end
        elseif itype == df.item_type.SEEDS then
            s.seeds_total = s.seeds_total + sz
            local plant = df.plant_raw.find(item.mat_index)
            inc(seeds_by_plant, plant and plant.id or tostring(item.mat_index), sz)
        elseif itype == df.item_type.WOOD then
            s.raw.wood = s.raw.wood + sz
        elseif itype == df.item_type.BOULDER then
            s.raw.stone = s.raw.stone + sz
            local inorg = df.inorganic_raw.find(item.mat_index)
            if inorg and inorg.flags.METAL_ORE then
                s.raw.ores_total = s.raw.ores_total + sz
                inc(ores_by_mat, inorg.id, sz)
            elseif inorg and inorg.material and inorg.material.flags.IS_STONE and inorg.flags.SEDIMENTARY then
                s.raw.economic_stone = s.raw.economic_stone + sz
            end
        elseif itype == df.item_type.BLOCKS then
            s.raw.blocks = s.raw.blocks + sz
        elseif itype == df.item_type.BAR then
            local mi = dfhack.matinfo.decode(item)
            local mname = mi and mi:toString() or 'unknown'
            if item.mat_type == df.builtin_mats.COAL then
                s.raw.fuel_bars = s.raw.fuel_bars + sz
            elseif mi and mi.material and mi.material.flags.SOAP then
                s.medical.soap = s.medical.soap + sz
            else
                s.raw.metal_bars_total = s.raw.metal_bars_total + sz
                inc(bars_by_mat, mname, sz)
            end
        elseif itype == df.item_type.SKIN_TANNED then
            s.raw.leather = s.raw.leather + sz
        elseif itype == df.item_type.CLOTH then
            s.raw.cloth = s.raw.cloth + sz
        elseif itype == df.item_type.THREAD then
            s.raw.thread = s.raw.thread + sz
        elseif itype == df.item_type.ROUGH then
            s.raw.rough_gems = s.raw.rough_gems + sz
        elseif itype == df.item_type.POWDER_MISC then
            local mi = dfhack.matinfo.decode(item)
            if mi and mi.inorganic and mi.inorganic.flags.DEEP_SPECIAL == false and mi.material and mi.material.flags.HARDENS_WITH_WATER then
                s.medical.plaster = s.medical.plaster + sz
            end
        elseif itype == df.item_type.SPLINT then
            s.medical.splints = s.medical.splints + sz
        elseif itype == df.item_type.CRUTCH then
            s.medical.crutches = s.medical.crutches + sz
        elseif not installed then
            if itype == df.item_type.BED then s.furniture.beds = s.furniture.beds + sz
            elseif itype == df.item_type.TABLE then s.furniture.tables = s.furniture.tables + sz
            elseif itype == df.item_type.CHAIR then s.furniture.chairs = s.furniture.chairs + sz
            elseif itype == df.item_type.DOOR then s.furniture.doors = s.furniture.doors + sz
            elseif itype == df.item_type.COFFIN then s.furniture.coffins = s.furniture.coffins + sz
            elseif itype == df.item_type.CABINET then s.furniture.cabinets = s.furniture.cabinets + sz
            elseif itype == df.item_type.BOX then s.furniture.boxes = s.furniture.boxes + sz
            elseif itype == df.item_type.STATUE then s.furniture.statues = s.furniture.statues + sz
            elseif itype == df.item_type.SLAB then
                if item.engraving_type == df.slab_engraving_type.Memorial then
                    s.furniture.slabs_engraved = s.furniture.slabs_engraved + sz
                else
                    s.furniture.slabs_blank = s.furniture.slabs_blank + sz
                end
            elseif itype == df.item_type.BARREL then
                s.furniture.barrels = s.furniture.barrels + sz
                if #(dfhack.items.getContainedItems(item) or {}) == 0 then
                    s.furniture.empty_barrels = s.furniture.empty_barrels + sz
                end
            elseif itype == df.item_type.BIN then s.furniture.bins = s.furniture.bins + sz
            elseif itype == df.item_type.BUCKET then s.furniture.buckets = s.furniture.buckets + sz
            elseif itype == df.item_type.TRAPPARTS then s.furniture.mechanisms = s.furniture.mechanisms + sz
            elseif itype == df.item_type.CAGE then s.furniture.cages = s.furniture.cages + sz
            elseif itype == df.item_type.CHAIN then s.furniture.chains = s.furniture.chains + sz
            elseif itype == df.item_type.ANVIL then s.furniture.anvils = s.furniture.anvils + sz
            elseif itype == df.item_type.TOOL then
                local st = item.subtype
                if st and st.tile then
                    for _, tu in ipairs(st.tool_use) do
                        if tu == df.tool_uses.FOOD_STORAGE then
                            s.furniture.pots = s.furniture.pots + sz
                            if #(dfhack.items.getContainedItems(item) or {}) == 0 then
                                s.furniture.empty_pots = s.furniture.empty_pots + sz
                            end
                        elseif tu == df.tool_uses.HEAVY_OBJECT_HAULING then
                            s.furniture.wheelbarrows = s.furniture.wheelbarrows + sz
                        elseif tu == df.tool_uses.NEST_BOX then
                            s.furniture.nestboxes = s.furniture.nestboxes + sz
                        end
                    end
                end
            elseif itype == df.item_type.WEAPON then
                s.military_and_clothing.weapons = s.military_and_clothing.weapons + sz
                local wid = item.subtype and item.subtype.id or ''
                if wid == 'ITEM_WEAPON_PICK' then s.military_and_clothing.picks = s.military_and_clothing.picks + sz
                elseif wid:find('AXE') then s.military_and_clothing.axes = s.military_and_clothing.axes + sz
                end
            elseif itype == df.item_type.ARMOR then
                if not f.owned then s.military_and_clothing.unowned_clothes = s.military_and_clothing.unowned_clothes + sz end
                if item.subtype and item.subtype.armorlevel > 0 then
                    s.military_and_clothing.armor = s.military_and_clothing.armor + sz
                end
            elseif itype == df.item_type.SHIELD then s.military_and_clothing.shields = s.military_and_clothing.shields + sz
            elseif itype == df.item_type.HELM then s.military_and_clothing.helms = s.military_and_clothing.helms + sz
            elseif itype == df.item_type.AMMO then s.military_and_clothing.ammo = s.military_and_clothing.ammo + sz
            elseif itype == df.item_type.QUIVER then s.military_and_clothing.quivers = s.military_and_clothing.quivers + sz
            elseif itype == df.item_type.BACKPACK then s.military_and_clothing.backpacks = s.military_and_clothing.backpacks + sz
            elseif itype == df.item_type.FLASK then s.military_and_clothing.flasks = s.military_and_clothing.flasks + sz
            elseif (itype == df.item_type.PANTS or itype == df.item_type.SHOES or itype == df.item_type.GLOVES) and not f.owned then
                s.military_and_clothing.unowned_clothes = s.military_and_clothing.unowned_clothes + sz
            end
        end
        ::continue::
    end

    s.drink_by_type = drink_by_type
    s.seeds_by_plant = seeds_by_plant
    s.bars_by_mat = bars_by_mat
    s.ores_by_mat = ores_by_mat
    return s
end

local function plugin_enabled(name)
    local ok, mod = pcall(require, 'plugins.' .. name)
    if ok and mod and mod.isEnabled then
        local ok2, en = pcall(mod.isEnabled)
        if ok2 then return not not en end
    end
    return false
end

function fort(params)
    local ok_bp, bp = pcall(require, 'plugins.buildingplan')
    local is_planned = function(b)
        if ok_bp and bp and bp.isPlannedBuilding then
            local ok2, v = pcall(bp.isPlannedBuilding, b)
            return ok2 and v or false
        end
        return false
    end

    local workshops = {}
    for _, b in ipairs(df.global.world.buildings.other.WORKSHOP_ANY) do
        local st = df.workshop_type[b:getSubtype()] or tostring(b:getSubtype())
        local built = (b:getBuildStage() == b:getMaxBuildStage())
        local suspended = false
        for _, j in ipairs(b.jobs) do
            if j.flags.suspend then suspended = true end
        end
        table.insert(workshops, {
            id = b.id,
            kind = 'Workshop',
            subtype = st,
            pos = {x = b.x1, y = b.y1, z = b.z},
            w = b.x2 - b.x1 + 1,
            h = b.y2 - b.y1 + 1,
            built = built,
            planned = is_planned(b),
            suspended = suspended,
            active_jobs = #b.jobs,
        })
    end
    for _, b in ipairs(df.global.world.buildings.other.FURNACE_ANY) do
        local st = df.furnace_type[b:getSubtype()] or tostring(b:getSubtype())
        table.insert(workshops, {
            id = b.id,
            kind = 'Furnace',
            subtype = st,
            pos = {x = b.x1, y = b.y1, z = b.z},
            w = b.x2 - b.x1 + 1,
            h = b.y2 - b.y1 + 1,
            built = (b:getBuildStage() == b:getMaxBuildStage()),
            planned = is_planned(b),
            active_jobs = #b.jobs,
        })
    end

    local farms = {}
    local season_keys = {'spring', 'summer', 'autumn', 'winter'}
    for _, b in ipairs(df.global.world.buildings.other.FARM_PLOT) do
        local crops = {}
        for i = 0, 3 do
            local pid = b.plant_id[i]
            if pid and pid >= 0 then
                local pr = df.plant_raw.find(pid)
                crops[season_keys[i + 1]] = pr and pr.id or tostring(pid)
            else
                crops[season_keys[i + 1]] = 'fallow'
            end
        end
        local flags = dfhack.maps.getTileFlags(xyz2pos(b.x1, b.y1, b.z))
        table.insert(farms, {
            id = b.id,
            pos = {x = b.x1, y = b.y1, z = b.z},
            w = b.x2 - b.x1 + 1,
            h = b.y2 - b.y1 + 1,
            built = (b:getBuildStage() == b:getMaxBuildStage()),
            subterranean = flags and flags.subterranean or false,
            crops = crops,
        })
    end

    local stockpiles = {}
    for _, sp in ipairs(df.global.world.buildings.other.STOCKPILE) do
        local ok_c, contents = pcall(dfhack.buildings.getStockpileContents, sp)
        table.insert(stockpiles, {
            id = sp.id,
            number = sp.stockpile_number,
            name = util.utf8(sp.name),
            pos = {x = sp.x1, y = sp.y1, z = sp.z},
            w = sp.x2 - sp.x1 + 1,
            h = sp.y2 - sp.y1 + 1,
            max_barrels = sp.storage.max_barrels,
            max_bins = sp.storage.max_bins,
            max_wheelbarrows = sp.storage.max_wheelbarrows,
            item_count = (ok_c and contents) and #contents or 0,
        })
    end

    local site = dfhack.world.getCurrentSite()
    local site_blds = {}
    if site then
        for _, ab in ipairs(site.buildings) do
            site_blds[ab.id] = ab
        end
    end

    local zones = {}
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        local loc_desc = nil
        if z.location_id >= 0 and site_blds[z.location_id] then
            local ab = site_blds[z.location_id]
            loc_desc = {
                location_id = z.location_id,
                type = tostring(ab._type),
                name = util.readable_name(ab.name, true),
            }
        end
        table.insert(zones, {
            id = z.id,
            type = df.civzone_type[z.type] or tostring(z.type),
            name = util.utf8(z.name),
            pos = {x = z.x1, y = z.y1, z = z.z},
            w = z.x2 - z.x1 + 1,
            h = z.y2 - z.y1 + 1,
            active = z.spec_sub_flag.active,
            assigned_units = #z.assigned_units,
            location = loc_desc,
        })
    end

    local trade_depots, wells, bridges, levers = {}, {}, {}, {}
    for _, d in ipairs(df.global.world.buildings.other.TRADE_DEPOT) do
        table.insert(trade_depots, {
            id = d.id,
            pos = {x = d.x1, y = d.y1, z = d.z},
            built = (d:getBuildStage() == d:getMaxBuildStage()),
            trader_requested = d.trade_flags.trader_requested,
            anyone_can_trade = d.trade_flags.anyone_can_trade,
        })
    end
    for _, w in ipairs(df.global.world.buildings.other.WELL) do
        table.insert(wells, {
            id = w.id,
            pos = {x = w.x1, y = w.y1, z = w.z},
            built = (w:getBuildStage() == w:getMaxBuildStage()),
        })
    end
    for _, br in ipairs(df.global.world.buildings.other.BRIDGE) do
        table.insert(bridges, {
            id = br.id,
            pos = {x = br.x1, y = br.y1, z = br.z},
            w = br.x2 - br.x1 + 1,
            h = br.y2 - br.y1 + 1,
            built = (br:getBuildStage() == br:getMaxBuildStage()),
            direction = df.building_bridgest.T_direction[br.direction] or tostring(br.direction),
            raised = br.gate_flags.raised,
        })
    end
    for _, tr in ipairs(df.global.world.buildings.other.TRAP) do
        if tr.trap_type == df.trap_type.Lever then
            local targets = {}
            for _, m in ipairs(tr.linked_mechanisms) do
                local tref = dfhack.items.getGeneralRef(m, df.general_ref_type.BUILDING_HOLDER)
                if tref and tref:getBuilding() then
                    local tg = tref:getBuilding()
                    table.insert(targets, {
                        id = tg.id,
                        type = df.building_type[tg:getType()] or tostring(tg:getType()),
                    })
                end
            end
            table.insert(levers, {
                id = tr.id,
                name = util.utf8(tr.name),
                pos = {x = tr.centerx, y = tr.centery, z = tr.z},
                state = tr.state,
                targets = targets,
            })
        end
    end

    local built_furniture = {
        beds = #df.global.world.buildings.other.BED,
        tables = #df.global.world.buildings.other.TABLE,
        chairs = #df.global.world.buildings.other.CHAIR,
        doors = #df.global.world.buildings.other.DOOR,
        coffins = #df.global.world.buildings.other.COFFIN,
        statues = #df.global.world.buildings.other.STATUE,
        slabs = #df.global.world.buildings.other.SLAB,
        nestboxes = #df.global.world.buildings.other.NEST_BOX,
    }

    local orders = {}
    for _, o in ipairs(df.global.world.manager_orders.all) do
        table.insert(orders, {
            id = o.id,
            name = util.utf8(dfhack.job.getManagerOrderName(o)),
            job_type = df.job_type[o.job_type] or tostring(o.job_type),
            amount_left = o.amount_left,
            amount_total = o.amount_total,
            frequency = df.workquota_frequency_type[o.frequency] or tostring(o.frequency),
            active = o.status.active,
            validated = o.status.validated,
            conditions = #o.item_conditions + #o.order_conditions,
        })
    end

    local nobles = {}
    local ent = df.global.plotinfo.main.fortress_entity
    if ent then
        local pos_by_id = {}
        for _, p in ipairs(ent.positions.own) do
            pos_by_id[p.id] = p
        end
        for _, a in ipairs(ent.positions.assignments) do
            local p = pos_by_id[a.position_id]
            if p then
                local holder_name, holder_unit_id = nil, nil
                if a.histfig >= 0 then
                    local hf = df.historical_figure.find(a.histfig)
                    if hf and hf.unit_id >= 0 then
                        local u = df.unit.find(hf.unit_id)
                        holder_unit_id = hf.unit_id
                        holder_name = u and util.utf8(dfhack.units.getReadableName(u)) or util.readable_name(hf.name, true)
                    end
                end
                table.insert(nobles, {
                    assignment_id = a.id,
                    code = p.code,
                    name = util.utf8(p.name[0]),
                    unit_id = holder_unit_id,
                    holder = holder_name or 'vacant',
                })
            end
        end
    end

    local squads = {}
    for _, sq in ipairs(df.global.world.squads.all) do
        if sq.entity_id == df.global.plotinfo.group_id then
            local members = 0
            for _, p in ipairs(sq.positions) do
                if p.occupant >= 0 then members = members + 1 end
            end
            table.insert(squads, {
                id = sq.id,
                name = util.utf8(dfhack.military.getSquadName(sq.id)),
                members = members,
                capacity = #sq.positions,
                routine_idx = sq.cur_routine_idx,
                orders_count = #sq.orders,
            })
        end
    end

    local burrows = {}
    for _, bw in ipairs(df.global.plotinfo.burrows.list) do
        table.insert(burrows, {
            id = bw.id,
            name = util.utf8(bw.name),
            units = #bw.units,
        })
    end

    local plugins = {
        labormanager = plugin_enabled('autolabor'),
        buildingplan = plugin_enabled('buildingplan'),
        suspendmanager = plugin_enabled('suspendmanager'),
        work_now = plugin_enabled('work-now'),
        autofarm = plugin_enabled('autofarm'),
        tailor = plugin_enabled('tailor'),
        autochop = plugin_enabled('autochop'),
        autobutcher = plugin_enabled('autobutcher'),
        autoslab = plugin_enabled('autoslab'),
        seedwatch = plugin_enabled('seedwatch'),
        nestboxes = plugin_enabled('nestboxes'),
        logistics = plugin_enabled('logistics'),
        spectate = plugin_enabled('spectate'),
        timestream = plugin_enabled('timestream'),
    }

    return {
        workshops = util.arr(workshops),
        farms = util.arr(farms),
        stockpiles = util.arr(stockpiles),
        zones = util.arr(zones),
        trade_depots = util.arr(trade_depots),
        wells = util.arr(wells),
        bridges = util.arr(bridges),
        levers = util.arr(levers),
        built_furniture = built_furniture,
        orders = util.arr(orders),
        nobles = util.arr(nobles),
        squads = util.arr(squads),
        burrows = util.arr(burrows),
        civ_alert_active = (df.global.plotinfo.alerts.civ_alert_idx ~= 0),
        plugins = plugins,
    }
end
