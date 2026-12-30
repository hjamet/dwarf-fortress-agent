-- Shared utilities for df_agent_bridge modules.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/util cannot be called directly')
end

local SEASONS = {
    [0] = 'Spring',
    [1] = 'Summer',
    [2] = 'Autumn',
    [3] = 'Winter',
}

function fail(code, msg)
    error('DFAGENT_ERR:' .. tostring(code) .. ':' .. tostring(msg), 0)
end

local function is_valid_utf8(s)
    local i, len = 1, #s
    while i <= len do
        local b1 = s:byte(i)
        if b1 < 0x80 then
            i = i + 1
        elseif b1 >= 0xC2 and b1 <= 0xDF then
            local b2 = s:byte(i + 1)
            if not b2 or b2 < 0x80 or b2 > 0xBF then return false end
            i = i + 2
        elseif b1 >= 0xE0 and b1 <= 0xEF then
            local b2, b3 = s:byte(i + 1, i + 2)
            if not b2 or not b3 or b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF then return false end
            if (b1 == 0xE0 and b2 < 0xA0) or (b1 == 0xED and b2 >= 0xA0) then return false end
            i = i + 3
        elseif b1 >= 0xF0 and b1 <= 0xF4 then
            local b2, b3, b4 = s:byte(i + 1, i + 3)
            if not b2 or not b3 or not b4 or b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF or b4 < 0x80 or b4 > 0xBF then return false end
            if (b1 == 0xF0 and b2 < 0x90) or (b1 == 0xF4 and b2 >= 0x90) then return false end
            i = i + 4
        else
            return false
        end
    end
    return true
end

function utf8(s)
    if s == nil then return '' end
    local str = tostring(s)
    -- Idempotent: if already valid UTF-8 (all CP437 accented letters are 0x80..0xA5 < 0xC2),
    -- never double-convert through dfhack.df2utf.
    if is_valid_utf8(str) then
        return str
    end
    -- Preserve ASCII control whitespace (\n, \r, \t) before DF CP437 conversion
    local parts = {}
    local i = 1
    local len = #str
    while i <= len do
        local ch = str:sub(i, i)
        if ch == '\n' or ch == '\r' or ch == '\t' then
            parts[#parts + 1] = ch
            i = i + 1
        else
            local next_ctrl = str:find('[\n\r\t]', i) or (len + 1)
            local seg = str:sub(i, next_ctrl - 1)
            local ok, converted = pcall(dfhack.df2utf, seg)
            parts[#parts + 1] = (ok and converted) and converted or seg
            i = next_ctrl
        end
    end
    return table.concat(parts)
end

-- Convert UTF-8 string (French accents, Dwarven diacritics) into DF's native CP437 encoding.
function df_str(s)
    if s == nil then return '' end
    local str = tostring(s)
    local ok, converted = pcall(dfhack.utf2df, str)
    if ok and converted then
        return converted
    end
    return str
end

-- Fair-play guard: returns true if a unit currently assumes a disguised/fake identity
-- (e.g. vampire, spy, or covert agent), so callers never leak hidden historical figure secrets.
function is_disguised_unit(unit)
    if not unit then return false end
    local ok, ident = pcall(dfhack.units.getIdentity, unit)
    return ok and ident ~= nil
end

function require_fort()
    if not dfhack.isWorldLoaded() then
        fail('NO_WORLD', 'No world is currently loaded in Dwarf Fortress')
    end
    if not dfhack.isMapLoaded() or not dfhack.world.isFortressMode() then
        fail('NO_FORT', 'No Fortress Mode map is currently loaded (focus: ' ..
            table.concat(dfhack.gui.getCurFocus(true) or {}, ',') .. ')')
    end
end

function req_str(params, key)
    local v = params[key]
    if type(v) ~= 'string' or #v == 0 then
        fail('INVALID_ARG', ('Missing or empty string parameter "%s"'):format(key))
    end
    return v
end

function req_int(params, key)
    local v = tonumber(params[key])
    if not v or math.floor(v) ~= v then
        fail('INVALID_ARG', ('Missing or invalid integer parameter "%s"'):format(key))
    end
    return math.floor(v)
end

function opt_int(params, key, default_val)
    if params[key] == nil then return default_val end
    return req_int(params, key)
end

function req_pos(params, key)
    local p = key and params[key] or params
    if type(p) ~= 'table' then
        fail('INVALID_ARG', ('Missing position table "%s"'):format(tostring(key or 'pos')))
    end
    local x = tonumber(p.x)
    local y = tonumber(p.y)
    local z = tonumber(p.z)
    if not x or not y or not z then
        fail('INVALID_ARG', 'Position requires integer x, y, z')
    end
    local pos = xyz2pos(math.floor(x), math.floor(y), math.floor(z))
    if not dfhack.maps.isValidTilePos(pos) then
        local mx, my, mz = dfhack.maps.getTileSize()
        fail('INVALID_ARG', ('Position (%d,%d,%d) is out of map bounds (%d,%d,%d)'):format(
            pos.x, pos.y, pos.z, mx, my, mz))
    end
    return pos
end

function req_box(params)
    local x1 = req_int(params, 'x1')
    local y1 = req_int(params, 'y1')
    local z1 = req_int(params, 'z1')
    local x2 = opt_int(params, 'x2', x1)
    local y2 = opt_int(params, 'y2', y1)
    local z2 = opt_int(params, 'z2', z1)
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    if z1 > z2 then z1, z2 = z2, z1 end
    local mx, my, mz = dfhack.maps.getTileSize()
    if x1 < 0 or y1 < 0 or z1 < 0 or x2 >= mx or y2 >= my or z2 >= mz then
        fail('INVALID_ARG', ('Box (%d,%d,%d)-(%d,%d,%d) out of bounds (%d,%d,%d)'):format(
            x1, y1, z1, x2, y2, z2, mx, my, mz))
    end
    return x1, y1, z1, x2, y2, z2
end

function pos_tbl(pos)
    if not pos or pos.x < 0 then return nil end
    return {x = pos.x, y = pos.y, z = pos.z}
end

-- Strict Fair-Play Fog-of-War: NEVER expose hidden tiles, ambushers, or unseen units.
function tile_visible(pos)
    local flags = dfhack.maps.getTileFlags(pos)
    if not flags then return false end
    return not flags.hidden
end

function unit_visible(unit)
    if not unit then return false end
    if unit.flags1.hidden_in_ambush or dfhack.units.isHidden(unit) then
        return false
    end
    local pos = xyz2pos(dfhack.units.getPosition(unit))
    if not dfhack.maps.isValidTilePos(pos) then return false end
    return tile_visible(pos)
end

-- Fair-play visible threat detector: DFHack's isDanger() skips own-civ citizens even when
-- they visibly transform into a werebeast (NIGHT_CREATURE_*) or go Berserk. Inspects ONLY
-- publicly visible race/mood, never hidden curses or syndromes.
function is_visible_threat(unit)
    if not unit then return false end
    if dfhack.units.isDanger(unit) then return true end
    if unit.mood == df.mood_type.Berserk then return true end
    local race_raw = df.creature_raw.find(unit.race)
    if race_raw and race_raw.creature_id and race_raw.creature_id:sub(1, 15) == 'NIGHT_CREATURE_' then
        return true
    end
    return false
end

-- Respect disguised identities (vampires/spies): use DF's visible name only.
function visible_unit_name(unit)
    local ok, vname = pcall(dfhack.units.getVisibleName, unit)
    if ok and vname and vname.has_name then
        return utf8(dfhack.translation.translateName(vname, false))
    end
    return utf8(dfhack.units.getReadableName(unit))
end

function meta_snapshot(params)
    local map_loaded = dfhack.isMapLoaded()
    local meta = {
        world_loaded = dfhack.isWorldLoaded(),
        map_loaded = map_loaded,
        fortress_mode = map_loaded and dfhack.world.isFortressMode() or false,
        fair_play = 'strict_fog_of_war',
    }
    if map_loaded then
        local season_idx = df.global.cur_season
        meta.year = dfhack.world.ReadCurrentYear()
        meta.season = SEASONS[season_idx] or tostring(season_idx)
        meta.month = dfhack.world.ReadCurrentMonth() + 1
        meta.day = dfhack.world.ReadCurrentDay()
        meta.year_tick = df.global.cur_year_tick
        meta.frame_counter = dfhack.world.ReadCurrentTick()
        meta.paused = dfhack.world.ReadPauseState()
    end
    return meta
end

local ARRAY_MT = {__json_array = true}

function arr(t)
    t = t or {}
    return setmetatable(t, ARRAY_MT)
end

function json_safe(val, depth)
    depth = depth or 0
    if depth > 12 then return tostring(val) end
    local t = type(val)
    if val == nil or t == 'boolean' then
        return val
    elseif t == 'number' then
        if val ~= val or val == math.huge or val == -math.huge then
            return nil
        end
        local int_val = math.tointeger(val)
        if int_val ~= nil then
            return int_val
        end
        return val
    elseif t == 'string' then
        return utf8(val)
    elseif t == 'table' then
        local mt = getmetatable(val)
        local out = {}
        local is_arr = true
        local max_i = 0
        local count = 0
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= 'number' or k < 1 or math.floor(k) ~= k then
                is_arr = false
                break
            end
            if k > max_i then max_i = k end
        end
        if count == 0 and mt and mt.__json_array then
            return setmetatable(out, ARRAY_MT)
        end
        if is_arr and count > 0 then
            for i = 1, max_i do
                out[i] = json_safe(val[i], depth + 1)
            end
            return setmetatable(out, ARRAY_MT)
        else
            for k, v in pairs(val) do
                out[tostring(k)] = json_safe(v, depth + 1)
            end
            return out
        end
    else
        return utf8(tostring(val))
    end
end

local ESCAPE_MAP = {
    ['\\'] = '\\\\',
    ['"'] = '\\"',
    ['\b'] = '\\b',
    ['\f'] = '\\f',
    ['\n'] = '\\n',
    ['\r'] = '\\r',
    ['\t'] = '\\t',
}

local function encode_json_str(s)
    return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
        return ESCAPE_MAP[c] or string.format('\\u%04x', c:byte())
    end) .. '"'
end

-- Locale-independent RFC 8259 JSON encoder: immune to non-English LC_NUMERIC decimal commas.
function encode_json(val)
    local t = type(val)
    if val == nil then
        return 'null'
    elseif t == 'boolean' then
        return val and 'true' or 'false'
    elseif t == 'number' then
        if val ~= val or val == math.huge or val == -math.huge then
            return 'null'
        end
        local iv = math.tointeger(val)
        if iv ~= nil then
            return string.format('%d', iv)
        end
        return (string.format('%.15g', val):gsub(',', '.'))
    elseif t == 'string' then
        return encode_json_str(val)
    elseif t == 'table' then
        local max_i = 0
        local count = 0
        local is_arr = true
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= 'number' or k < 1 or math.floor(k) ~= k then
                is_arr = false
            elseif k > max_i then
                max_i = k
            end
        end
        if is_arr and count > 0 and max_i == count then
            local parts = {}
            for i = 1, max_i do
                parts[i] = encode_json(val[i])
            end
            return '[' .. table.concat(parts, ',') .. ']'
        elseif count == 0 then
            local mt = getmetatable(val)
            if mt and mt.__json_array then
                return '[]'
            end
            return '{}'
        else
            local keys = {}
            for k in pairs(val) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            local parts = {}
            for i, k in ipairs(keys) do
                parts[i] = encode_json_str(tostring(k)) .. ':' .. encode_json(val[k])
            end
            return '{' .. table.concat(parts, ',') .. '}'
        end
    else
        return encode_json_str(tostring(val))
    end
end

function readable_name(name, english)
    if not name or not name.has_name then return '' end
    return utf8(dfhack.translation.translateName(name, english and true or false))
end

function resolve_unit(unit_id)
    local u = df.unit.find(unit_id)
    if not u then
        fail('NOT_FOUND', ('Unit #%d not found'):format(unit_id))
    end
    return u
end

function resolve_building(bld_id)
    local b = df.building.find(bld_id)
    if not b then
        fail('NOT_FOUND', ('Building #%d not found'):format(bld_id))
    end
    return b
end
