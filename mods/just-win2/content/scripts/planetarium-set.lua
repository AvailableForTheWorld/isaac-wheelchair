local json = require("json")
local supplies = include("scripts/supplies")
local firstPlanet = CollectibleType.COLLECTIBLE_SOL
local lastPlanet = CollectibleType.COLLECTIBLE_PLUTO
local planetariumPool = ItemPoolType.POOL_PLANETARIUM

local function seededRng(spawnSeed, salt)
    local rng = RNG()
    local seed = (spawnSeed ~ salt) & 0x7fffffff
    rng:SetSeed(seed == 0 and 1 or seed, 35)
    return rng
end

return function(mod, game)
    local state

    local function save()
        mod:SaveData(json.encode(state))
    end

    local function recordInventory()
        local changed, unlocked = false, false
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            local count = 0
            for id = firstPlanet, lastPlanet do
                if player:GetCollectibleNum(id, true) > 0 then
                    count = count + 1
                    local key = tostring(id)
                    if not state.acquired[key] then
                        state.acquired[key] = true
                        changed = true
                    end
                end
            end
            if not state.unlocked and count >= 3 then
                state.unlocked = true
                state.playerIndex = index
                changed, unlocked = true, true
            end
        end
        return changed, unlocked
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
            supplies.spawn(game, Isaac.GetPlayer(index), seededRng(descriptor.SpawnSeed, 0x4f97))
        end
        return true
    end

    local function onGameStarted(isContinued)
        local seed = game:GetSeeds():GetStartSeed()
        state = { seed = seed, unlocked = false, playerIndex = 0, notified = false, visited = {}, acquired = {} }
        if isContinued and mod:HasData() then
            local ok, saved = pcall(json.decode, mod:LoadData())
            if ok and type(saved) == "table" and saved.seed == seed and type(saved.unlocked) == "boolean"
                and type(saved.playerIndex) == "number" and type(saved.visited) == "table" then
                state.unlocked = saved.unlocked
                state.playerIndex = math.max(0, math.floor(saved.playerIndex))
                state.notified = saved.notified == true
                state.visited = saved.visited
                if type(saved.acquired) == "table" then state.acquired = saved.acquired end
            end
        end
        if recordInventory() then save() end
    end

    local function onUpdate()
        if not state then return end
        local changed, unlocked = recordInventory()
        local announced = announceSet()
        if checkRoom() or changed or announced then save() end
        return unlocked
    end

    local function onGameExit(shouldSave)
        if shouldSave and state then
            recordInventory()
            save()
        end
        state = nil
    end

    local function isUnlocked()
        return state ~= nil and state.unlocked
    end

    local function onGetCollectible(_, selected, poolType, decrease, seed)
        if not state or poolType ~= planetariumPool or not decrease then return end
        if game:GetRoom():GetType() ~= RoomType.ROOM_PLANETARIUM or game:GetLevel():GetCurrentRoomIndex() < 0 then return end

        -- The native draw calls the backup pool when the requested pool runs out.
        -- The callback retains the request, but GetLastPool reports the backup.
        local actualPool = game:GetItemPool():GetLastPool()
        if actualPool ~= ItemPoolType.POOL_TREASURE and actualPool ~= ItemPoolType.POOL_GREED_TREASURE then return end
        if selected == CollectibleType.COLLECTIBLE_BIBLE or selected == CollectibleType.COLLECTIBLE_MAGIC_SKIN then return end
        local config = Isaac.GetItemConfig()
        local item = config:GetCollectible(selected)
        if item and item:HasTags(ItemConfig.TAG_QUEST) then return end
        for index = 0, game:GetNumPlayers() - 1 do
            if Isaac.GetPlayer(index):HasCollectible(CollectibleType.COLLECTIBLE_CHAOS) then return end
        end

        local unpicked = {}
        for id = firstPlanet, lastPlanet do
            if not state.acquired[tostring(id)] and config:GetCollectible(id) then unpicked[#unpicked + 1] = id end
        end
        if #unpicked > 0 then return unpicked[seededRng(seed, 0x3372):RandomInt(#unpicked) + 1] end
    end

    return {
        onGameStarted = onGameStarted, onUpdate = onUpdate, onGameExit = onGameExit,
        isUnlocked = isUnlocked, onGetCollectible = onGetCollectible,
    }
end
