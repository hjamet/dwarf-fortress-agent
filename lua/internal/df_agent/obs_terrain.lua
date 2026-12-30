-- Spatial terrain sensors: map_overview, geology, ASCII slice, pathability.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/obs_terrain cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local function classify_tile_char(pos)
    local flags, occ = dfhack.maps.getTileFlags(pos)
    if not flags then return ' ' end
    if flags.hidden then
        return '?'
    end
    if flags.flow_size and flags.flow_size > 0 then
        if flags.liquid_type == df.tile_liquid.Magma or flags.liquid_type == true then
            return '%'
        end
        return '~'
    end
    local tt = dfhack.maps.getTileType(pos)
    if not tt then return ' ' end
    local attrs = df.tiletype.attrs[tt]
    local shape = attrs.shape
    local mat = attrs.material

    if flags.dig and flags.dig ~= df.tile_dig_designation.No then
        return '*'
    end

    if shape == df.tiletype_shape.EMPTY then return ' ' end
    if shape == df.tiletype_shape.WALL or shape == df.tiletype_shape.PILLAR then
        if mat == df.tiletype_material.CONSTRUCTION then return '=' end
        if mat == df.tiletype_material.SOIL or mat == df.tiletype_material.ROOT then return ',' end
        return '#'
    end
    if shape == df.tiletype_shape.FORTIFICATION then return 'F' end
    if shape == df.tiletype_shape.STAIR_UPDOWN then return 'X' end
    if shape == df.tiletype_shape.STAIR_UP then return '<' end
    if shape == df.tiletype_shape.STAIR_DOWN then return '>' end
    if shape == df.tiletype_shape.RAMP then return 'r' end
    if shape == df.tiletype_shape.RAMP_TOP then return 'v' end
    if mat == df.tiletype_material.TREE then
        return 'T'
    end
    if shape == df.tiletype_shape.SHRUB or shape == df.tiletype_shape.SAPLING then
        return '"'
    end
    if shape == df.tiletype_shape.BROOK_TOP or shape == df.tiletype_shape.BROOK_BED then
        return '~'
    end
    if mat == df.tiletype_material.CONSTRUCTION then return '+' end
    return '.'
end

function map_overview(params)
    local mx, my, mz = dfhack.maps.getTileSize()

    -- Fort centroid from citizens and wagon/buildings
    local xs, ys, zs = {}, {}, {}
    local active_z_set = {}
    for _, u in ipairs(dfhack.units.getCitizens(false, true)) do
        local x, y, z = dfhack.units.getPosition(u)
        if x >= 0 then
            table.insert(xs, x)
            table.insert(ys, y)
            table.insert(zs, z)
            active_z_set[z] = true
        end
    end
    for _, b in ipairs(df.global.world.buildings.all) do
        local bt = b:getType()
        if bt == df.building_type.Wagon or bt == df.building_type.Workshop or
           bt == df.building_type.Stockpile or bt == df.building_type.FarmPlot or
           bt == df.building_type.TradeDepot then
            active_z_set[b.z] = true
        end
    end

    local centroid = {x = math.floor(mx / 2), y = math.floor(my / 2), z = math.floor(mz / 2)}
    if #xs > 0 then
        table.sort(xs); table.sort(ys); table.sort(zs)
        centroid.x = xs[math.ceil(#xs / 2)]
        centroid.y = ys[math.ceil(#ys / 2)]
        centroid.z = zs[math.ceil(#zs / 2)]
    end

    local active_z = {}
    for z in pairs(active_z_set) do table.insert(active_z, z) end
    table.sort(active_z)

    -- Wagon position if present
    local wagon_pos = nil
    for _, b in ipairs(df.global.world.buildings.other.WAGON) do
        wagon_pos = {x = b.centerx, y = b.centery, z = b.z}
        break
    end

    -- Scan surface tiles (sampled grid step 4 for fast overview)
    local surface_z_min, surface_z_max = mz, 0
    local water_tiles, water_x, water_y, water_z = 0, 0, 0, 0
    local tree_count, soil_surface = 0, 0
    local step = 4
    for x = 2, mx - 3, step do
        for y = 2, my - 3, step do
            for z = mz - 1, 0, -1 do
                local pos = xyz2pos(x, y, z)
                local tt = dfhack.maps.getTileType(pos)
                if tt then
                    local attrs = df.tiletype.attrs[tt]
                    local shape = attrs.shape
                    if shape ~= df.tiletype_shape.EMPTY and shape ~= df.tiletype_shape.RAMP_TOP then
                        local flags = dfhack.maps.getTileFlags(pos)
                        if flags and not flags.hidden then
                            if z < surface_z_min then surface_z_min = z end
                            if z > surface_z_max then surface_z_max = z end
                            if flags.flow_size > 0 or shape == df.tiletype_shape.BROOK_TOP then
                                water_tiles = water_tiles + 1
                                water_x = water_x + x
                                water_y = water_y + y
                                water_z = water_z + z
                            elseif attrs.material == df.tiletype_material.TREE then
                                tree_count = tree_count + 1
                            elseif attrs.material == df.tiletype_material.SOIL or
                                   attrs.material == df.tiletype_material.GRASS_LIGHT or
                                   attrs.material == df.tiletype_material.GRASS_DARK then
                                soil_surface = soil_surface + 1
                            end
                        end
                        break
                    end
                end
            end
        end
    end

    return {
        map_size = {x = mx, y = my, z = mz},
        fort_centroid = centroid,
        wagon_pos = wagon_pos,
        active_z_levels = util.arr(active_z),
        surface_z_range = (surface_z_min <= surface_z_max) and {min = surface_z_min, max = surface_z_max} or nil,
        sampled_surface = {
            grid_step = step,
            tree_hits = tree_count,
            soil_grass_hits = soil_surface,
            water_hits = water_tiles,
            water_centroid = (water_tiles > 0) and {
                x = math.floor(water_x / water_tiles),
                y = math.floor(water_y / water_tiles),
                z = math.floor(water_z / water_tiles),
            } or nil,
        },
    }
end

function geology(params)
    local mx, my, mz = dfhack.maps.getTileSize()
    local cx = util.opt_int(params, 'x', math.floor(mx / 2))
    local cy = util.opt_int(params, 'y', math.floor(my / 2))
    local radius = math.min(util.opt_int(params, 'radius', 16), 32)
    local z_span = util.opt_int(params, 'z_span', 20)

    -- Center z around fort centroid if not provided
    local cz = params.z
    if cz == nil then
        local cits = dfhack.units.getCitizens(false, true)
        if #cits > 0 then
            local _, _, uz = dfhack.units.getPosition(cits[1])
            cz = uz
        else
            cz = math.floor(mz / 2)
        end
    else
        cz = util.req_int(params, 'z')
    end

    local x1 = math.max(1, cx - radius)
    local x2 = math.min(mx - 2, cx + radius)
    local y1 = math.max(1, cy - radius)
    local y2 = math.min(my - 2, cy + radius)
    local z1 = math.max(0, cz - z_span)
    local z2 = math.min(mz - 1, cz + 5)

    local layers = {}
    for z = z2, z1, -1 do
        local stats = {
            z = z,
            open = 0,
            floor_soil = 0,
            floor_stone = 0,
            wall_soil = 0,
            wall_stone = 0,
            water = 0,
            magma = 0,
            light_aquifer = 0,
            heavy_aquifer = 0,
            hidden = 0,
            subterranean_soil_floor = 0,
            trees = 0,
        }
        for x = x1, x2, 2 do
            for y = y1, y2, 2 do
                local pos = xyz2pos(x, y, z)
                local flags = dfhack.maps.getTileFlags(pos)
                if flags then
                    if flags.hidden then
                        stats.hidden = stats.hidden + 1
                    else
                        if dfhack.maps.isTileHeavyAquifer(pos) then
                            stats.heavy_aquifer = stats.heavy_aquifer + 1
                        elseif dfhack.maps.isTileAquifer(pos) then
                            stats.light_aquifer = stats.light_aquifer + 1
                        end
                        if flags.flow_size > 0 then
                            if flags.liquid_type == df.tile_liquid.Magma or flags.liquid_type == true then
                                stats.magma = stats.magma + 1
                            else
                                stats.water = stats.water + 1
                            end
                        end
                        local tt = dfhack.maps.getTileType(pos)
                        local attrs = df.tiletype.attrs[tt]
                        local sh = attrs.shape
                        local mt = attrs.material
                        local is_soil = (mt == df.tiletype_material.SOIL or
                                         mt == df.tiletype_material.GRASS_LIGHT or
                                         mt == df.tiletype_material.GRASS_DARK or
                                         mt == df.tiletype_material.GRASS_DRY or
                                         mt == df.tiletype_material.GRASS_DEAD)
                        if sh == df.tiletype_shape.EMPTY then
                            stats.open = stats.open + 1
                        elseif mt == df.tiletype_material.TREE then
                            stats.trees = stats.trees + 1
                        elseif sh == df.tiletype_shape.WALL or sh == df.tiletype_shape.PILLAR then
                            if is_soil then stats.wall_soil = stats.wall_soil + 1
                            else stats.wall_stone = stats.wall_stone + 1 end
                        else
                            if is_soil then
                                stats.floor_soil = stats.floor_soil + 1
                                if flags.subterranean then
                                    stats.subterranean_soil_floor = stats.subterranean_soil_floor + 1
                                end
                            else
                                stats.floor_stone = stats.floor_stone + 1
                            end
                        end
                    end
                end
            end
        end
        -- Only include non-empty-sky layers
        local non_open = stats.floor_soil + stats.floor_stone + stats.wall_soil + stats.wall_stone +
                         stats.water + stats.magma + stats.hidden + stats.trees
        if non_open > 0 then
            table.insert(layers, stats)
        end
    end

    -- Scan ONLY genuinely visible ore tiles (strict tile-by-tile Fog-of-War check)
    local ores = {}
    for _, block in ipairs(df.global.world.map.map_blocks) do
        local bz = block.map_pos.z
        if bz >= z1 and bz <= z2 then
            for _, bev in ipairs(block.block_events) do
                if bev:getType() == df.block_square_event_type.mineral then
                    local inorg = df.inorganic_raw.find(bev.inorganic_mat)
                    if inorg and inorg.flags.METAL_ORE then
                        local vis_x, vis_y = nil, nil
                        for dy = 0, 15 do
                            local row_bits = bev.tile_bitmask.bits[dy]
                            if row_bits ~= 0 then
                                for dx = 0, 15 do
                                    if (row_bits & (1 << dx)) ~= 0 and not block.designation[dx][dy].hidden then
                                        vis_x = block.map_pos.x + dx
                                        vis_y = block.map_pos.y + dy
                                        break
                                    end
                                end
                            end
                            if vis_x then break end
                        end
                        if vis_x then
                            local key = inorg.id .. '@z' .. bz
                            if not ores[key] then
                                ores[key] = {
                                    ore = inorg.id,
                                    z = bz,
                                    sample_pos = {x = vis_x, y = vis_y, z = bz},
                                    blocks = 0,
                                }
                            end
                            ores[key].blocks = ores[key].blocks + 1
                        end
                    end
                end
            end
        end
    end
    local ore_list = {}
    for _, v in pairs(ores) do table.insert(ore_list, v) end
    table.sort(ore_list, function(a, b) return a.z > b.z end)

    return {
        sampled_box = {x1 = x1, y1 = y1, x2 = x2, y2 = y2, z1 = z1, z2 = z2},
        layers = util.arr(layers),
        visible_ores = util.arr(ore_list),
    }
end

function slice(params)
    local mx, my, mz = dfhack.maps.getTileSize()
    local z = util.req_int(params, 'z')
    if z < 0 or z >= mz then
        util.fail('INVALID_ARG', ('z=%d out of bounds [0,%d)'):format(z, mz))
    end

    local x1, y1, x2, y2
    if params.x1 ~= nil and params.y1 ~= nil then
        x1 = util.req_int(params, 'x1')
        y1 = util.req_int(params, 'y1')
        x2 = util.opt_int(params, 'x2', x1 + 40)
        y2 = util.opt_int(params, 'y2', y1 + 25)
    else
        local cx = util.opt_int(params, 'cx', math.floor(mx / 2))
        local cy = util.opt_int(params, 'cy', math.floor(my / 2))
        local w = math.min(util.opt_int(params, 'w', 50), 100)
        local h = math.min(util.opt_int(params, 'h', 30), 100)
        x1 = math.max(0, cx - math.floor(w / 2))
        y1 = math.max(0, cy - math.floor(h / 2))
        x2 = math.min(mx - 1, x1 + w - 1)
        y2 = math.min(my - 1, y1 + h - 1)
    end
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    if (x2 - x1 + 1) > 100 or (y2 - y1 + 1) > 100 then
        util.fail('INVALID_ARG', 'Slice max dimensions are 100x100')
    end

    -- Overlay lookup tables for buildings & units on this z-level
    local bld_char = {}
    local blds_in_box = {}
    for _, b in ipairs(df.global.world.buildings.all) do
        if b.z == z and b.x2 >= x1 and b.x1 <= x2 and b.y2 >= y1 and b.y1 <= y2 then
            local bt = b:getType()
            local ch = nil
            if bt == df.building_type.Workshop or bt == df.building_type.Furnace then ch = 'W'
            elseif bt == df.building_type.Stockpile then ch = 'S'
            elseif bt == df.building_type.FarmPlot then ch = 'P'
            elseif bt == df.building_type.TradeDepot then ch = 'D'
            elseif bt == df.building_type.Wagon then ch = 'G'
            elseif bt == df.building_type.Door then ch = '+'
            elseif bt == df.building_type.Bed or bt == df.building_type.Table or
                   bt == df.building_type.Chair or bt == df.building_type.Coffin then ch = 'n'
            end
            if ch then
                for bx = math.max(x1, b.x1), math.min(x2, b.x2) do
                    for by = math.max(y1, b.y1), math.min(y2, b.y2) do
                        bld_char[by .. ':' .. bx] = ch
                    end
                end
                table.insert(blds_in_box, {
                    id = b.id,
                    type = df.building_type[bt] or tostring(bt),
                    x1 = b.x1, y1 = b.y1, x2 = b.x2, y2 = b.y2,
                })
            end
        end
    end

    local unit_char = {}
    local units_in_box = {}
    for _, u in ipairs(df.global.world.units.active) do
        if not dfhack.units.isDead(u) and util.unit_visible(u) then
            local ux, uy, uz = dfhack.units.getPosition(u)
            if uz == z and ux >= x1 and ux <= x2 and uy >= y1 and uy <= y2 then
                local ch = dfhack.units.isDanger(u) and '!'
                    or (dfhack.units.isCitizen(u) and '@' or 'a')
                unit_char[uy .. ':' .. ux] = ch
                table.insert(units_in_box, {
                    id = u.id,
                    symbol = ch,
                    name = util.visible_unit_name(u),
                    x = ux, y = uy,
                })
            end
        end
    end

    local rows = {}
    for y = y1, y2 do
        local chars = {}
        for x = x1, x2 do
            local key = y .. ':' .. x
            local c = unit_char[key] or bld_char[key] or classify_tile_char(xyz2pos(x, y, z))
            chars[#chars + 1] = c
        end
        rows[#rows + 1] = table.concat(chars)
    end

    return {
        z = z,
        box = {x1 = x1, y1 = y1, x2 = x2, y2 = y2},
        legend = '? hidden | # stone wall | , soil wall | . floor | = const wall | + door/const floor | r ramp | v ramp top | < > X stairs | T tree | " shrub | ~ water | % magma | * dig | W workshop | S stockpile | P farm | D depot | G wagon | n furniture | @ dwarf | a animal | ! hostile',
        rows = util.arr(rows),
        buildings = util.arr(blds_in_box),
        units = util.arr(units_in_box),
    }
end

function pathable(params)
    local p1 = util.req_pos(params, 'from')
    local p2 = util.req_pos(params, 'to')
    local g1 = dfhack.maps.getWalkableGroup(p1)
    local g2 = dfhack.maps.getWalkableGroup(p2)
    return {
        from = util.pos_tbl(p1),
        to = util.pos_tbl(p2),
        can_walk = dfhack.maps.canWalkBetween(p1, p2),
        group_from = g1,
        group_to = g2,
        note = 'Walkable groups refresh when simulation is unpaused.',
    }
end
