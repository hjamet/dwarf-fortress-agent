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

    -- Constructions (resizable boxes)
    wall = {code = 'Cw', w = 1, h = 1, resizable = true, tilewise = true},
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
    }
end
