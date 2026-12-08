local shovel = CollectibleType.COLLECTIBLE_MOMS_SHOVEL
local digLimit = LevelStateFlag.STATE_ITEM_DUNGEON_FOUND
local pickupType = EntityType.ENTITY_PICKUP
local pedestalVariant = PickupVariant.PICKUP_COLLECTIBLE

local function isCrawlspaceEntrance(grid)
    return grid and grid:GetType() == GridEntityType.GRID_STAIRS and grid:GetVariant() == 0
end

local function roomKey(room, level)
    return level:GetDungeonPlacementSeed() .. ":" .. room:GetSpawnSeed()
end

return function(mod, game, getRunState, isOrdinary, setItem, rollRoomItem)
    local lastRoom, unlockedDig

    local function shovelState()
        local run = getRunState()
        run.shovelCrawlspaces = run.shovelCrawlspaces or { entrances = {}, offered = {} }
        return run.shovelCrawlspaces
    end

    local function restoreDigLimit()
        if not unlockedDig then return end
        local floor = unlockedDig.floor
        unlockedDig = nil
        local level = game:GetLevel()
        if level:GetDungeonPlacementSeed() == floor then level:SetStateFlag(digLimit, true) end
    end

    local function beforeDig(_, _, _, player, flags)
        local room, level = game:GetRoom(), game:GetLevel()
        local stairs = {}
        for index = 0, room:GetGridSize() - 1 do
            if isCrawlspaceEntrance(room:GetGridEntity(index)) then stairs[index] = true end
        end
        local dig = { room = roomKey(room, level), floor = level:GetDungeonPlacementSeed(), stairs = stairs }
        player:GetData().JustWin3ShovelDig = dig
        if flags & UseFlag.USE_CARBATTERY == 0 and not stairs[room:GetGridIndex(player.Position)]
            and level:GetStateFlag(digLimit) then
            -- Let native placement handle the decorative tile, then restore the shared floor cap.
            unlockedDig = dig
            level:SetStateFlag(digLimit, false)
        end
    end

    local function afterDig(_, _, _, player)
        local data = player:GetData()
        local dig = data.JustWin3ShovelDig
        data.JustWin3ShovelDig = nil
        if not dig then return end
        if unlockedDig == dig then restoreDigLimit() end

        local room, level = game:GetRoom(), game:GetLevel()
        if dig.room ~= roomKey(room, level) then return end
        -- The native use has spawned its entrance by now. Other stairs on the floor are shared.
        for index = 0, room:GetGridSize() - 1 do
            if not dig.stairs[index] and isCrawlspaceEntrance(room:GetGridEntity(index)) then
                local entrances = shovelState().entrances
                entrances[dig.room] = entrances[dig.room] or {}
                local position = room:GetGridPosition(index)
                entrances[dig.room][tostring(index)] = { x = position.X, y = position.Y }
            end
        end
    end

    local function applyRewards(room, seen)
        local hasPedestal = false
        for _, entity in ipairs(Isaac.FindByType(pickupType, pedestalVariant, -1, false, false)) do
            local pickup = entity:ToPickup()
            local id = pickup.SubType
            if isOrdinary(id) then
                hasPedestal = true
                if seen[tostring(id)] then
                    local replacement = rollRoomItem(pickup.InitSeed, id, seen)
                    if replacement then
                        setItem(pickup, replacement, pickup.Touched)
                        id = replacement
                    end
                end
                seen[tostring(id)] = true
            end
        end
        if hasPedestal then return end

        local id = rollRoomItem(room:GetSpawnSeed(), nil, seen)
        if id then
            local position = room:FindFreePickupSpawnPosition(Isaac.GetPlayer(0).Position, 40, true)
            Isaac.Spawn(pickupType, pedestalVariant, id, position, Vector.Zero, nil)
            seen[tostring(id)] = true
        end
    end

    local function onNewRoom()
        restoreDigLimit()
        local room, level = game:GetRoom(), game:GetLevel()
        local previous = lastRoom
        lastRoom = { key = roomKey(room, level), index = level:GetCurrentRoomIndex() }
        if lastRoom.index ~= GridRooms.ROOM_DUNGEON_IDX or not previous then return end

        local state = getRunState().shovelCrawlspaces
        local entrances = state and state.entrances[previous.key]
        if not entrances then return end
        -- The destination room alone cannot tell us which entrance the player used.
        local position = level.DungeonReturnPosition
        local entered
        if previous.index == level.DungeonReturnRoomIndex then
            for index, entrance in pairs(entrances) do
                if entrance.x == position.X and entrance.y == position.Y then
                    entered = index
                    break
                end
            end
        elseif previous.index < 0 and position.X == 0 and position.Y == 0 then
            -- Vanilla stores the overworld return room instead when entering from an off-grid room.
            entered = previous.offGridStair
        end
        if not entered or not entrances[entered] then return end
        entrances[entered] = nil
        if not next(entrances) then state.entrances[previous.key] = nil end
        applyRewards(room, state.offered)
    end

    local function trackOffGridEntrance()
        if not lastRoom or lastRoom.index >= 0 or lastRoom.index == GridRooms.ROOM_DUNGEON_IDX then return end
        local state = getRunState().shovelCrawlspaces
        if not state or not state.entrances[lastRoom.key] then return end

        local room = game:GetRoom()
        local stair, nearbyStair
        local stairs, nearby = 0, 0
        for index = 0, room:GetGridSize() - 1 do
            if isCrawlspaceEntrance(room:GetGridEntity(index)) then
                stair, stairs = tostring(index), stairs + 1
                local position = room:GetGridPosition(index)
                for playerIndex = 0, game:GetNumPlayers() - 1 do
                    if position:DistanceSquared(Isaac.GetPlayer(playerIndex).Position) < 21 ^ 2 then
                        nearbyStair, nearby = stair, nearby + 1
                        break
                    end
                end
            end
        end
        -- Use the native entry distance to recognize a single nearby stair when there are several.
        lastRoom.offGridStair = (stairs == 1 and stair) or (nearby == 1 and nearbyStair) or nil
    end

    mod:AddPriorityCallback(ModCallbacks.MC_PRE_USE_ITEM, CallbackPriority.EARLY, restoreDigLimit)
    mod:AddPriorityCallback(ModCallbacks.MC_PRE_USE_ITEM, CallbackPriority.LATE, beforeDig, shovel)
    mod:AddPriorityCallback(ModCallbacks.MC_USE_ITEM, CallbackPriority.EARLY, afterDig, shovel)
    mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, onNewRoom)
    mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
        -- A later pre-use callback can cancel the item before MC_USE_ITEM fires.
        restoreDigLimit()
        trackOffGridEntrance()
    end)
    mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, restoreDigLimit)
    mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function()
        lastRoom, unlockedDig = nil, nil
        onNewRoom()
    end)
end
