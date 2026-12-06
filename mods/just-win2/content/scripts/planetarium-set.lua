local json = require("json")
local supplies = include("scripts/supplies")
local firstPlanet = CollectibleType.COLLECTIBLE_SOL
local lastPlanet = CollectibleType.COLLECTIBLE_PLUTO

local function supplyRng(spawnSeed)
    local rng = RNG()
    local seed = (spawnSeed ~ 0x4f97) & 0x7fffffff
    rng:SetSeed(seed == 0 and 1 or seed, 35)
    return rng
end

return function(mod, game)
    local state

    local function save()
        mod:SaveData(json.encode(state))
    end

    local function unlockSet()
        if state.unlocked then return false end

        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            local count = 0
            for id = firstPlanet, lastPlanet do
                if player:GetCollectibleNum(id, true) > 0 then count = count + 1 end
                if count == 3 then
                    state.unlocked = true
                    state.playerIndex = index
                    return true
                end
            end
        end
        return false
    end

    local function announceSet()
        if not state.unlocked or state.notified then return false end
        local hud = game:GetHUD()
        if not hud:IsVisible() then return false end

        local chinese = Options and Options.Language == "zh"
        hud:ShowItemText(chinese and "星象套" or "Planetary Set",
            chinese and "星象房补给强化" or "Planetariums grant enhanced supplies", false, true)
        SFXManager():Play(SoundEffect.SOUND_POWERUP1)
        state.notified = true
        return true
    end

    local function checkRoom()
        local room = game:GetRoom()
        if room:GetType() ~= RoomType.ROOM_PLANETARIUM or room:GetFrameCount() < 1 or not room:IsFirstVisit() then
            return false
        end

        local level = game:GetLevel()
        local playerCount = game:GetNumPlayers()
        if level:GetCurrentRoomIndex() < 0 or playerCount == 0 then return false end

        local descriptor = level:GetCurrentRoomDesc()
        local key = descriptor.SpawnSeed .. ":" .. descriptor.ListIndex
        if state.visited[key] then return false end

        -- Record the first visit even before activation so picking up the third
        -- planet in this room cannot award supplies to the room retroactively.
        state.visited[key] = true
        if state.unlocked then
            local index = math.min(state.playerIndex, playerCount - 1)
            supplies.spawn(game, Isaac.GetPlayer(index), supplyRng(descriptor.SpawnSeed))
        end
        return true
    end

    local function onGameStarted(isContinued)
        local seed = game:GetSeeds():GetStartSeed()
        state = { seed = seed, unlocked = false, playerIndex = 0, notified = false, visited = {} }
        if not isContinued or not mod:HasData() then return end

        local ok, saved = pcall(json.decode, mod:LoadData())
        if ok and type(saved) == "table" and saved.seed == seed and type(saved.unlocked) == "boolean"
            and type(saved.playerIndex) == "number" and type(saved.visited) == "table" then
            state.unlocked = saved.unlocked
            state.playerIndex = math.max(0, math.floor(saved.playerIndex))
            state.notified = saved.notified == true
            state.visited = saved.visited
        end
    end

    local function onUpdate()
        if not state then return end
        local unlocked = unlockSet()
        local announced = announceSet()
        if checkRoom() or unlocked or announced then save() end
    end

    local function onGameExit(shouldSave)
        if shouldSave and state then
            unlockSet()
            save()
        end
        state = nil
    end

    return { onGameStarted = onGameStarted, onUpdate = onUpdate, onGameExit = onGameExit }
end
