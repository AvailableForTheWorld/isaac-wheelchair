local C = CollectibleType

local function newRng(seed, salt)
    local rng = RNG()
    rng:SetSeed(math.max(1, (seed ~ salt) & 0x7fffffff), 35)
    return rng
end

local function ordinary(item)
    return item and not item.Hidden and not item:HasTags(ItemConfig.TAG_QUEST)
end

return function(mod, game, getRunState, inCertificate, playerHas)
    local inventoryCounts, reserved = {}, {}
    local reservationSeed
    local sampling = false

    local function reservations()
        local seed = game:GetRoom():GetSpawnSeed()
        if seed ~= reservationSeed then
            reservationSeed, reserved = seed, {}
        end
        return reserved
    end

    local function taken()
        local run = getRunState()
        run.taken = run.taken or {}
        return run.taken
    end

    local function noteAcquisition(itemId)
        if itemId and itemId > 0 then taken()[tostring(itemId)] = true end
    end

    local function refreshTaken()
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            local queued = player.QueuedItem and player.QueuedItem.Item
            if queued and queued:IsCollectible() then noteAcquisition(queued.ID) end
            local count = player:GetCollectibleCount()
            if inventoryCounts[index] ~= count then
                inventoryCounts[index] = count
                local config = Isaac.GetItemConfig()
                for id = 1, config:GetCollectibles().Size - 1 do
                    if config:GetCollectible(id) and player:HasCollectible(id, true) then noteAcquisition(id) end
                end
            end
        end
    end

    local function choose(seed, quality, exclude, allowRemoved, excluded)
        local seen, reservedHere = excluded or taken(), reservations()
        local offeredDiamonds = quality == 4 and getRunState().offeredDiamonds
        local choices, repeatQualityThree = {}, {}
        local config, pool = Isaac.GetItemConfig(), game:GetItemPool()
        for id = 1, config:GetCollectibles().Size - 1 do
            local item = config:GetCollectible(id)
            if ordinary(item) and id ~= exclude and (not quality or item.Quality == quality) and item:IsAvailable() then
                local key = tostring(id)
                if quality == 3 then repeatQualityThree[#repeatQualityThree + 1] = id end
                if not seen[key] and not reservedHere[id] and (not offeredDiamonds or not offeredDiamonds[key])
                    and (allowRemoved or not pool.CanSpawnCollectible or pool:CanSpawnCollectible(id, false)) then
                    choices[#choices + 1] = id
                end
            end
        end
        if #choices == 0 then choices = repeatQualityThree end
        if #choices > 0 then return choices[newRng(seed, 0x30e3):RandomInt(#choices) + 1] end
    end

    local function onGetCollectible(_, selected, poolType, decrease, seed)
        if sampling or inCertificate() then return end
        local config = Isaac.GetItemConfig()
        local item = selected > 0 and config:GetCollectible(selected)
        if selected > 0 and (not ordinary(item) or selected == C.COLLECTIBLE_MAGIC_SKIN) then return end

        local crown, orb = playerHas(C.COLLECTIBLE_GLITCHED_CROWN), playerHas(C.COLLECTIBLE_SACRED_ORB)
        if not crown and not orb and not (decrease and item and item.Quality == 4) then return end
        local reservedHere = reservations()
        local choice
        if crown then
            local actualPool = game:GetItemPool():GetLastPool()
            local exhausted = selected <= 0 or selected == C.COLLECTIBLE_BREAKFAST
                or (actualPool ~= ItemPoolType.POOL_NULL and actualPool ~= poolType
                    and not playerHas(C.COLLECTIBLE_CHAOS))
            if exhausted or (decrease and reservedHere[selected]) then choice = choose(seed, nil, selected, true) end
        end
        local candidate = choice and config:GetCollectible(choice) or item
        if orb and candidate then
            if candidate.Quality <= 2 then
                choice = choose(seed, 3, choice or selected) or choice
            elseif candidate.Quality == 3 and newRng(seed, 0x5f27):RandomInt(100) < 33 then
                choice = choose(seed, 4, choice or selected) or choice
            end
        end
        if decrease and (choice or crown or (orb and item and item.Quality == 4)) then
            reservedHere[choice or selected] = true
        end
        if decrease then
            local finalId = choice or selected
            local finalItem = choice and config:GetCollectible(choice) or item
            if finalItem and finalItem.Quality == 4 then
                local run = getRunState()
                run.offeredDiamonds = run.offeredDiamonds or {}
                run.offeredDiamonds[tostring(finalId)] = true
            end
        end
        return choice
    end

    local function rollRoomItem(seed, itemId, excluded)
        local room, pool = game:GetRoom(), game:GetItemPool()
        local poolType = pool:GetPoolForRoom(room:GetType(), seed)
        if poolType == ItemPoolType.POOL_NULL then poolType = ItemPoolType.POOL_TREASURE end
        local rng = newRng(seed, 0x951f)
        local function allowed(id)
            return id and id > 0 and id ~= itemId and (not excluded or not excluded[tostring(id)])
                and ordinary(Isaac.GetItemConfig():GetCollectible(id))
        end
        for _ = 1, 8 do
            local rollSeed = rng:Next() & 0x7fffffff
            if rollSeed == 0 then rollSeed = 1 end
            sampling = true
            local selected = pool:GetCollectible(poolType, false, rollSeed, C.COLLECTIBLE_BREAKFAST)
            sampling = false
            if selected ~= C.COLLECTIBLE_BREAKFAST and allowed(selected) then
                -- The preview skips this mod's callback; the actual draw still
                -- applies Orb and Crown once, with no recursive pool calls.
                local actual = pool:GetCollectible(poolType, true, rollSeed, selected)
                if allowed(actual) then return actual end
            end
        end
        return choose(seed, nil, itemId, nil, excluded)
            or (excluded and choose(seed, nil, itemId, true, excluded))
    end

    local function resetTracking()
        reservationSeed, reserved = nil, {}
        inventoryCounts = {}
    end

    mod:AddCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, onGetCollectible)
    mod:AddCallback(ModCallbacks.MC_POST_UPDATE, refreshTaken)
    mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, resetTracking)
    if ModCallbacks.MC_POST_ADD_COLLECTIBLE then
        mod:AddCallback(ModCallbacks.MC_POST_ADD_COLLECTIBLE, function(_, itemId) noteAcquisition(itemId) end)
    end
    return rollRoomItem
end
