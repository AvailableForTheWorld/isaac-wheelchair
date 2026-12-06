local json = require("json")
local supplies = include("scripts/supplies")
local rewards = include("scripts/ultimate-rewards")
local firstPlanet = CollectibleType.COLLECTIBLE_SOL
local lastPlanet = CollectibleType.COLLECTIBLE_PLUTO
local planetariumPool = ItemPoolType.POOL_PLANETARIUM
local fullSpeed, fullFireDelay, fullLuck = 2, 5, 30

-- Consolation Prize compares adjusted scores instead of the raw HUD stats.
-- Luck extends that scale, with 0 Luck matching the ordinary baseline score of 2.5.
local buffs = {
    { flag = CacheFlag.CACHE_SPEED, zh = "移速拉满", en = "Max speed",
        score = function(player) return player.MoveSpeed < fullSpeed and 4.5 * player.MoveSpeed - 2 or math.huge end,
        apply = function(player) player.MoveSpeed = math.max(player.MoveSpeed, fullSpeed) end },
    { flag = CacheFlag.CACHE_FIREDELAY, zh = "攻速拉满", en = "Max tears",
        score = function(player)
            if player.MaxFireDelay <= fullFireDelay then return math.huge end
            local tears = 30 / (player.MaxFireDelay + 1)
            return 2.1203908920288086 * tears ^ 0.75 - 2
        end,
        apply = function(player) player.MaxFireDelay = math.min(player.MaxFireDelay, fullFireDelay) end },
    { flag = CacheFlag.CACHE_DAMAGE, zh = "伤害倍率 ×1.6", en = "1.6x damage",
        score = function(player) return 2.2311789989471436 * math.max(player.Damage, 0) ^ 0.56 - 2 end,
        apply = function(player) player.Damage = player.Damage * 1.6 end },
    { flag = CacheFlag.CACHE_LUCK, zh = "幸运值 30", en = "30 luck",
        score = function(player) return player.Luck < fullLuck and 2.5 + 0.75 * player.Luck or math.huge end,
        apply = function(player) player.Luck = math.max(player.Luck, fullLuck) end },
}

local function seededRng(spawnSeed, salt)
    local rng = RNG()
    local seed = (spawnSeed ~ salt) & 0x7fffffff
    rng:SetSeed(seed == 0 and 1 or seed, 35)
    return rng
end

local function pickWeakestBuff(player, rng)
    local weakest, lowestScore = 1, math.huge
    for index, buff in ipairs(buffs) do
        -- Use the original item's tiny score perturbation for nearly tied stats.
        local score = buff.score(player) + rng:RandomFloat() * 0.02 - 0.01
        if score < lowestScore then weakest, lowestScore = index, score end
    end
    return weakest
end

return function(mod, game)
    local state, lastRewardRoom

    local function save()
        mod:SaveData(json.encode(state))
    end

    local function recordInventory()
        local changed, unlocked, collector = false, false, nil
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
                        collector = index
                    end
                end
            end
            if not state.unlocked and count >= 3 then
                state.unlocked = true
                state.playerIndex = index
                changed, unlocked = true, true
            end
        end
        return changed, unlocked, collector
    end

    local function prepareUltimate(collector)
        if state.ultimate then return false end
        for id = firstPlanet, lastPlanet do
            if not state.acquired[tostring(id)] then return false end
        end
        local playerCount = game:GetNumPlayers()
        if playerCount == 0 then return false end
        local playerIndex = math.min(collector or state.playerIndex, playerCount - 1)
        state.ultimate = {
            buff = pickWeakestBuff(Isaac.GetPlayer(playerIndex), seededRng(state.seed, 0x62a5)),
            playerIndex = playerIndex,
            notified = false,
            delivered = false,
        }
        return true
    end

    local function ultimatePlayer(ultimate)
        if ultimate.playerIndex < game:GetNumPlayers() then return Isaac.GetPlayer(ultimate.playerIndex) end
    end

    local function refreshUltimate()
        local ultimate = state.ultimate
        if not ultimate then return end
        local player = ultimatePlayer(ultimate)
        if player then
            player:AddCacheFlags(buffs[ultimate.buff].flag)
            player:EvaluateItems()
        end
    end

    local function onEvaluateCache(_, player, flag)
        local ultimate = state and state.ultimate
        if not ultimate then return end
        local buff = buffs[ultimate.buff]
        if flag ~= buff.flag then return end
        local owner = ultimatePlayer(ultimate)
        if owner and GetPtrHash(owner) == GetPtrHash(player) then buff.apply(player) end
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

    local function announceUltimate()
        local ultimate = state.ultimate
        if not ultimate or ultimate.notified then return false end
        local hud = game:GetHUD()
        if not hud:IsVisible() then return false end

        local chinese = Options and Options.Language == "zh"
        local buff = buffs[ultimate.buff]
        hud:ShowItemText(chinese and "十一星齐聚" or "Planetary Convergence",
            chinese and (buff.zh .. " · 4级道具五选一") or (buff.en .. " / Pick one of five items"), false, true)
        SFXManager():Play(SoundEffect.SOUND_POWERUP1)
        ultimate.notified = true
        return true
    end

    local function giveUltimateRewards()
        local ultimate = state.ultimate
        if not ultimate or ultimate.delivered then return false end
        local room, level = game:GetRoom(), game:GetLevel()
        local frame = room:GetFrameCount()
        if frame < 1 or level:GetCurrentRoomIndex() < 0 or game:GetNumPlayers() == 0 then return false end

        local descriptor = level:GetCurrentRoomDesc()
        local roomKey = descriptor.SpawnSeed .. ":" .. descriptor.ListIndex
        if lastRewardRoom == roomKey and frame % 15 ~= 0 then return false end
        lastRewardRoom = roomKey

        local prepared = false
        if not ultimate.options then
            ultimate.options = rewards.draw(game, seededRng(state.seed, 0x7539))
            prepared = ultimate.options ~= nil
        end
        if ultimate.options and rewards.spawn(game, ultimate.options, room:GetCenterPos()) then
            ultimate.delivered = true
            return true
        end
        return prepared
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
        lastRewardRoom = nil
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
                local ultimate = saved.ultimate
                if type(ultimate) == "table" and buffs[ultimate.buff] and type(ultimate.playerIndex) == "number" then
                    state.ultimate = {
                        buff = ultimate.buff,
                        playerIndex = math.max(0, math.floor(ultimate.playerIndex)),
                        notified = ultimate.notified == true,
                        delivered = ultimate.delivered == true,
                        options = type(ultimate.options) == "table" and #ultimate.options == 5 and ultimate.options or nil,
                    }
                end
            end
        end
        local changed, _, collector = recordInventory()
        local awarded = prepareUltimate(collector)
        refreshUltimate()
        if changed or awarded then save() end
    end

    local function onUpdate()
        if not state then return end
        local changed, unlocked, collector = recordInventory()
        local awarded = prepareUltimate(collector)
        if awarded then refreshUltimate() end
        local announced = announceSet()
        local ultimateAnnounced = announceUltimate()
        local roomChanged = checkRoom()
        local rewardChanged = giveUltimateRewards()
        if changed or awarded or announced or ultimateAnnounced or roomChanged or rewardChanged then save() end
        return unlocked
    end

    local function onGameExit(shouldSave)
        if shouldSave and state then
            local _, _, collector = recordInventory()
            prepareUltimate(collector)
            save()
        end
        state, lastRewardRoom = nil, nil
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
        isUnlocked = isUnlocked, onGetCollectible = onGetCollectible, onEvaluateCache = onEvaluateCache,
    }
end
