local poolItems = include("scripts/ultimate-pools")
local pools = {
    ItemPoolType.POOL_TREASURE,
    ItemPoolType.POOL_DEVIL,
    ItemPoolType.POOL_ANGEL,
    ItemPoolType.POOL_SECRET,
    ItemPoolType.POOL_ULTRA_SECRET,
}
local pickupType = EntityType.ENTITY_PICKUP
local collectibleVariant = PickupVariant.PICKUP_COLLECTIBLE
local rewards = {}

local function appendRandomOrder(target, ids, rng)
    for index = #ids, 1, -1 do
        local chosen = 1 + rng:RandomInt(index)
        target[#target + 1] = ids[chosen]
        ids[chosen] = ids[index]
    end
end

local function getCandidates(itemPool, config, pool, rng)
    local available, locked, availableSet = {}, {}, {}
    for _, id in ipairs(poolItems[pool]) do
        local item = config:GetCollectible(id)
        if item and item.Quality == 4 then
            if item:IsAvailable() then
                available[#available + 1] = id
                availableSet[id] = true
            else
                locked[#locked + 1] = id
            end
        end
    end

    local native
    if #available > 0 then
        local default = CollectibleType.COLLECTIBLE_BREAKFAST
        for _ = 1, 24 do
            -- Supply an explicit non-Q4 default so native probes never draw from an unrelated pool.
            local seed = rng:Next() & 0x7fffffff
            local id = itemPool:GetCollectible(pool, false, seed == 0 and 1 or seed, default)
            if id == default then break end
            if availableSet[id] then
                native = id
                break
            end
        end
    end

    local order = {}
    if native then
        order[1] = native
        for index, id in ipairs(available) do
            if id == native then
                table.remove(available, index)
                break
            end
        end
    end
    appendRandomOrder(order, available, rng)
    local availableCount = #order
    appendRandomOrder(order, locked, rng)
    return { order = order, availableCount = availableCount }
end

local function findDistinct(candidates, selected, used, index, includeLocked)
    if index > #candidates then return true end
    local group = candidates[index]
    local count = includeLocked and #group.order or group.availableCount
    for choice = 1, count do
        local id = group.order[choice]
        if not used[id] then
            selected[index], used[id] = id, true
            if findDistinct(candidates, selected, used, index + 1, includeLocked) then return true end
            selected[index], used[id] = nil, nil
        end
    end
    return false
end

function rewards.draw(game, rng)
    local itemPool, config = game:GetItemPool(), Isaac.GetItemConfig()
    local candidates, selected = {}, {}
    local allHaveAvailable = true
    for index, pool in ipairs(pools) do
        local group = getCandidates(itemPool, config, pool, rng)
        if #group.order == 0 then return end
        if group.availableCount == 0 then allHaveAvailable = false end
        candidates[index] = group
    end
    if allHaveAvailable and findDistinct(candidates, selected, {}, 1, false) then return selected end
    if findDistinct(candidates, selected, {}, 1, true) then return selected end
end

local function isFree(position, blocked)
    for _, obstacle in ipairs(blocked) do
        if (position - obstacle.position):LengthSquared() < obstacle.radiusSquared then return false end
    end
    return true
end

local function isUsable(room, position, blocked)
    return room:IsPositionInRoom(position, 16)
        and room:GetGridCollisionAtPos(position) == GridCollisionClass.COLLISION_NONE
        and isFree(position, blocked)
end

local function findPositions(room, center, blocked, count)
    local tiles = {}
    for gridIndex = 0, room:GetGridSize() - 1 do
        local position = room:GetGridPosition(gridIndex)
        if isUsable(room, position, blocked) then
            tiles[#tiles + 1] = { position = position, gridIndex = gridIndex,
                distance = (position - center):LengthSquared() }
        end
    end

    table.sort(tiles, function(a, b)
        if a.distance == b.distance then return a.gridIndex < b.gridIndex end
        return a.distance < b.distance
    end)

    local positions = {}
    for index = 1, math.min(count, #tiles) do
        local position = tiles[index].position
        positions[index] = position
        blocked[#blocked + 1] = { position = position, radiusSquared = 32 * 32 }
    end
    if #positions == count then return positions end

    -- Explicit offsets also work when a narrow room's free-tile helper would snap back to its center.
    for radius = 42, 162, 20 do
        for angle = 0, 315, 45 do
            local position = center + Vector.FromAngle(angle) * radius
            if isUsable(room, position, blocked) then
                positions[#positions + 1] = position
                if #positions == count then return positions end
                blocked[#blocked + 1] = { position = position, radiusSquared = 32 * 32 }
            end
        end
    end
end

function rewards.spawn(game, ids, center)
    if #ids ~= #pools then return false end
    local room = game:GetRoom()
    local blocked, usedGroups = {}, {}
    for _, entity in ipairs(Isaac.FindByType(pickupType, -1, -1, false, false)) do
        local pickup = entity:ToPickup()
        if pickup then
            usedGroups[pickup.OptionsPickupIndex] = true
            blocked[#blocked + 1] = { position = pickup.Position, radiusSquared = 32 * 32 }
        end
    end
    for index = 0, game:GetNumPlayers() - 1 do
        blocked[#blocked + 1] = { position = Isaac.GetPlayer(index).Position, radiusSquared = 40 * 40 }
    end
    local positions = findPositions(room, center or room:GetCenterPos(), blocked, #ids)
    if not positions then return false end

    local group, spawned = 1, {}
    while usedGroups[group] do group = group + 1 end
    for index, id in ipairs(ids) do
        local entity = Isaac.Spawn(pickupType, collectibleVariant, id, positions[index], Vector.Zero, nil)
        local pickup = entity and entity:ToPickup()
        if pickup and (pickup.Variant ~= collectibleVariant or pickup.SubType ~= id) then
            pickup:Morph(pickupType, collectibleVariant, id, false, true, true)
        end
        if not pickup or pickup.Variant ~= collectibleVariant or pickup.SubType ~= id then
            if entity then entity:Remove() end
            for _, option in ipairs(spawned) do option:Remove() end
            return false
        end
        spawned[index] = pickup
    end

    for _, pickup in ipairs(spawned) do
        pickup.OptionsPickupIndex = group
        pickup.ShopItemId = -1
        pickup.Price = 0
        pickup.AutoUpdatePrice = false
    end
    return true
end

return rewards
