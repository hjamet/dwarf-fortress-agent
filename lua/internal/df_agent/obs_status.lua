-- Status, paginated announcement/combat feed, and live crisis alerts.
--@ module = true

if not dfhack_flags.module then
    qerror('internal/df_agent/obs_status cannot be called directly')
end

local util = reqscript('internal/df_agent/util')

local WEATHER_NAMES = {
    [0] = 'Clear',
    [1] = 'Rain',
    [2] = 'Snow',
}

local function classify_announcement(atype_name, text)
    local n = tostring(atype_name or ''):upper()
    local low = tostring(text or ''):lower()
    if n == 'PET_DEATH' or n == 'PET_MISSING' then
        return 'pet_death'
    end
    if n == 'CITIZEN_DEATH' or n == 'CITIZEN_MISSING' or n == 'ADV_CREATURE_DEATH' or
       low:find('has been found dead') or low:find('struck down') or
       low:find('starved to death') or low:find('dehydration') then
        return 'death'
    end
    if n == 'BERSERK_CITIZEN' or n == 'CITIZEN_LOST_TO_STRESS' or n == 'POSSESSED_TANTRUM' or
       n == 'CITIZEN_TANTRUM' or low:find('stark raving mad') or low:find('gone berserk') or
       low:find('stricken by melancholy') or low:find('catatonic') then
        return 'insanity'
    end
    if n == 'CAVE_COLLAPSE' or low:find('has collapsed') then
        return 'disaster'
    end
    if n:find('GHOST') or low:find('risen and is acting out') then
        return 'ghost'
    end
    if n == 'FOOD_WARNING' then
        return 'shortage'
    end
    if n:find('COMBAT') or n:find('STRIKE') or n:find('DODGE') or n:find('BLOCK') or n:find('PARRY') or n:find('CANCEL_FIGHT') then
        return 'combat'
    end
    if n:find('MEGABEAST') or n:find('WEREBEAST') or n:find('FORGOTTEN') or n:find('TITAN') or n == 'DEITY_CURSE' or
       low:find('forgotten beast') or low:find('has come! a') then
        return 'megabeast'
    end
    if n:find('SIEGE') or n:find('AMBUSH') or n:find('INVAD') or n:find('THIEF') or n:find('SNATCH') or
       n == 'UNDEAD_ATTACK' or n == 'NIGHT_ATTACK_STARTS' or
       low:find('vile force') or low:find('ambush') then
        return 'invasion'
    end
    if n == 'MADE_ARTIFACT' or n == 'NAMED_ARTIFACT' then
        return 'artifact'
    end
    if n:find('MOOD') or n == 'ARTIFACT_BEGUN' or
       low:find('fey mood') or low:find('secretive mood') or low:find('possessed') or
       low:find('fell mood') or low:find('macabre') then
        return 'mood'
    end
    if n == 'FEATURE_DISCOVERY' or n == 'STRUCK_DEEP_METAL' or n:find('ENDGAME_EVENT') or
       low:find('discovered an expansive') or low:find('discovered a magma') then
        return 'discovery'
    end
    if n:find('MIGRANT') or low:find('migrants have arrived') then
        return 'migrants'
    end
    if n:find('CARAVAN') or n:find('MERCHANT') or n:find('DIPLOMAT') or n:find('LIAISON') or
       low:find('caravan') or low:find('liaison') or low:find('diplomat') then
        return 'caravan'
    end
    if n:find('NOBLE') or n:find('MANDATE') or n:find('MAYOR') or n:find('ELECTED') or
       n:find('MONARCH') or n == 'MOUNTAINHOME' or n == 'FORT_POSITION_SUCCESSION' then
        return 'noble'
    end
    if n:find('CANCEL') or low:find('cancels ') then
        return 'cancellation'
    end
    if n:find('WEATHER') or n:find('SEASON') then
        return 'weather'
    end
    return 'general'
end

local function compute_alerts()
    local citizens = dfhack.units.getCitizens(false, true)
    local starving, dehydrated, drowsy, injured, moody = {}, {}, {}, {}, {}
    local ghosts = {}

    for _, u in ipairs(citizens) do
        local name = util.visible_unit_name(u)
        local c2 = u.counters2
        if c2.hunger_timer > 75000 then
            table.insert(starving, {id = u.id, name = name, timer = c2.hunger_timer})
        end
        if c2.thirst_timer > 50000 then
            table.insert(dehydrated, {id = u.id, name = name, timer = c2.thirst_timer})
        end
        if c2.sleepiness_timer > 150000 then
            table.insert(drowsy, {id = u.id, name = name, timer = c2.sleepiness_timer})
        end
        if u.health and u.health.flags.needs_healthcare then
            table.insert(injured, {id = u.id, name = name})
        end
        if u.mood ~= df.mood_type.None and u.mood ~= df.mood_type.Baby then
            table.insert(moody, {
                id = u.id,
                name = name,
                mood = df.mood_type[u.mood] or tostring(u.mood),
            })
        end
    end

    local hostiles, invaders, agitated = 0, 0, 0
    for _, u in ipairs(df.global.world.units.active) do
        if dfhack.units.isGhost(u) and not u.flags3.ghostly then
            -- ignore
        elseif dfhack.units.isGhost(u) then
            table.insert(ghosts, {id = u.id, name = util.visible_unit_name(u)})
        elseif not dfhack.units.isDead(u) and not u.flags1.caged and util.unit_visible(u) then
            if dfhack.units.isInvader(u) then
                invaders = invaders + 1
                hostiles = hostiles + 1
            elseif util.is_visible_threat(u) then
                hostiles = hostiles + 1
                if dfhack.units.isAgitated(u) then
                    agitated = agitated + 1
                end
            end
        end
    end

    local stranded_groups = 0
    local ok_ws, ws = pcall(reqscript, 'warn-stranded')
    if ok_ws and ws and ws.getStrandedGroups then
        local ok_g, groups = pcall(ws.getStrandedGroups)
        if ok_g and groups then
            stranded_groups = #groups
        end
    end

    local traders_present = 0
    for _, car in ipairs(df.global.plotinfo.caravans) do
        if car.trade_state == df.caravan_state.T_trade_state.AtDepot or
           car.trade_state == df.caravan_state.T_trade_state.Approaching then
            traders_present = traders_present + 1
        end
    end

    local mandates = #df.global.world.mandates.all

    local starving_jobs = {}
    local ok_al, al = pcall(require, 'plugins.autolabor')
    if ok_al and al and al.autolabor_getStarvingJobs then
        local ok_sj, sj = pcall(al.autolabor_getStarvingJobs)
        if ok_sj and type(sj) == 'table' then
            for _, j in ipairs(sj) do
                table.insert(starving_jobs, tostring(j))
            end
        end
    end

    local has_hospital = false
    for _, z in ipairs(df.global.world.buildings.other.ACTIVITY_ZONE) do
        if z.type == df.civzone_type.Hospital or
           (z.site_id >= 0 and z.location_id >= 0) then
            local site = dfhack.world.getCurrentSite()
            if site and z.location_id >= 0 then
                for _, ab in ipairs(site.buildings) do
                    if ab.id == z.location_id and df.abstract_building_hospitalst:is_instance(ab) then
                        has_hospital = true
                        break
                    end
                end
            end
        end
        if has_hospital then break end
    end

    return {
        starving = util.arr(starving),
        dehydrated = util.arr(dehydrated),
        drowsy = util.arr(drowsy),
        injured = util.arr(injured),
        has_hospital = has_hospital,
        moody = util.arr(moody),
        ghosts = util.arr(ghosts),
        hostiles_count = hostiles,
        invaders_count = invaders,
        agitated_count = agitated,
        stranded_groups = stranded_groups,
        traders_present = traders_present,
        active_mandates = mandates,
        starving_jobs = util.arr(starving_jobs),
    }
end

local function current_fort_sig()
    local folder = util.utf8(dfhack.world.ReadWorldFolder())
    local site = dfhack.world.getCurrentSite()
    return folder .. ':' .. tostring(site and site.id or -1)
end

local function ensure_repeat_state(reports)
    local sig = current_fort_sig()
    local total = #reports
    local cy = df.global.cur_year
    local ct = df.global.cur_year_tick
    local st = _G.__df_agent_repeat_state
    local stale = (not st)
        or (st.sig ~= sig)
        or (total < (st.last_total or 0))
        or (cy < (st.last_year or 0))
        or (cy == (st.last_year or 0) and ct < (st.last_tick or 0))
    if stale then
        local counts = {}
        for i = 0, total - 1 do
            local r = reports[i]
            counts[r.id] = r.repeat_count
        end
        st = {
            sig = sig,
            last_total = total,
            last_year = cy,
            last_tick = ct,
            counts = counts,
        }
        _G.__df_agent_repeat_state = st
    end
    return st
end

function status(params)
    local focus = dfhack.gui.getCurFocus(true) or {}
    local data = {
        df_version = dfhack.getDFVersion(),
        dfhack_version = dfhack.getDFHackVersion(),
        dfhack_release = dfhack.getDFHackRelease(),
        world_loaded = dfhack.isWorldLoaded(),
        map_loaded = dfhack.isMapLoaded(),
        site_loaded = dfhack.isSiteLoaded(),
        fortress_mode = dfhack.isMapLoaded() and dfhack.world.isFortressMode() or false,
        adventure_mode = dfhack.isMapLoaded() and dfhack.world.isAdventureMode() or false,
        legends_mode = dfhack.world.isLegends(),
        focus = focus,
        fps_cap = df.global.enabler.fps,
        gfps_cap = df.global.enabler.gfps,
    }

    if not data.fortress_mode then
        return data
    end

    local mx, my, mz = dfhack.maps.getTileSize()
    local site = dfhack.world.getCurrentSite()
    local fort_ent = df.global.plotinfo.main.fortress_entity
    local weather_idx = dfhack.maps.getCurrentWeather()

    local ok_sp, spectate = pcall(require, 'plugins.spectate')
    local spectate_on = (ok_sp and spectate and spectate.isEnabled) and spectate.isEnabled() or false

    local citizens = dfhack.units.getCitizens(false, true)
    local adults, idle_adults = 0, 0
    for _, u in ipairs(citizens) do
        if dfhack.units.isAdult(u) then
            adults = adults + 1
            if not u.job.current_job then
                idle_adults = idle_adults + 1
            end
        end
    end

    local drink_count, food_count, wood_count = 0, 0, 0
    for _, item in ipairs(df.global.world.items.other.IN_PLAY) do
        local f = item.flags
        if not (f.rotten or f.dump or f.forbid or f.trader or f.garbage_collect or f.construction) then
            local itype = item:getType()
            local sz = item:getStackSize()
            if itype == df.item_type.DRINK then
                drink_count = drink_count + sz
            elseif itype == df.item_type.FOOD or itype == df.item_type.MEAT or
                   itype == df.item_type.FISH or itype == df.item_type.PLANT or
                   itype == df.item_type.CHEESE or itype == df.item_type.EGG then
                food_count = food_count + sz
            elseif itype == df.item_type.WOOD then
                wood_count = wood_count + sz
            end
        end
    end

    local reports = df.global.world.status.reports
    local latest_report_id = (#reports > 0) and reports[#reports - 1].id or -1
    ensure_repeat_state(reports)

    local active_popups = {}
    local popups = df.global.world.status.popups
    if popups and #popups > 0 then
        for i = 0, #popups - 1 do
            table.insert(active_popups, util.utf8(popups[i].text or ''))
        end
    end

    local cam = df.global.world.viewport.corner
    data.save_folder = util.utf8(dfhack.world.ReadWorldFolder())
    data.site_name = site and util.readable_name(site.name, false) or ''
    data.site_name_en = site and util.readable_name(site.name, true) or ''
    data.fort_entity_name = fort_ent and util.readable_name(fort_ent.name, false) or ''
    data.fort_entity_name_en = fort_ent and util.readable_name(fort_ent.name, true) or ''
    data.map_size = {x = mx, y = my, z = mz}
    data.weather = WEATHER_NAMES[weather_idx] or tostring(weather_idx)
    data.unsaved_seconds = dfhack.persistent.getUnsavedSeconds()
    data.camera = {x = cam.x, y = cam.y, z = df.global.window_z}
    data.follow_unit = df.global.plotinfo.follow_unit
    data.spectate_enabled = spectate_on
    data.latest_report_id = latest_report_id
    data.popups = util.arr(active_popups)
    data.kpis = {
        citizens = #citizens,
        adults = adults,
        idle_adults = idle_adults,
        drinks = drink_count,
        food = food_count,
        wood = wood_count,
    }
    data.alerts = compute_alerts()
    return data
end

function alerts(params)
    return compute_alerts()
end

function feed(params)
    local since_id = util.opt_int(params, 'since_id', -1)
    local limit = util.opt_int(params, 'limit', 50)
    local include_combat = (params.include_combat == nil) and true or (not not params.include_combat)
    local include_cancellations = (params.include_cancellations == nil) and true or (not not params.include_cancellations)
    local track_repeats = (params.track_repeats == nil) and (since_id >= 0) or (not not params.track_repeats)

    local reports = df.global.world.status.reports
    local total = #reports
    local highest_id = (total > 0) and reports[total - 1].id or since_id

    local aflags = df.global.d_init.announcements.flags
    local function make_item(r, repeated, repeat_delta)
        local atype_name = df.announcement_type[r.type] or tostring(r.type)
        local text = util.utf8(r.text)
        local category = classify_announcement(atype_name, text)
        if (not include_combat) and category == 'combat' then return nil end
        if (not include_cancellations) and category == 'cancellation' then return nil end
        local native_pause, native_mega, native_alert = false, false, false
        if r.type >= 0 and r.type < #aflags then
            local fl = aflags[r.type]
            native_pause = not not fl.PAUSE
            native_mega = not not fl.DO_MEGA
            native_alert = not not fl.ALERT
        end
        return {
            id = r.id,
            type = atype_name,
            category = category,
            text = text,
            year = repeated and df.global.cur_year or r.year,
            time = repeated and df.global.cur_year_tick or r.time,
            repeat_count = r.repeat_count,
            repeated = repeated or false,
            repeat_delta = repeat_delta or 0,
            pos = (r.pos and r.pos.x >= 0) and {x = r.pos.x, y = r.pos.y, z = r.pos.z} or nil,
            is_announcement = r.flags.announcement,
            is_continuation = r.flags.continuation,
            pause = native_pause,
            do_mega = native_mega,
            alert = native_alert,
        }
    end

    local rep_state = track_repeats and ensure_repeat_state(reports) or nil

    local collected = {}
    for i = total - 1, 0, -1 do
        local r = reports[i]
        if r.id <= since_id then break end
        if rep_state then
            rep_state.counts[r.id] = r.repeat_count
        end
        local item = make_item(r, false, 0)
        if item then
            table.insert(collected, item)
            if #collected >= limit then break end
        end
    end

    -- Reverse new reports so entries are chronological
    local items = {}
    for i = #collected, 1, -1 do
        table.insert(items, collected[i])
    end

    -- DF v53 merges identical recurring announcements (migrants, diplomats, caravans, sieges)
    -- by incrementing repeat_count in place on the first historical report instead of appending
    -- a new report id. Detect repeat_count increases against the live fort snapshot.
    if rep_state then
        local counts = rep_state.counts
        for i = 0, total - 1 do
            local r = reports[i]
            local prev = counts[r.id]
            if prev ~= nil and r.repeat_count > prev then
                local delta = r.repeat_count - prev
                counts[r.id] = r.repeat_count
                if r.id <= since_id and #items < limit then
                    local item = make_item(r, true, delta)
                    if item then
                        table.insert(items, item)
                    end
                end
            elseif prev == nil then
                counts[r.id] = r.repeat_count
            end
        end
        rep_state.last_total = total
        rep_state.last_year = df.global.cur_year
        rep_state.last_tick = df.global.cur_year_tick
    end

    return {
        since_id = since_id,
        next_since_id = highest_id,
        returned = #items,
        total_reports_in_world = total,
        items = util.arr(items),
        alerts = compute_alerts(),
    }
end
