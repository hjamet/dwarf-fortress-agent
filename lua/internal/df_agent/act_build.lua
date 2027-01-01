-- Digging designations, quickfort blueprints, buildingplan builds, and farms.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_build cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local DIG_MODES = {
    mine = 'd',
    dig = 'd',
    channel = 'h',
    upstair = 'u',
    downstair = 'j',
    updownstair = 'i',
    stairs = 'i',
    ramp = 'r',
    remove_ramp = 'z',
    chop = 't',
    gather = 'p',
    smooth = 's',
    engrave = 'e',
    fortification = 'F',
    remove_construction = 'n',
    clear = 'x',
    claim = 'bc',
    forbid = 'bf',
    dump = 'bd',
    undump = 'bD',
    melt = 'bm',
    traffic_high = 'oh',
    traffic_normal = 'on',
    traffic_low = 'ol',
    traffic_restricted = 'or',
}

local BUILD_ALIASES = {
    -- Workshops (default 3x3 unless noted)
    carpenter = {code = 'wc', w = 3, h = 3},
    mason = {code = 'wm', w = 3, h = 3},
    stoneworker = {code = 'wm', w = 3, h = 3},
    still = {code = 'wl', w = 3, h = 3},
    kitchen = {code = 'wz', w = 3, h = 3},
    craftsdwarf = {code = 'wr', w = 3, h = 3},
    mechanic = {code = 'wt', w = 3, h = 3},
    butcher = {code = 'wu', w = 3, h = 3},
    tanner = {code = 'wn', w = 3, h = 3},
    farmer = {code = 'ww', w = 3, h = 3},
    fishery = {code = 'wh', w = 3, h = 3},
    leatherworks = {code = 'we', w = 3, h = 3},
    loom = {code = 'wo', w = 3, h = 3},
    clothier = {code = 'wk', w = 3, h = 3},
    bowyer = {code = 'wb', w = 3, h = 3},
    jeweler = {code = 'wj', w = 3, h = 3},
    metalsmith = {code = 'wf', w = 3, h = 3},
    magma_forge = {code = 'wv', w = 3, h = 3},
    ashery = {code = 'wy', w = 3, h = 3},
    dyer = {code = 'wd', w = 3, h = 3},
    soap_maker = {code = 'wS', w = 3, h = 3},
    quern = {code = 'wq', w = 1, h = 1},
    millstone = {code = 'wM', w = 1, h = 1},
    screw_press = {code = 'wp', w = 1, h = 1},
    kennels = {code = 'k', w = 5, h = 5},
    siege = {code = 'ws', w = 5, h = 5},

    -- Furnaces (3x3)
    wood_furnace = {code = 'ew', w = 3, h = 3},
    smelter = {code = 'es', w = 3, h = 3},
    magma_smelter = {code = 'el', w = 3, h = 3},
    glass_furnace = {code = 'eg', w = 3, h = 3},
    magma_glass_furnace = {code = 'ea', w = 3, h = 3},
    kiln = {code = 'ek', w = 3, h = 3},
    magma_kiln = {code = 'en', w = 3, h = 3},

    -- Trade, Farms, Wells, Bridges
    trade_depot = {code = 'D', w = 5, h = 5},
    farm_plot = {code = 'p', w = 3, h = 3, resizable = true},
    well = {code = 'l', w = 1, h = 1},
    bridge_retract = {code = 'gs', w = 3, h = 1, resizable = true},
    bridge_north = {code = 'gw', w = 3, h = 1, resizable = true},
    bridge_south = {code = 'gx', w = 3, h = 1, resizable = true},
    bridge_east = {code = 'gd', w = 1, h = 3, resizable = true},
    bridge_west = {code = 'ga', w = 1, h = 3, resizable = true},

    -- Furniture (1x1)
    bed = {code = 'b', w = 1, h = 1},
    table = {code = 't', w = 1, h = 1},
    chair = {code = 'c', w = 1, h = 1},
    seat = {code = 'c', w = 1, h = 1},
    door = {code = 'd', w = 1, h = 1},
    coffin = {code = 'n', w = 1, h = 1},
    cabinet = {code = 'f', w = 1, h = 1},
    chest = {code = 'h', w = 1, h = 1},
    box = {code = 'h', w = 1, h = 1},
    statue = {code = 's', w = 1, h = 1},
    slab = {code = '~s', w = 1, h = 1},
    armor_stand = {code = 'a', w = 1, h = 1},
    weapon_rack = {code = 'r', w = 1, h = 1},
    bookcase = {code = '~c', w = 1, h = 1},
    display_case = {code = 'F', w = 1, h = 1},
    nest_box = {code = 'N', w = 1, h = 1},
    traction_bench = {code = 'R', w = 1, h = 1},
    archery_target = {code = 'A', w = 1, h = 1},
    cage = {code = 'j', w = 1, h = 1},
    restraint = {code = 'v', w = 1, h = 1},
    floodgate = {code = 'x', w = 1, h = 1},
    hatch = {code = 'H', w = 1, h = 1},
    wall_grate = {code = 'W', w = 1, h = 1},
    floor_grate = {code = 'G', w = 1, h = 1},
    vertical_bars = {code = 'B', w = 1, h = 1},
    floor_bars = {code = '~b', w = 1, h = 1},

    -- Traps & Mechanisms
    lever = {code = 'Tl', w = 1, h = 1},
    cage_trap = {code = 'Tc', w = 1, h = 1},
    stone_trap = {code = 'Ts', w = 1, h = 1},
    weapon_trap = {code = 'Tw', w = 1, h = 1},
    pressure_plate = {code = 'Tp', w = 1, h = 1},
    upright_spike = {code = 'TS', w = 1, h = 1},
    support = {code = 'S', w = 1, h = 1},

    -- Mechanical Power, Hydraulics & Mist Generators
    water_wheel_ns = {code = 'Mw', w = 1, h = 3},
    water_wheel_ew = {code = 'Mws', w = 3, h = 1},
    windmill = {native_type = 'Windmill', w = 3, h = 3},
    gear_assembly = {code = 'Mg', w = 1, h = 1},
    axle_ew = {code = 'Mh', w = 1, h = 1, resizable = true},
    axle_ns = {code = 'Mhs', w = 1, h = 1, resizable = true},
    axle_vertical = {code = 'Mv', w = 1, h = 1},
    screw_pump_n = {code = 'Msu', w = 1, h = 2},
    screw_pump_e = {code = 'Msk', w = 2, h = 1},
    screw_pump_s = {code = 'Msm', w = 1, h = 2},
    screw_pump_w = {code = 'Msh', w = 2, h = 1},

    -- Minecarts, Rollers, Track Stops & Constructed Tracks
    rollers_ns = {code = 'Mr', w = 1, h = 1, resizable = true},
    rollers_ew = {code = 'Mrs', w = 1, h = 1, resizable = true},
    rollers_sn = {code = 'Mrss', w = 1, h = 1, resizable = true},
    rollers_we = {code = 'Mrsss', w = 1, h = 1, resizable = true},
    track_stop = {code = 'CS', w = 1, h = 1},
    track_stop_dump_n = {code = 'CSd', w = 1, h = 1},
    track_stop_dump_s = {code = 'CSdd', w = 1, h = 1},
    track_stop_dump_e = {code = 'CSddd', w = 1, h = 1},
    track_stop_dump_w = {code = 'CSdddd', w = 1, h = 1},
    track_ns = {code = 'trackNS', w = 1, h = 1, resizable = true, tilewise = true},
    track_ew = {code = 'trackEW', w = 1, h = 1, resizable = true, tilewise = true},
    track_ne = {code = 'trackNE', w = 1, h = 1},
    track_nw = {code = 'trackNW', w = 1, h = 1},
    track_se = {code = 'trackSE', w = 1, h = 1},
    track_sw = {code = 'trackSW', w = 1, h = 1},
    track_n = {code = 'trackN', w = 1, h = 1},
    track_s = {code = 'trackS', w = 1, h = 1},
    track_e = {code = 'trackE', w = 1, h = 1},
    track_w = {code = 'trackW', w = 1, h = 1},
    track_nse = {code = 'trackNSE', w = 1, h = 1},
    track_nsw = {code = 'trackNSW', w = 1, h = 1},
    track_new = {code = 'trackNEW', w = 1, h = 1},
    track_sew = {code = 'trackSEW', w = 1, h = 1},
    track_nsew = {code = 'trackNSEW', w = 1, h = 1},
    trackramp_ns = {code = 'trackrampNS', w = 1, h = 1},
    trackramp_ew = {code = 'trackrampEW', w = 1, h = 1},
    trackramp_n = {code = 'trackrampN', w = 1, h = 1},
    trackramp_s = {code = 'trackrampS', w = 1, h = 1},
    trackramp_e = {code = 'trackrampE', w = 1, h = 1},
    trackramp_w = {code = 'trackrampW', w = 1, h = 1},

    -- Siege Engines (including DF v53 Bolt Thrower)
    bolt_thrower = {code = 'it', w = 3, h = 3},
    ballista = {code = 'ib', w = 3, h = 3},
    catapult = {code = 'ic', w = 3, h = 3},

    -- Beekeeping, Religion, Culture, Windows & Roads
    hive = {code = '~h', w = 1, h = 1},
    altar = {code = '~a', w = 1, h = 1},
    pedestal = {code = 'F', w = 1, h = 1},
    instrument = {code = 'I', w = 1, h = 1},
    animal_trap = {code = 'm', w = 1, h = 1},
    glass_window = {code = 'y', w = 1, h = 1},
    gem_window = {code = 'Y', w = 1, h = 1},
    paved_road = {code = 'o', w = 3, h = 3, resizable = true},
    dirt_road = {code = 'O', w = 3, h = 3, resizable = true},

    -- Constructions (resizable boxes)
    wall = {code = 'Cw', w = 1, h = 1, resizable = true, tilewise = true},
    reinforced_wall = {code = 'CW', w = 1, h = 1, resizable = true, tilewise = true},
    floor = {code = 'Cf', w = 1, h = 1, resizable = true, tilewise = true},
    ramp = {code = 'Cr', w = 1, h = 1, resizable = true, tilewise = true},
    up_stair = {code = 'Cu', w = 1, h = 1, resizable = true, tilewise = true},
    down_stair = {code = 'Cd', w = 1, h = 1, resizable = true, tilewise = true},
    updown_stair = {code = 'Cx', w = 1, h = 1, resizable = true, tilewise = true},
    fortification = {code = 'CF', w = 1, h = 1, resizable = true, tilewise = true},
}

function dig(params)
    local quickfort = reqscript('quickfort')
    local mode = (params.mode or 'mine'):lower()
    local code = DIG_MODES[mode]
    if not code then
        local valid = {}
        for k in pairs(DIG_MODES) do table.insert(valid, k) end
        table.sort(valid)
        util.fail('INVALID_ARG', ('Unknown dig mode "%s". Valid: %s'):format(mode, table.concat(valid, ', ')))
    end

    local x1, y1, z1, x2, y2, z2 = util.req_box(params)
    local priority = util.opt_int(params, 'priority', 4)
    if priority < 1 or priority > 7 then
        util.fail('INVALID_ARG', 'priority must be between 1 and 7')
    end

    local token = code
    if params.warm then token = 'mw' .. token end
    if params.damp then token = 'md' .. token end
    -- Append priority digit only for single-char priority-bearing dig codes
    if #code == 1 and mode ~= 'clear' and priority ~= 4 then
        token = token .. tostring(priority)
    end

    local grid = {}
    for z = z1, z2 do
        local dz = z - z1
        grid[dz] = {}
        for y = y1, y2 do
            local dy = y - y1
            grid[dz][dy] = {}
            for x = x1, x2 do
                grid[dz][dy][x - x1] = token
            end
        end
    end

    local stats = quickfort.apply_blueprint{
        mode = 'dig',
        data = grid,
        pos = {x = x1, y = y1, z = z1},
        command = 'run',
        dry_run = not not params.dry_run,
    }
    dfhack.job.checkDesignationsNow()

    return {
        mode = mode,
        token = token,
        box = {x1 = x1, y1 = y1, z1 = z1, x2 = x2, y2 = y2, z2 = z2},
        stats = util.json_safe(stats),
    }
end

function cancel_dig(params)
    local p = {}
    for k, v in pairs(params) do p[k] = v end
    p.mode = 'clear'
    return dig(p)
end

function blueprint(params)
    local quickfort = reqscript('quickfort')
    local mode = util.req_str(params, 'mode'):lower()
    local pos = util.req_pos(params)
    local command = params.command or 'run'
    local rows = params.rows
    if type(rows) ~= 'table' or #rows == 0 then
        util.fail('INVALID_ARG', 'blueprint requires non-empty array "rows" of CSV strings')
    end

    if mode == 'build' then
        local ok_bp, bp = pcall(require, 'plugins.buildingplan')
        if ok_bp and bp and bp.setEnabled then
            bp.setEnabled(true)
        end
    end

    local grid = {[0] = {}}
    for dy, row_str in ipairs(rows) do
        local y_idx = dy - 1
        grid[0][y_idx] = {}
        local x_idx = 0
        -- Split CSV line preserving empty cells
        local line = tostring(row_str) .. ','
        for cell in line:gmatch('([^,]*),') do
            local trimmed = cell:match('^%s*(.-)%s*$')
            if #trimmed > 0 and trimmed ~= '`' and trimmed ~= '~' then
                grid[0][y_idx][x_idx] = trimmed
            end
            x_idx = x_idx + 1
        end
    end

    local stats = quickfort.apply_blueprint{
        mode = mode,
        data = grid,
        pos = {x = pos.x, y = pos.y, z = pos.z},
        command = command,
        dry_run = not not params.dry_run,
    }
    if mode == 'dig' then
        dfhack.job.checkDesignationsNow()
    else
        local ok_bp, bp = pcall(require, 'plugins.buildingplan')
        if ok_bp and bp and bp.scheduleCycle then
            pcall(bp.scheduleCycle)
        end
        dfhack.job.checkBuildingsNow()
    end

    return {
        mode = mode,
        command = command,
        pos = util.pos_tbl(pos),
        stats = util.json_safe(stats),
    }
end

function build(params)
    local quickfort = reqscript('quickfort')
    local kind = util.req_str(params, 'kind'):lower()
    local spec = BUILD_ALIASES[kind]
    if not spec then
        local valid = {}
        for k in pairs(BUILD_ALIASES) do table.insert(valid, k) end
        table.sort(valid)
        util.fail('INVALID_ARG', ('Unknown build kind "%s". Valid: %s'):format(kind, table.concat(valid, ', ')))
    end

    local pos = util.req_pos(params)
    local w = params.w and util.req_int(params, 'w') or spec.w
    local h = params.h and util.req_int(params, 'h') or spec.h

    local ok_bp, bp = pcall(require, 'plugins.buildingplan')
    if ok_bp and bp and bp.setEnabled then
        bp.setEnabled(true)
    end

    -- Native constructBuilding path for DF buildings absent from quickfort's table (e.g. Windmill)
    if spec.native_type then
        local btype = df.building_type[spec.native_type]
        if btype == nil then
            util.fail('LUA_ERROR', 'Unknown df.building_type: ' .. tostring(spec.native_type))
        end
        for dy = 0, h - 1 do
            for dx = 0, w - 1 do
                local tp = xyz2pos(pos.x + dx, pos.y + dy, pos.z)
                if not dfhack.maps.isValidTilePos(tp) then
                    util.fail('INVALID_ARG', ('Tile (%d,%d,%d) out of bounds for %s'):format(tp.x, tp.y, tp.z, kind))
                end
                local des = dfhack.maps.getTileFlags(tp)
                if des and des.hidden then
                    util.fail('BLOCKED', ('Tile (%d,%d,%d) is hidden (fog of war)'):format(tp.x, tp.y, tp.z))
                end
                if btype == df.building_type.Windmill and des and not des.outside then
                    util.fail('BLOCKED', ('Windmill tile (%d,%d,%d) must be exposed to outside sky'):format(tp.x, tp.y, tp.z))
                end
                if dfhack.buildings.findAtTile(tp) then
                    util.fail('BLOCKED', ('Tile (%d,%d,%d) already occupied by another building'):format(tp.x, tp.y, tp.z))
                end
            end
        end
        if params.dry_run then
            return {
                kind = kind,
                native_type = spec.native_type,
                pos = util.pos_tbl(pos),
                w = w,
                h = h,
                dry_run = true,
                valid = true,
            }
        end
        local bld, err = dfhack.buildings.constructBuilding{
            type = btype,
            pos = pos,
            width = w,
            height = h,
        }
        if not bld then
            util.fail('BLOCKED', ('Could not place %s at (%d,%d,%d): %s'):format(kind, pos.x, pos.y, pos.z, tostring(err)))
        end
        local planned = false
        if ok_bp and bp and bp.isEnabled() and bp.isPlannableBuilding and bp.isPlannableBuilding(btype, -1, -1) then
            bp.addPlannedBuilding(bld)
            planned = bp.isPlannedBuilding(bld)
            if params.do_now and bp.setDoNow then
                pcall(bp.setDoNow, bld, true)
            end
            if bp.scheduleCycle then pcall(bp.scheduleCycle) end
        elseif params.do_now and #bld.jobs > 0 then
            bld.jobs[0].flags.do_now = true
        end
        dfhack.job.checkBuildingsNow()
        return {
            kind = kind,
            native_type = spec.native_type,
            pos = util.pos_tbl(pos),
            created = {{
                id = bld.id,
                type = spec.native_type,
                pos = {x = bld.x1, y = bld.y1, z = bld.z},
                w = bld.x2 - bld.x1 + 1,
                h = bld.y2 - bld.y1 + 1,
                planned = planned,
            }},
        }
    end

    local before_ids = {}
    for _, b in ipairs(df.global.world.buildings.all) do
        before_ids[b.id] = true
    end

    local grid = {[0] = {}}
    if spec.tilewise then
        for dy = 0, h - 1 do
            grid[0][dy] = {}
            for dx = 0, w - 1 do
                grid[0][dy][dx] = spec.code
            end
        end
    else
        local token = spec.code
        if spec.resizable or (w > 1 or h > 1) then
            token = ('%s(%dx%d)'):format(spec.code, w, h)
        end
        grid[0][0] = {[0] = token}
    end

    local stats = quickfort.apply_blueprint{
        mode = 'build',
        data = grid,
        pos = {x = pos.x, y = pos.y, z = pos.z},
        command = 'run',
        dry_run = not not params.dry_run,
    }

    if params.auto_order and not params.dry_run then
        pcall(quickfort.apply_blueprint, {
            mode = 'build',
            data = grid,
            pos = {x = pos.x, y = pos.y, z = pos.z},
            command = 'orders',
        })
    end

    local created = {}
    for _, b in ipairs(df.global.world.buildings.all) do
        if not before_ids[b.id] then
            if params.do_now and ok_bp and bp and bp.setDoNow then
                pcall(bp.setDoNow, b, true)
            end
            table.insert(created, {
                id = b.id,
                type = df.building_type[b:getType()] or tostring(b:getType()),
                pos = {x = b.x1, y = b.y1, z = b.z},
                w = b.x2 - b.x1 + 1,
                h = b.y2 - b.y1 + 1,
                planned = (ok_bp and bp and bp.isPlannedBuilding) and bp.isPlannedBuilding(b) or false,
            })
        end
    end

    if ok_bp and bp and bp.scheduleCycle then
        pcall(bp.scheduleCycle)
    end
    dfhack.job.checkBuildingsNow()

    if #created == 0 and not params.dry_run then
        util.fail('BLOCKED', ('Could not place "%s" (%dx%d) at (%d,%d,%d): check tile shape, indoor/soil requirement, or obstructions'):format(
            kind, w, h, pos.x, pos.y, pos.z))
    end

    return {
        kind = kind,
        code = spec.code,
        pos = util.pos_tbl(pos),
        created = created,
        stats = util.json_safe(stats),
    }
end

function set_farm(params)
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    if not df.building_farmplotst:is_instance(b) then
        util.fail('INVALID_ARG', ('Building #%d is not a FarmPlot'):format(bid))
    end
    local crops = params.crops
    if type(crops) ~= 'table' then
        util.fail('INVALID_ARG', 'set_farm requires "crops" object mapping spring/summer/autumn/winter -> plant ID or "fallow"')
    end

    local plant_idx = {}
    for idx, pr in ipairs(df.global.world.raws.plants.all) do
        plant_idx[pr.id:upper()] = idx
    end

    local season_map = {spring = 0, summer = 1, autumn = 2, winter = 3}
    local updated = {}
    for sname, plant_name in pairs(crops) do
        local sidx = season_map[tostring(sname):lower()]
        if sidx == nil then
            util.fail('INVALID_ARG', 'Invalid season name: ' .. tostring(sname))
        end
        local pname = tostring(plant_name):upper()
        if pname == 'FALLOW' or pname == 'NONE' then
            b.plant_id[sidx] = -1
            updated[sname] = 'fallow'
        else
            local pid = plant_idx[pname]
            if pid == nil then
                util.fail('NOT_FOUND', ('Unknown plant ID "%s" (e.g. MUSHROOM_HELMET_PLUMP, GRASS_TAIL_PIG, POD_SWEET, BUSH_QUARRY)'):format(pname))
            end
            b.plant_id[sidx] = pid
            updated[sname] = pname
        end
    end

    if params.exclude_autofarm then
        local ok_af, af = pcall(require, 'plugins.autofarm')
        if ok_af and af and af.autofarm_setFarmExcluded then
            pcall(af.autofarm_setFarmExcluded, b.id, true)
        end
    end

    return {building_id = b.id, crops = updated}
end

function deconstruct(params)
    local bid = util.req_int(params, 'building_id')
    local b = util.resolve_building(bid)
    local btype = df.building_type[b:getType()] or tostring(b:getType())
    -- Lesson #69: A forbidden contained item (e.g. a weapon inside a WeaponTrap
    -- marked forbid during a past surface sweep) causes DestroyBuilding to cancel
    -- silently without any announcement. Claim contained components cleanly first.
    local unforbade = {}
    if df.building_actual:is_instance(b) and b.contained_items then
        for _, ci in ipairs(b.contained_items) do
            if ci.item and ci.item.flags.forbid then
                ci.item.flags.forbid = false
                table.insert(unforbade, {
                    id = ci.item.id,
                    desc = util.utf8(dfhack.items.getDescription(ci.item, 0)),
                })
            end
        end
    end
    -- dfhack.buildings.deconstruct returns true if destroyed immediately (unbuilt/planned)
    -- and false if it queued a DestroyBuilding job (or if it could not deconstruct).
    local immediate = dfhack.buildings.deconstruct(b)
    local queued_job = false
    if not immediate then
        local still = df.building.find(bid)
        if still then
            for _, j in ipairs(still.jobs) do
                if j.job_type == df.job_type.DestroyBuilding then
                    queued_job = true
                    break
                end
            end
            if not queued_job then
                util.fail('BLOCKED', ('Could not deconstruct building #%d (%s)'):format(bid, btype))
            end
        else
            immediate = true
        end
    end
    dfhack.job.checkBuildingsNow()
    return {
        building_id = bid,
        type = btype,
        destroyed_immediately = immediate,
        deconstruct_queued = queued_job or immediate,
        unforbade_components = unforbade,
    }
end

function display_assign(params)
    -- Lesson #69: Native DF v53 PutItemOnDisplay requires BOTH:
    --   1) item.id present in display_bld.displayed_items
    --   2) a reciprocal df.general_ref_building_display_furniturest on item.general_refs
    -- Mirrors DFHack's own internal/caravan/pedestal.lua attach_item/detach_item.
    local bid = util.req_int(params, 'building_id')
    local iid = util.req_int(params, 'item_id')
    local unassign = params.unassign == true

    local bld = util.resolve_building(bid)
    if not df.building_display_furniturest:is_instance(bld) then
        util.fail('INVALID_ARG', ('Building #%d is not a display pedestal/case'):format(bid))
    end
    if bld.construction_stage < bld:getMaxBuildStage() then
        util.fail('BLOCKED', ('Display building #%d is not yet constructed'):format(bid))
    end
    local item = df.item.find(iid)
    if not item then
        util.fail('NOT_FOUND', ('Item #%d not found'):format(iid))
    end

    local function remove_existing_display_job(it)
        if it.flags.in_job then
            local sr = dfhack.items.getSpecificRef(it, df.specific_ref_type.JOB)
            if sr and sr.data and sr.data.job then
                dfhack.job.removeJob(sr.data.job)
            end
        end
    end

    local function detach_from_all(it)
        remove_existing_display_job(it)
        for idx = #it.general_refs - 1, 0, -1 do
            local r = it.general_refs[idx]
            if df.general_ref_building_display_furniturest:is_instance(r) then
                local ob = df.building.find(r.building_id)
                if ob and ob.displayed_items then
                    for j = #ob.displayed_items - 1, 0, -1 do
                        if ob.displayed_items[j] == it.id then
                            ob.displayed_items:erase(j)
                        end
                    end
                end
                it.general_refs:erase(idx)
                r:delete()
            end
        end
        -- Also clean any stale entry on target bld that lacked a general_ref
        for j = #bld.displayed_items - 1, 0, -1 do
            if bld.displayed_items[j] == it.id then
                bld.displayed_items:erase(j)
            end
        end
        if it.flags.in_building then
            local bh = dfhack.items.getGeneralRef(it, df.general_ref_type.BUILDING_HOLDER)
            if not bh or bh.building_id == bid then
                it.flags.in_building = false
            end
        end
    end

    if unassign then
        detach_from_all(item)
        return {
            building_id = bid,
            item_id = iid,
            item_desc = util.utf8(dfhack.items.getDescription(item, 0)),
            assigned = false,
            already_displayed = false,
        }
    end

    -- Idempotent check: already physically displayed on this pedestal with reciprocal ref
    local has_ref = false
    for _, r in ipairs(item.general_refs) do
        if df.general_ref_building_display_furniturest:is_instance(r) and r.building_id == bid then
            has_ref = true
            break
        end
    end
    local has_disp = false
    for _, id_val in ipairs(bld.displayed_items) do
        if id_val == iid then
            has_disp = true
            break
        end
    end
    if has_ref and has_disp and item.flags.in_building then
        return {
            building_id = bid,
            item_id = iid,
            item_desc = util.utf8(dfhack.items.getDescription(item, 0)),
            assigned = true,
            already_displayed = true,
        }
    end

    detach_from_all(item)
    local ref = df.new(df.general_ref_building_display_furniturest)
    ref.building_id = bid
    item.general_refs:insert('#', ref)
    bld.displayed_items:insert('#', iid)
    item.flags.forbid = false
    item.flags.in_building = false

    return {
        building_id = bid,
        item_id = iid,
        item_desc = util.utf8(dfhack.items.getDescription(item, 0)),
        assigned = true,
        already_displayed = false,
    }
end

-- Native minecart track carving (matches vanilla DF 'Carve Track' designation on stone floors/ramps).
-- Accepts either cardinal straight/L-shaped endpoints (x1,y1)-(x2,y2) at z, or an explicit
-- ordered list of adjacent waypoints `points = [{x,y}, ...]`. Pass `clear = true` to undo.
function carve_track(params)
    local z = util.req_int(params, 'z')
    local clear = not not params.clear
    local dry_run = not not params.dry_run
    local tiles = {}

    if type(params.points) == 'table' and #params.points >= 2 then
        for i, pt in ipairs(params.points) do
            local px, py = math.floor(tonumber(pt.x)), math.floor(tonumber(pt.y))
            if i == 1 then
                table.insert(tiles, {x = px, y = py})
            else
                local prev = tiles[#tiles]
                local dx, dy = px - prev.x, py - prev.y
                if dx ~= 0 and dy ~= 0 then
                    util.fail('INVALID_ARG', ('carve_track waypoint %d (%d,%d) must be cardinally aligned with (%d,%d)'):format(i, px, py, prev.x, prev.y))
                end
                local sx = (dx > 0) and 1 or ((dx < 0) and -1 or 0)
                local sy = (dy > 0) and 1 or ((dy < 0) and -1 or 0)
                local steps = math.abs(dx) + math.abs(dy)
                for s = 1, steps do
                    table.insert(tiles, {x = prev.x + sx * s, y = prev.y + sy * s})
                end
            end
        end
    else
        local x1 = util.req_int(params, 'x1')
        local y1 = util.req_int(params, 'y1')
        local x2 = util.req_int(params, 'x2')
        local y2 = util.req_int(params, 'y2')
        local corner = (params.corner or 'xy'):lower()
        table.insert(tiles, {x = x1, y = y1})
        local function walk_to(tx, ty)
            local cur = tiles[#tiles]
            local dx, dy = tx - cur.x, ty - cur.y
            local sx = (dx > 0) and 1 or ((dx < 0) and -1 or 0)
            local sy = (dy > 0) and 1 or ((dy < 0) and -1 or 0)
            for s = 1, math.abs(dx) + math.abs(dy) do
                table.insert(tiles, {x = cur.x + sx * s, y = cur.y + sy * s})
            end
        end
        if corner == 'yx' then
            walk_to(x1, y2)
            walk_to(x2, y2)
        else
            walk_to(x2, y1)
            walk_to(x2, y2)
        end
    end

    if #tiles < 2 then
        util.fail('INVALID_ARG', 'carve_track requires at least 2 distinct tiles')
    end

    -- Validate all tiles before mutating (Fail-Fast + strict fog-of-war)
    for _, t in ipairs(tiles) do
        local pos = xyz2pos(t.x, t.y, z)
        if not dfhack.maps.isValidTilePos(pos) then
            util.fail('INVALID_ARG', ('Tile (%d,%d,%d) is out of map bounds'):format(t.x, t.y, z))
        end
        local des = dfhack.maps.getTileFlags(pos)
        if des and des.hidden then
            util.fail('BLOCKED', ('Tile (%d,%d,%d) is hidden (fog of war)'):format(t.x, t.y, z))
        end
        if not clear then
            local tt = dfhack.maps.getTileType(pos)
            local shape = df.tiletype.attrs[tt].shape
            local mat = df.tiletype.attrs[tt].material
            if shape ~= df.tiletype_shape.FLOOR and shape ~= df.tiletype_shape.RAMP then
                util.fail('BLOCKED', ('Tile (%d,%d,%d) is not a floor or ramp (cannot carve track)'):format(t.x, t.y, z))
            end
            if mat ~= df.tiletype_material.STONE and mat ~= df.tiletype_material.MINERAL and mat ~= df.tiletype_material.FEATURE then
                util.fail('BLOCKED', ('Tile (%d,%d,%d) is not natural stone/mineral (use constructed track_* on soil/floors)'):format(t.x, t.y, z))
            end
        end
    end

    if not dry_run then
        local val = clear and false or true
        for i = 1, #tiles - 1 do
            local a, b = tiles[i], tiles[i + 1]
            local dx, dy = b.x - a.x, b.y - a.y
            local pa, pb = xyz2pos(a.x, a.y, z), xyz2pos(b.x, b.y, z)
            local _, oa = dfhack.maps.getTileFlags(pa)
            local _, ob = dfhack.maps.getTileFlags(pb)
            local ba = dfhack.maps.getTileBlock(pa)
            local bb = dfhack.maps.getTileBlock(pb)
            if dx == 1 then
                oa.carve_track_east = val
                ob.carve_track_west = val
            elseif dx == -1 then
                oa.carve_track_west = val
                ob.carve_track_east = val
            elseif dy == 1 then
                oa.carve_track_south = val
                ob.carve_track_north = val
            elseif dy == -1 then
                oa.carve_track_north = val
                ob.carve_track_south = val
            end
            if ba then ba.flags.designated = true end
            if bb then bb.flags.designated = true end
        end
        dfhack.job.checkDesignationsNow()
    end

    return {
        z = z,
        clear = clear,
        dry_run = dry_run,
        tiles_count = #tiles,
        start = tiles[1],
        finish = tiles[#tiles],
    }
end
