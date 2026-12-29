local Settings = {}

local function loadSettings()
    local raw = LoadResourceFile(GetCurrentResourceName(), 'config/settings.json')
    local decoded = raw and json.decode(raw) or nil
    Settings = decoded or {}

    Settings.enabled = Settings.enabled ~= false
    Settings.continuousPing = Settings.continuousPing ~= false
    Settings.detectionDurationMs = tonumber(Settings.detectionDurationMs) or 5000
    Settings.startRadius = tonumber(Settings.startRadius) or 5.0
    Settings.maxRadius = tonumber(Settings.maxRadius) or 220.0
    Settings.continuousPauseMs = tonumber(Settings.continuousPauseMs) or 0
    Settings.cooldownMs = tonumber(Settings.cooldownMs) or 0
    Settings.revealDurationMs = tonumber(Settings.revealDurationMs) or 10000
    Settings.command = Settings.command or 'detectplayers'
    Settings.keybind = Settings.keybind or 'F6'
    Settings.minimapPulse = Settings.minimapPulse ~= false
    Settings.worldPulse = Settings.worldPulse ~= false
    Settings.pulseColor = Settings.pulseColor or { 40, 170, 255, 160 }
    Settings.blipSprite = tonumber(Settings.blipSprite) or 1
    Settings.blipColour = tonumber(Settings.blipColour) or 3
    Settings.blipScale = tonumber(Settings.blipScale) or 0.85
    Settings.notifyOnReveal = Settings.notifyOnReveal == true
    Settings.notifyOnEmpty = Settings.notifyOnEmpty == true
    Settings.notifyOnToggle = Settings.notifyOnToggle ~= false
end

loadSettings()

local running = false
local loopToken = 0
local activePulse = nil -- { origin, startedAt, endsAt, radiusBlip, contacted }
local revealed = {} -- [serverId] = { blip = handle, endsAt = ms, name = string }

local function notify(msg, ntype)
    if lib and lib.notify then
        lib.notify({
            title = 'Player Detection',
            description = msg,
            type = ntype or 'inform'
        })
    else
        BeginTextCommandThefeedPost('STRING')
        AddTextComponentSubstringPlayerName(msg)
        EndTextCommandThefeedPostTicker(false, false)
    end
end

local function clearPulse()
    if activePulse and activePulse.radiusBlip and DoesBlipExist(activePulse.radiusBlip) then
        RemoveBlip(activePulse.radiusBlip)
    end
    activePulse = nil
end

local function clearReveal(serverId)
    local entry = revealed[serverId]
    if not entry then return end
    if entry.blip and DoesBlipExist(entry.blip) then
        RemoveBlip(entry.blip)
    end
    revealed[serverId] = nil
end

local function clearAllReveals()
    for serverId in pairs(revealed) do
        clearReveal(serverId)
    end
end

local function currentPulseRadius()
    if not activePulse then return 0.0 end
    local duration = math.max(1, Settings.detectionDurationMs)
    local elapsed = GetGameTimer() - activePulse.startedAt
    local t = math.min(1.0, elapsed / duration)
    return Settings.startRadius + (Settings.maxRadius - Settings.startRadius) * t
end

local function recreateRadiusBlip(origin, radius)
    if not Settings.minimapPulse or not activePulse then return end

    if activePulse.radiusBlip and DoesBlipExist(activePulse.radiusBlip) then
        RemoveBlip(activePulse.radiusBlip)
    end

    local blip = AddBlipForRadius(origin.x, origin.y, origin.z, radius)
    local color = Settings.pulseColor
    SetBlipColour(blip, Settings.blipColour)
    SetBlipAlpha(blip, color[4] or 160)
    SetBlipHighDetail(blip, true)
    activePulse.radiusBlip = blip
end

local function revealOrRefreshPlayer(entry)
    local existing = revealed[entry.id]
    if existing then
        if existing.blip and DoesBlipExist(existing.blip) then
            SetBlipCoords(existing.blip, entry.x, entry.y, entry.z)
        end
        existing.endsAt = GetGameTimer() + Settings.revealDurationMs
        return
    end

    local blip = AddBlipForCoord(entry.x, entry.y, entry.z)
    SetBlipSprite(blip, Settings.blipSprite)
    SetBlipColour(blip, Settings.blipColour)
    SetBlipScale(blip, Settings.blipScale)
    SetBlipAsShortRange(blip, false)
    SetBlipDisplay(blip, 2)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(entry.name or ('Player ' .. entry.id))
    EndTextCommandSetBlipName(blip)

    revealed[entry.id] = {
        blip = blip,
        endsAt = GetGameTimer() + Settings.revealDurationMs,
        name = entry.name
    }

    if Settings.notifyOnReveal then
        notify(('Ping: %s erkannt'):format(entry.name or ('ID ' .. entry.id)), 'success')
    end
end

local function runOnePulse(token)
    local now = GetGameTimer()
    local origin = GetEntityCoords(cache.ped)

    clearPulse()
    activePulse = {
        origin = origin,
        startedAt = now,
        endsAt = now + Settings.detectionDurationMs,
        radiusBlip = nil,
        contacted = {}
    }

    recreateRadiusBlip(origin, Settings.startRadius)

    local players = lib.callback.await('player_detection:server:getPlayers', false) or {}
    local foundAny = false
    local lastBlipRadius = Settings.startRadius

    while running and token == loopToken and activePulse and GetGameTimer() < activePulse.endsAt do
        local radius = currentPulseRadius()
        local originPos = activePulse.origin

        if math.abs(radius - lastBlipRadius) >= 4.0 then
            recreateRadiusBlip(originPos, radius)
            lastBlipRadius = radius
        end

        if Settings.worldPulse then
            local color = Settings.pulseColor
            DrawMarker(
                1,
                originPos.x, originPos.y, originPos.z - 1.0,
                0.0, 0.0, 0.0,
                0.0, 0.0, 0.0,
                radius * 2.0, radius * 2.0, 0.35,
                color[1], color[2], color[3], math.floor((color[4] or 160) * 0.35),
                false, false, 2, false, nil, nil, false
            )
        end

        for i = 1, #players do
            local entry = players[i]
            if not activePulse.contacted[entry.id] then
                local dx = entry.x - originPos.x
                local dy = entry.y - originPos.y
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist <= radius then
                    activePulse.contacted[entry.id] = true
                    revealOrRefreshPlayer(entry)
                    foundAny = true
                end
            end
        end

        Wait(0)
    end

    clearPulse()

    if not foundAny and Settings.notifyOnEmpty and token == loopToken then
        notify('Ping abgeschlossen – niemand im Radius.', 'inform')
    end
end

local function startContinuousLoop()
    if running then return end
    if not Settings.enabled then return end

    running = true
    loopToken += 1
    local token = loopToken

    if Settings.notifyOnToggle then
        notify('Player Detection aktiv (Dauer-Ping).', 'success')
    end

    CreateThread(function()
        while running and token == loopToken and Settings.enabled do
            runOnePulse(token)
            if not running or token ~= loopToken then break end

            local pause = math.max(0, Settings.continuousPauseMs)
            if pause > 0 then
                Wait(pause)
            end
        end

        if token == loopToken then
            running = false
            clearPulse()
        end
    end)
end

local function stopContinuousLoop(silent)
    if not running then return end
    running = false
    loopToken += 1
    clearPulse()
    if not silent and Settings.notifyOnToggle then
        notify('Player Detection aus.', 'inform')
    end
end

local function toggleDetection()
    if not Settings.enabled then
        notify('Player Detection ist deaktiviert (settings.json).', 'error')
        return
    end

    if running then
        stopContinuousLoop(false)
    else
        startContinuousLoop()
    end
end

CreateThread(function()
    while true do
        local now = GetGameTimer()
        local sleep = 500

        for serverId, entry in pairs(revealed) do
            sleep = 200
            if now >= entry.endsAt then
                clearReveal(serverId)
            end
        end

        Wait(sleep)
    end
end)

-- Dauerhafter Ping standardmäßig beim Start.
CreateThread(function()
    Wait(1500)
    if Settings.enabled and Settings.continuousPing then
        startContinuousLoop()
    end
end)

RegisterCommand(Settings.command, function()
    toggleDetection()
end, false)

RegisterKeyMapping(Settings.command, Settings.keybindDescription or 'Player Detection an/aus', 'keyboard', Settings.keybind)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    stopContinuousLoop(true)
    clearAllReveals()
end)
