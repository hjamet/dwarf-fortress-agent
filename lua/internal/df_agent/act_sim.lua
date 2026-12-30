-- Simulation pacing, spectator camera, and save actions.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/act_sim cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local active_run_token = nil

function pause(params)
    if active_run_token then
        pcall(dfhack.timeout_active, active_run_token, nil)
        active_run_token = nil
    end
    dfhack.world.SetPauseState(true)
    return {paused = dfhack.world.ReadPauseState()}
end

function unpause(params)
    local dismissed = {}
    local popups = df.global.world.status.popups
    if popups and #popups > 0 then
        for i = #popups - 1, 0, -1 do
            local p = popups[i]
            table.insert(dismissed, util.utf8(p.text or ''))
            popups:erase(i)
            p:delete()
        end
    end
    dfhack.world.SetPauseState(false)
    return {
        paused = dfhack.world.ReadPauseState(),
        dismissed_popups = util.arr(dismissed),
    }
end

function run_ticks(params)
    local ticks = util.req_int(params, 'ticks')
    if ticks <= 0 or ticks > 403200 then
        util.fail('INVALID_ARG', 'ticks must be between 1 and 403200 (1 full DF year)')
    end
    if active_run_token then
        pcall(dfhack.timeout_active, active_run_token, nil)
        active_run_token = nil
    end
    local start_tick = dfhack.world.ReadCurrentTick()
    dfhack.world.SetPauseState(false)
    active_run_token = dfhack.timeout(ticks, 'ticks', function()
        active_run_token = nil
        if dfhack.isMapLoaded() then
            dfhack.world.SetPauseState(true)
        end
    end)
    return {
        started = true,
        start_tick = start_tick,
        target_tick = start_tick + ticks,
        ticks = ticks,
        paused = dfhack.world.ReadPauseState(),
    }
end

function camera(params)
    local pos = util.req_pos(params)
    local highlight = not not params.highlight
    -- Clear follow lock so the camera actually jumps to the target tile
    if params.keep_follow ~= true then
        df.global.plotinfo.follow_unit = -1
    end
    local ok = dfhack.gui.revealInDwarfmodeMap(pos, true, highlight)
    return {
        moved = ok,
        pos = util.pos_tbl(pos),
        window_z = df.global.window_z,
    }
end

function follow(params)
    if params.off == true or params.unit_id == -1 or params.unit_id == nil then
        df.global.plotinfo.follow_unit = -1
        return {following = false, unit_id = -1}
    end
    local uid = util.req_int(params, 'unit_id')
    local u = util.resolve_unit(uid)
    local pos = xyz2pos(dfhack.units.getPosition(u))
    df.global.plotinfo.follow_unit = u.id
    if dfhack.maps.isValidTilePos(pos) then
        dfhack.gui.revealInDwarfmodeMap(pos, true, false)
    end
    return {
        following = true,
        unit_id = u.id,
        name = util.utf8(dfhack.units.getReadableName(u)),
        pos = util.pos_tbl(pos),
    }
end

function spectate(params)
    local enable = params.enable
    if enable == nil then
        util.fail('INVALID_ARG', 'spectate requires boolean "enable"')
    end
    local cmd = enable and 'enable' or 'disable'
    local out, st = dfhack.run_command_silent(cmd, 'spectate')
    if params.auto_unpause ~= nil then
        dfhack.run_command_silent('spectate', 'set', 'auto-unpause', params.auto_unpause and 'true' or 'false')
    end
    if params.follow_seconds ~= nil then
        dfhack.run_command_silent('spectate', 'set', 'follow-seconds', tostring(util.req_int(params, 'follow_seconds')))
    end
    local ok_sp, sp = pcall(require, 'plugins.spectate')
    return {
        enabled = (ok_sp and sp and sp.isEnabled) and sp.isEnabled() or false,
        status_ok = (st == CR_OK),
        output = util.utf8(out or ''),
    }
end

function setfps(params)
    local cap = util.req_int(params, 'fps')
    if cap < 1 or cap > 1000 then
        util.fail('INVALID_ARG', 'fps must be between 1 and 1000')
    end
    df.global.enabler.fps = cap
    if df.global.enabler.gfps > 0 then
        df.global.enabler.fps_per_gfps = cap / df.global.enabler.gfps
    end
    return {
        fps_cap = df.global.enabler.fps,
        gfps_cap = df.global.enabler.gfps,
    }
end

function save(params)
    local out, st = dfhack.run_command_silent('quicksave')
    return {
        triggered = (st == CR_OK),
        status = tostring(st),
        output = util.utf8(out or ''),
    }
end

-- Strictly important, non-spammy fortress alerts that should trigger DF's native tick-0 auto-pause
-- (100% equivalent to checking "Pause on alert" in vanilla Settings -> Announcements; benign
-- chatter such as masterpieces, weather, births, cancellations, and wildlife combat stay unpaused).
local IMPORTANT_PAUSE_ANNOUNCEMENTS = {
    'AMBUSH_DEFENDER', 'AMBUSH_RESIDENT', 'AMBUSH_THIEF',
    'AMBUSH_THIEF_SUPPORT_SKULKING', 'AMBUSH_THIEF_SUPPORT_NATURE',
    'AMBUSH_THIEF_SUPPORT', 'AMBUSH_MISCHIEVOUS', 'AMBUSH_SNATCHER',
    'AMBUSH_SNATCHER_SUPPORT', 'AMBUSH_AMBUSHER_NATURE', 'AMBUSH_AMBUSHER',
    'AMBUSH_INJURED', 'AMBUSH_OTHER', 'AMBUSH_INCAPACITATED', 'BEAST_AMBUSH',
    'STRANGE_MOOD', 'BERSERK_CITIZEN', 'CITIZEN_LOST_TO_STRESS', 'POSSESSED_TANTRUM',
    'CITIZEN_DEATH', 'CITIZEN_SNATCHED', 'CITIZEN_MISSING',
    'CAVE_COLLAPSE', 'GHOST_ATTACK', 'BUILDING_TOPPLED_BY_GHOST', 'FOOD_WARNING',
    'CARAVAN_ARRIVAL', 'MERCHANTS_NEED_DEPOT', 'MERCHANT_WAGONS_BYPASSED',
    'DIPLOMAT_ARRIVAL', 'LIAISON_ARRIVAL', 'TRADE_DIPLOMAT_ARRIVAL',
    'D_MIGRANTS_ARRIVAL', 'MIGRANT_ARRIVAL',
}

local saved_default_pause_flags = nil

function pause_alerts(params)
    local preset = tostring(params.preset or 'status'):lower()
    if preset ~= 'status' and preset ~= 'important' and preset ~= 'default' then
        util.fail('INVALID_ARG', 'pause_alerts preset must be one of: status, important, default')
    end

    local aflags = df.global.d_init.announcements.flags
    if preset == 'important' then
        if not saved_default_pause_flags then
            saved_default_pause_flags = {}
            for _, name in ipairs(IMPORTANT_PAUSE_ANNOUNCEMENTS) do
                local idx = df.announcement_type[name]
                if idx and idx >= 0 and idx < #aflags then
                    saved_default_pause_flags[idx] = not not aflags[idx].PAUSE
                end
            end
        end
        for _, name in ipairs(IMPORTANT_PAUSE_ANNOUNCEMENTS) do
            local idx = df.announcement_type[name]
            if idx and idx >= 0 and idx < #aflags then
                aflags[idx].PAUSE = true
            end
        end
        -- Preserve native DF auto-pauses even when DFHack spectate is active
        dfhack.run_command_silent('spectate', 'set', 'auto-unpause', 'false')
    elseif preset == 'default' then
        for _, name in ipairs(IMPORTANT_PAUSE_ANNOUNCEMENTS) do
            local idx = df.announcement_type[name]
            if idx and idx >= 0 and idx < #aflags then
                if saved_default_pause_flags and saved_default_pause_flags[idx] ~= nil then
                    aflags[idx].PAUSE = saved_default_pause_flags[idx]
                else
                    aflags[idx].PAUSE = false
                end
            end
        end
    end

    local pause_enabled, mega_enabled = {}, {}
    for i = 0, #aflags - 1 do
        local fl = aflags[i]
        local nm = df.announcement_type[i] or tostring(i)
        if fl.PAUSE then table.insert(pause_enabled, nm) end
        if fl.DO_MEGA then table.insert(mega_enabled, nm) end
    end
    return {
        preset = preset,
        pause_count = #pause_enabled,
        do_mega_count = #mega_enabled,
        pause_enabled = util.arr(pause_enabled),
        do_mega_enabled = util.arr(mega_enabled),
    }
end
