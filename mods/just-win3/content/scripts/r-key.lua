local rKey = CollectibleType.COLLECTIBLE_R_KEY
local cb = ModCallbacks
local pedestal = PickupVariant.PICKUP_COLLECTIBLE

return function(mod, game, getRunState, slots)
    local function activeItems(player)
        local items = {}
        for _, slot in ipairs(slots) do items[slot] = player:GetActiveItem(slot) end
        return items
    end

    local function displacedItem(before, after, newSlot)
        local lost = {}
        for _, slot in ipairs(slots) do
            local old, new = before[slot], after[slot]
            lost[old] = (lost[old] or 0) + 1
            lost[new] = (lost[new] or 0) - 1
        end
        local previous = before[newSlot]
        if previous > 0 and previous ~= rKey and lost[previous] > 0 then return previous end
        -- An old active can move into Schoolbag instead of being displaced.
        for _, slot in ipairs(slots) do
            local item = before[slot]
            if item > 0 and item ~= rKey and lost[item] > 0 then return item end
        end
        return 0
    end

    local function swapsFor(player, create)
        local state = getRunState()
        local key = tostring(player.InitSeed)
        if create then
            state.rKeySwaps = state.rKeySwaps or {}
            state.rKeySwaps[key] = state.rKeySwaps[key] or {}
        end
        return state.rKeySwaps and state.rKeySwaps[key]
    end

    local function settlePickup(player)
        local data = player:GetData()
        local pickup = data.JustWin3RKeyPickup
        if not pickup then return end
        if pickup.room ~= game:GetRoom():GetSpawnSeed() then
            data.JustWin3RKeyPickup = nil
            return
        end

        local current = activeItems(player)
        for _, slot in ipairs(slots) do
            if pickup.items[slot] ~= rKey and current[slot] == rKey then
                swapsFor(player, true)[tostring(slot)] = displacedItem(pickup.items, current, slot)
                data.JustWin3RKeyPickup = nil
                return
            end
        end

        -- An active pedestal can be queued before the player finishes picking it up.
        local queued = player.QueuedItem and player.QueuedItem.Item
        if (not queued or queued.ID ~= rKey) and game:GetFrameCount() > pickup.frame + 1 then
            data.JustWin3RKeyPickup = nil
        end
    end

    local function refreshSlots(player, swaps)
        if not swaps or not next(swaps) then return end
        local displaced, destination
        local displacedCount, destinationCount = 0, 0
        for _, slot in ipairs(slots) do
            local key = tostring(slot)
            if player:GetActiveItem(slot) == rKey then
                if swaps[key] == nil then
                    destination, destinationCount = key, destinationCount + 1
                end
            elseif swaps[key] ~= nil then
                displaced, displacedCount = swaps[key], displacedCount + 1
                swaps[key] = nil
            end
        end
        -- Schoolbag can move a held R Key between slots without a new pickup.
        if displacedCount == 1 and destinationCount == 1 then swaps[destination] = displaced end
    end

    local function beforePickup(_, pickup, collider)
        if pickup.SubType ~= rKey then return end
        local player = collider:ToPlayer()
        if not player then return end
        settlePickup(player)
        local data = player:GetData()
        if data.JustWin3RKeyPickup then return end

        data.JustWin3RKeyPickup = {
            items = activeItems(player), room = game:GetRoom():GetSpawnSeed(), frame = game:GetFrameCount(),
        }
    end

    local function grantReward()
        local state = getRunState()
        local restart = state.rKeyRestart
        if not restart or not restart.arrivalFloor then return end
        local level = game:GetLevel()
        if level:GetDungeonPlacementSeed() ~= restart.arrivalFloor
            or level:GetCurrentRoomIndex() ~= level:GetStartingRoomIndex() then return end

        state.rKeyRestart = nil
        local item = restart.item
        if not item or not Isaac.GetItemConfig():GetCollectible(item) then return end
        local room = game:GetRoom()
        local position = room:FindFreePickupSpawnPosition(room:GetCenterPos(), 40, true)
        Isaac.Spawn(EntityType.ENTITY_PICKUP, pedestal, item, position, Vector.Zero, nil)
    end

    local function firstStageSeed()
        return game:GetSeeds():GetStageSeed(LevelStage.STAGE1_1)
    end

    local function onNewLevel()
        local state = getRunState()
        local restart = state.rKeyRestart
        if not restart then return end
        local floor = game:GetLevel():GetDungeonPlacementSeed()
        if restart.arrivalFloor and restart.arrivalFloor ~= floor then
            state.rKeyRestart = nil
            return
        end
        if not restart.arrivalFloor then
            -- R Key rerolls the first stage's seed even if used on the first floor itself.
            if firstStageSeed() == restart.firstStageSeed then return end
            game.TimeCounter = 0
            restart.arrivalFloor = floor
        end
        if restart.item then grantReward() else state.rKeyRestart = nil end
    end

    mod:AddCallback(cb.MC_PRE_PICKUP_COLLISION, beforePickup, pedestal)
    mod:AddCallback(cb.MC_POST_PEFFECT_UPDATE, function(_, player)
        settlePickup(player)
        refreshSlots(player, swapsFor(player))
    end)
    mod:AddCallback(cb.MC_USE_ITEM, function(_, _, _, player, flags, slot)
        local state = getRunState()
        if state.rKeyRestart and not state.rKeyRestart.arrivalFloor then return end
        local item
        if player and slot and slot >= 0 and flags & UseFlag.USE_OWNED ~= 0 then
            settlePickup(player)
            local swaps = swapsFor(player)
            if swaps then
                if player:GetActiveItem(slot) == rKey then refreshSlots(player, swaps) end
                item = swaps[tostring(slot)]
                swaps[tostring(slot)] = nil
            end
        end
        game.TimeCounter = 0
        state.rKeyRestart = { item = item and item > 0 and item or nil, firstStageSeed = firstStageSeed() }
    end, rKey)
    mod:AddCallback(cb.MC_POST_NEW_LEVEL, onNewLevel)
    mod:AddCallback(cb.MC_POST_NEW_ROOM, grantReward)
    mod:AddCallback(cb.MC_POST_GAME_STARTED, function(_, continued)
        if continued then onNewLevel() end
    end)
end
