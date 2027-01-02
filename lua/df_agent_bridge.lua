-- Unified JSON/RPC bridge for the Dwarf Fortress Steam Edition Autonomous Agent.
-- Registered via dfhack-config/script-paths.txt and called via DFHack TCP RPC
-- (RunCommand ID 1), dfhack-run.exe, or the in-game DFHack console.
--
-- Usage:
--   df_agent_bridge <action> [json_params]

local json = require('json')

local START_MARKER = '<<<DFAGENT_JSON>>>'
local END_MARKER = '<<<END_DFAGENT_JSON>>>'

local function load_modules()
    return {
        util = reqscript('internal/df_agent/util'),
        obs_status = reqscript('internal/df_agent/obs_status'),
        obs_units = reqscript('internal/df_agent/obs_units'),
        obs_economy = reqscript('internal/df_agent/obs_economy'),
        obs_terrain = reqscript('internal/df_agent/obs_terrain'),
        act_sim = reqscript('internal/df_agent/act_sim'),
        act_build = reqscript('internal/df_agent/act_build'),
        act_zones = reqscript('internal/df_agent/act_zones'),
        act_mgmt = reqscript('internal/df_agent/act_mgmt'),
        act_military = reqscript('internal/df_agent/act_military'),
        act_military_ext = reqscript('internal/df_agent/act_military_ext'),
        act_econ_ext = reqscript('internal/df_agent/act_econ_ext'),
        act_society_ext = reqscript('internal/df_agent/act_society_ext'),
        act_trade = reqscript('internal/df_agent/act_trade'),
        act_gov = reqscript('internal/df_agent/act_gov'),
    }
end

local function emit(envelope, util_mod)
    local encode = (util_mod and util_mod.encode_json) or function(v) return json.encode(v, {pretty = false}) end
    local ok, encoded = pcall(encode, envelope)
    if not ok then
        encoded = encode({
            ok = false,
            action = tostring(envelope.action or 'unknown'),
            error_code = 'LUA_ERROR',
            error = 'Failed to JSON-encode bridge response: ' .. tostring(encoded),
        })
    end
    print('\n' .. START_MARKER .. '\n' .. encoded .. '\n' .. END_MARKER)
end

local function extract_error_code(err_str)
    local code, rest = tostring(err_str):match('DFAGENT_ERR:([A-Z_]+):(.*)')
    if code then
        return code, rest
    end
    return 'LUA_ERROR', tostring(err_str)
end

local args = {...}
local action = args[1] or 'status'
local raw_params = args[2]

local params = {}
if raw_params and #raw_params > 0 then
    local ok, decoded = pcall(json.decode, raw_params)
    if not ok or type(decoded) ~= 'table' then
        emit({
            ok = false,
            action = action,
            error_code = 'INVALID_ARG',
            error = 'Failed to decode JSON params: ' .. tostring(decoded),
        })
        return
    end
    params = decoded
end

local mods = load_modules()
local util = mods.util

local FORBIDDEN_CHEAT_COMMANDS = {
    reveal = true, unreveal = true, revtoggle = true, revflood = true, revforget = true,
    ['dig-now'] = true, ['build-now'] = true, fastdwarf = true, createitem = true,
    spawnunit = true, teleport = true, ['full-heal'] = true, rejuvenate = true,
    cursecheck = true, showmood = true, prospector = true, ['locate-ore'] = true,
    liquids = true, tiletypes = true, changevein = true, changelayer = true,
    changeitem = true, superdwarf = true, exterminate = true, slayrace = true,
    autodump = true, ['modtools/create-unit'] = true, ['modtools/create-item'] = true,
    ['force'] = true, ['work-now'] = true, timestream = true,
}

local function check_fair_play_command(command)
    local key = tostring(command or ''):lower():match('^%s*(%S+)') or ''
    if FORBIDDEN_CHEAT_COMMANDS[key] then
        util.fail('FAIR_PLAY_VIOLATION',
            ('Command "%s" is forbidden under strict fair-play rules (native gameplay actions only).'):format(key))
    end
end

local handlers
handlers = {
    -- Observation (works anywhere / fort-mode)
    status = {fn = mods.obs_status.status, require_fort = false},
    feed = {fn = mods.obs_status.feed, require_fort = true},
    combat_log = {fn = mods.obs_status.combat_log, require_fort = true},
    alerts = {fn = mods.obs_status.alerts, require_fort = true},
    units = {fn = mods.obs_units.units, require_fort = true},
    unit_detail = {fn = mods.obs_units.unit_detail, require_fort = true},
    lore = {fn = mods.obs_units.lore, require_fort = true},
    threats = {fn = mods.obs_units.threats, require_fort = true},
    moods = {fn = mods.obs_units.moods, require_fort = true},
    stocks = {fn = mods.obs_economy.stocks, require_fort = true},
    fort = {fn = mods.obs_economy.fort, require_fort = true},
    map_overview = {fn = mods.obs_terrain.map_overview, require_fort = true},
    geology = {fn = mods.obs_terrain.geology, require_fort = true},
    slice = {fn = mods.obs_terrain.slice, require_fort = true},
    pathable = {fn = mods.obs_terrain.pathable, require_fort = true},

    -- Simulation & Spectator
    pause = {fn = mods.act_sim.pause, require_fort = true},
    unpause = {fn = mods.act_sim.unpause, require_fort = true},
    run_ticks = {fn = mods.act_sim.run_ticks, require_fort = true},
    camera = {fn = mods.act_sim.camera, require_fort = true},
    follow = {fn = mods.act_sim.follow, require_fort = true},
    spectate = {fn = mods.act_sim.spectate, require_fort = true},
    setfps = {fn = mods.act_sim.setfps, require_fort = false},
    save = {fn = mods.act_sim.save, require_fort = true},
    pause_alerts = {fn = mods.act_sim.pause_alerts, require_fort = false},

    -- Digging, Blueprints & Construction
    dig = {fn = mods.act_build.dig, require_fort = true},
    cancel_dig = {fn = mods.act_build.cancel_dig, require_fort = true},
    blueprint = {fn = mods.act_build.blueprint, require_fort = true},
    build = {fn = mods.act_build.build, require_fort = true},
    carve_track = {fn = mods.act_build.carve_track, require_fort = true},
    set_farm = {fn = mods.act_build.set_farm, require_fort = true},
    deconstruct = {fn = mods.act_build.deconstruct, require_fort = true},
    display_assign = {fn = mods.act_build.display_assign, require_fort = true},

    -- Stockpiles, Zones & Pastures
    stockpile = {fn = mods.act_zones.stockpile, require_fort = true},
    stockpile_config = {fn = mods.act_zones.stockpile_config, require_fort = true},
    zone = {fn = mods.act_zones.zone, require_fort = true},
    assign_pasture = {fn = mods.act_zones.assign_pasture, require_fort = true},
    assign_zone = {fn = mods.act_zones.assign_zone, require_fort = true},
    rename = {fn = mods.act_zones.rename, require_fort = true},
    dwarf_words = {fn = mods.act_zones.dwarf_words, require_fort = false},

    -- Work Orders, Nobles, Levers & DFHack Helpers
    order_add = {fn = mods.act_mgmt.order_add, require_fort = true},
    order_import = {fn = mods.act_mgmt.order_import, require_fort = true},
    order_cancel = {fn = mods.act_mgmt.order_cancel, require_fort = true},
    work_detail = {fn = mods.act_mgmt.work_detail, require_fort = true},
    workshop_job = {fn = mods.act_mgmt.workshop_job, require_fort = true},
    appoint_noble = {fn = mods.act_mgmt.appoint_noble, require_fort = true},
    pull_lever = {fn = mods.act_mgmt.pull_lever, require_fort = true},
    automation = {fn = mods.act_mgmt.automation, require_fort = true},
    link_lever = {fn = mods.act_mgmt.link_lever, require_fort = true},
    building_config = {fn = mods.act_mgmt.building_config, require_fort = true},
    animal_train = {fn = mods.act_mgmt.animal_train, require_fort = true},
    minecart_route = {fn = mods.act_mgmt.minecart_route, require_fort = true},

    -- Military, Burrows, Patrols & Off-Map Expeditions
    burrow_box = {fn = mods.act_military.burrow_box, require_fort = true},
    civ_alert = {fn = mods.act_military.civ_alert, require_fort = true},
    squad_create = {fn = mods.act_military.squad_create, require_fort = true},
    squad_assign = {fn = mods.act_military.squad_assign, require_fort = true},
    squad_order = {fn = mods.act_military.squad_order, require_fort = true},
    patrol_route = {fn = mods.act_military.patrol_route, require_fort = true},
    squad_mission = {fn = mods.act_military.squad_mission, require_fort = true},
    world_sites = {fn = mods.act_military.world_sites, require_fort = true},

    -- Trade Depot & Caravans (100% fair-play native hauling & broker)
    trade_status = {fn = mods.act_trade.trade_status, require_fort = true},
    trade_broker = {fn = mods.act_trade.trade_broker, require_fort = true},
    trade_bring = {fn = mods.act_trade.trade_bring, require_fort = true},
    trade_execute = {fn = mods.act_trade.trade_execute, require_fort = true},

    -- Governance: Petitions, Diplomacy, Nobles/Mandates & Justice
    petitions = {fn = mods.act_gov.petitions, require_fort = true},
    diplomacy = {fn = mods.act_gov.diplomacy, require_fort = true},
    nobles = {fn = mods.act_gov.nobles, require_fort = true},
    justice = {fn = mods.act_gov.justice, require_fort = true},

    -- Extended Military, Barracks, Uniforms, Schedules, Ammo, Siege & Defense (act_military_ext)
    barracks_assign = {fn = mods.act_military_ext.barracks_assign, require_fort = true},
    squad_uniform = {fn = mods.act_military_ext.squad_uniform, require_fort = true},
    squad_ammo = {fn = mods.act_military_ext.squad_ammo, require_fort = true},
    squad_schedule = {fn = mods.act_military_ext.squad_schedule, require_fort = true},
    squad_set_leader = {fn = mods.act_military_ext.squad_set_leader, require_fort = true},
    squad_disband = {fn = mods.act_military_ext.squad_disband, require_fort = true},
    archery_target_config = {fn = mods.act_military_ext.archery_target_config, require_fort = true},
    siege_link = {fn = mods.act_military_ext.siege_link, require_fort = true},
    burrow_manage = {fn = mods.act_military_ext.burrow_manage, require_fort = true},
    door_lock = {fn = mods.act_military_ext.door_lock, require_fort = true},
    war_animal_assign = {fn = mods.act_military_ext.war_animal_assign, require_fort = true},
    military_overview = {fn = mods.act_military_ext.military_overview, require_fort = true},

    -- Extended Economy, Standing Orders, Workshops, Stockpiles, Kitchen, Stone, Items, Livestock & Power (act_econ_ext)
    standing_orders = {fn = mods.act_econ_ext.standing_orders, require_fort = true},
    workshop_config = {fn = mods.act_econ_ext.workshop_config, require_fort = true},
    workshop_jobs = {fn = mods.act_econ_ext.workshop_jobs, require_fort = true},
    stockpile_link = {fn = mods.act_econ_ext.stockpile_link, require_fort = true},
    stockpile_filter = {fn = mods.act_econ_ext.stockpile_filter, require_fort = true},
    kitchen_config = {fn = mods.act_econ_ext.kitchen_config, require_fort = true},
    stone_config = {fn = mods.act_econ_ext.stone_config, require_fort = true},
    item_action = {fn = mods.act_econ_ext.item_action, require_fort = true},
    animal_action = {fn = mods.act_econ_ext.animal_action, require_fort = true},
    power_status = {fn = mods.act_econ_ext.power_status, require_fort = true},
    machine_control = {fn = mods.act_econ_ext.machine_control, require_fort = true},
    order_config = {fn = mods.act_econ_ext.order_config, require_fort = true},
    bookkeeper_config = {fn = mods.act_econ_ext.bookkeeper_config, require_fort = true},
    cage_assign = {fn = mods.act_econ_ext.cage_assign, require_fort = true},

    -- Extended Society, Locations, Occupations, Pits/Ponds, Zones, Healthcare & Justice/Diplomacy (act_society_ext)
    location_config = {fn = mods.act_society_ext.location_config, require_fort = true},
    assign_pit = {fn = mods.act_society_ext.assign_pit, require_fort = true},
    zone_config = {fn = mods.act_society_ext.zone_config, require_fort = true},
    hospital_status = {fn = mods.act_society_ext.hospital_status, require_fort = true},
    justice_ext = {fn = mods.act_society_ext.justice_ext, require_fort = true},
    diplomacy_ext = {fn = mods.act_society_ext.diplomacy_ext, require_fort = true},

    -- Escape Hatches & Live Reload
    lua = {
        require_fort = false,
        fn = function(p)
            local code = util.req_str(p, 'code')
            local chunk, err = load('return ' .. code, 'df_agent_lua')
            if not chunk then
                chunk, err = load(code, 'df_agent_lua')
            end
            if not chunk then
                util.fail('INVALID_ARG', 'Lua compile error: ' .. tostring(err))
            end
            local result = chunk()
            return {result = util.json_safe(result)}
        end,
    },
    cmd = {
        require_fort = false,
        fn = function(p)
            local command = util.req_str(p, 'command')
            check_fair_play_command(command)
            local cmd_args = p.args or {}
            if type(cmd_args) ~= 'table' then
                util.fail('INVALID_ARG', 'args must be a JSON array of strings')
            end
            if command:lower() == 'enable' and cmd_args[1] then
                check_fair_play_command(cmd_args[1])
            end
            local call_args = {command}
            for _, a in ipairs(cmd_args) do
                table.insert(call_args, tostring(a))
            end
            local out, status = dfhack.run_command_silent(call_args)
            return {
                command = command,
                status = tostring(status),
                status_ok = (status == CR_OK),
                output = util.utf8(out or ''),
            }
        end,
    },
    reload = {
        require_fort = false,
        fn = function()
            require('script-manager').reload()
            return {reloaded = true}
        end,
    },
    actions = {
        require_fort = false,
        fn = function()
            local list = {}
            for k in pairs(handlers) do table.insert(list, k) end
            table.sort(list)
            return {actions = list}
        end,
    },
}

local entry = handlers[action]
if not entry then
    emit({
        ok = false,
        action = action,
        error_code = 'INVALID_ARG',
        error = 'Unknown bridge action: ' .. tostring(action),
    })
    return
end

local traceback_str = nil
local ok, result = xpcall(function()
    if entry.require_fort then
        util.require_fort()
    end
    return entry.fn(params)
end, function(err)
    traceback_str = debug.traceback(tostring(err), 2)
    return tostring(err)
end)

if ok then
    emit({
        ok = true,
        action = action,
        meta = util.meta_snapshot(params),
        data = util.json_safe(result),
    }, util)
else
    local code, msg = extract_error_code(result)
    emit({
        ok = false,
        action = action,
        meta = util.meta_snapshot(params),
        error_code = code,
        error = util.utf8(msg),
        traceback = util.utf8(traceback_str or ''),
    }, util)
end
