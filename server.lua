local Settings = json.decode(LoadResourceFile(GetCurrentResourceName(), 'config/settings.json') or '{}') or {}

lib.callback.register('player_detection:server:getPlayers', function(source)
    local list = {}

    for _, id in ipairs(GetPlayers()) do
        local sid = tonumber(id)
        if sid and sid ~= source then
            local ped = GetPlayerPed(sid)
            if ped and ped ~= 0 then
                local coords = GetEntityCoords(ped)
                list[#list + 1] = {
                    id = sid,
                    name = GetPlayerName(sid) or ('ID ' .. sid),
                    x = coords.x,
                    y = coords.y,
                    z = coords.z
                }
            end
        end
    end

    return list
end)
