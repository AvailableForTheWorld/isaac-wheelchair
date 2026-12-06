local supplies = {}
local pickup = PickupVariant
local heart = HeartSubType
local playerType = PlayerType
local richCoins, richBombs, richKeys = 15, 5, 5

local function rewardCount(luck, rng)
    local chance = math.max(0, math.min(1, 0.45 + 0.10 * luck))
    local count = 2
    for _ = 1, 3 do
        if rng:RandomFloat() < chance then count = count + 1 end
    end
    return count
end

local function goldChance(luck)
    return math.max(0, math.min(0.50, 0.08 + 0.04 * luck))
end

local function inspectPlayer(player)
    local kind = player:GetPlayerType()
    local taintedLost = kind == playerType.PLAYER_THELOST_B
    local lost = kind == playerType.PLAYER_THELOST or taintedLost
        or kind == playerType.PLAYER_JACOB2_B
    local keeper = kind == playerType.PLAYER_KEEPER or kind == playerType.PLAYER_KEEPER_B
    local bethany = kind == playerType.PLAYER_BETHANY
    local taintedBethany = kind == playerType.PLAYER_BETHANY_B
    local poopBombs = kind == playerType.PLAYER_BLUEBABY_B
    local red = player:GetHearts()
    local maxRed = player:GetEffectiveMaxHearts()
    local soul = player:GetSoulHearts()
    local state = {
        luck = player.Luck,
        health = red + soul,
        redMissing = not lost and not keeper and not taintedBethany and player:CanPickRedHearts() and maxRed - red or 0,
        soulSpace = not lost and not keeper and not bethany and player:CanPickSoulHearts()
            and player:GetHeartLimit() - maxRed - soul or 0,
        canUseGoldHeart = not lost and not keeper and player:CanPickGoldenHearts(),
        needsHolyCard = taintedLost,
        healingCoins = keeper and math.ceil(math.max(0, maxRed - red) / 2) or 0,
        bloodChargeMissing = taintedBethany and 4 - player:GetBloodCharge() or 0,
        soulChargeMissing = bethany and 4 - player:GetSoulCharge() or 0,
        keys = player:GetNumKeys(),
        goldenKey = player:HasGoldenKey(),
        bombs = player:GetNumBombs(),
        goldenBomb = player:HasGoldenBomb(),
        poopBombs = poopBombs,
        poopMissing = poopBombs and math.max(0, math.min(3, player:GetMaxPoopMana()) - player:GetPoopMana()) or 0,
        coins = player:GetNumCoins(),
        chargeMissing = 0,
        trinketSpace = 0,
        pocketSpace = 0,
        soulStones = {},
    }
    local config = Isaac.GetItemConfig()
    for id = Card.CARD_SOUL_ISAAC, Card.CARD_SOUL_JACOB do
        local stone = config:GetCard(id)
        if stone and stone:IsAvailable() then state.soulStones[#state.soulStones + 1] = id end
    end
    for slot = ActiveSlot.SLOT_PRIMARY, ActiveSlot.SLOT_POCKET2 do
        local item = player:GetActiveItem(slot)
        if item > 0 and player:NeedsCharge(slot) then
            local definition = config:GetCollectible(item)
            if definition then
                local missing = definition.MaxCharges - player:GetActiveCharge(slot)
                if definition.ChargeType == ItemConfig.CHARGE_TIMED then missing = math.min(6, missing) end
                state.chargeMissing = math.max(state.chargeMissing, missing)
            end
        end
    end
    for slot = 0, player:GetMaxTrinkets() - 1 do
        if player:GetTrinket(slot) == 0 then state.trinketSpace = state.trinketSpace + 1 end
    end
    if #Isaac.FindByType(EntityType.ENTITY_PICKUP, pickup.PICKUP_TRINKET) > 0 then
        state.trinketSpace = 0
    end

    -- Repentance counts a pocket active as a carried pocket item.
    for slot = 0, player:GetMaxPocketItems() - 1 do
        local card = player:GetCard(slot)
        if card == Card.CARD_HOLY then state.needsHolyCard = false end
        if card == 0 and player:GetPill(slot) == 0 then state.pocketSpace = state.pocketSpace + 1 end
    end
    if player:GetActiveItem(ActiveSlot.SLOT_POCKET) > 0 then state.pocketSpace = state.pocketSpace - 1 end
    if player:GetActiveItem(ActiveSlot.SLOT_POCKET2) > 0 then state.pocketSpace = state.pocketSpace - 1 end
    if state.needsHolyCard and #Isaac.FindByType(EntityType.ENTITY_PICKUP, pickup.PICKUP_TAROTCARD, Card.CARD_HOLY) > 0 then
        state.needsHolyCard = false
    end
    return state
end

local function pickBonus(candidates, offered, rng)
    local total = 0
    for _, candidate in ipairs(candidates) do
        if not offered[candidate[1]] then total = total + candidate[2] end
    end
    if total == 0 then return end

    local roll = rng:RandomInt(total)
    for _, candidate in ipairs(candidates) do
        if not offered[candidate[1]] then
            roll = roll - candidate[2]
            if roll < 0 then return candidate[1] end
        end
    end
end

local function chooseNeeded(state, offered, golden, rng)
    if state.healingCoins > 0 then return "coin" end
    if state.needsHolyCard then return "holyCard" end
    if state.redMissing > 0 then return "red" end
    if state.soulSpace > 0 and state.health < 4 then return "soul" end
    if state.keys == 0 and not state.goldenKey then return "key" end
    if state.poopMissing > 0 then return "poop" end
    if state.bombs == 0 and not state.goldenBomb and not state.poopBombs then return "bomb" end
    if state.coins <= richCoins then return state.coins <= richCoins - 5 and "nickel" or "coin" end
    if state.keys <= richKeys and not state.goldenKey then return "key" end
    if state.bombs <= richBombs and not state.goldenBomb and not state.poopBombs then return "bomb" end

    if state.soulSpace > 0 and not offered.soul then return "soul" end
    if golden then
        -- Gold hearts and gold trinkets are bonuses. They never replace needed healing.
        local bonus = pickBonus({
            { "trinket", 5 }, { "pill", 2 }, { "chest", 1 },
            { "goldHeart", state.canUseGoldHeart and 2 or 0 },
        }, offered, rng)
        if bonus then return bonus end
    end

    return pickBonus({
        { "card", state.pocketSpace > 0 and 5 or 3 },
        { #state.soulStones > 0 and "soulStone" or "rune", 5 },
        { "trinket", state.trinketSpace > 0 and 5 or 3 },
        { "battery", state.chargeMissing > 0 and 2 or 0 },
        { "soulCharge", state.soulChargeMissing > 0 and 3 or 0 },
        { "bloodCharge", state.bloodChargeMissing > 0 and 3 or 0 },
        { "pill", 1 },
    }, offered, rng) or "card"
end

local function projectReward(state, kind, golden)
    if kind == "red" then
        local amount = math.min(2, state.redMissing)
        state.redMissing = state.redMissing - amount
        state.health = state.health + amount
        return amount == 1 and heart.HEART_HALF or heart.HEART_FULL
    elseif kind == "soul" then
        local amount = math.min(2, state.soulSpace)
        state.soulSpace = state.soulSpace - amount
        state.health = state.health + amount
        return amount == 1 and heart.HEART_HALF_SOUL or heart.HEART_SOUL
    elseif kind == "coin" or kind == "nickel" then
        state.coins = state.coins + (kind == "nickel" and not golden and 5 or 1)
        state.healingCoins = math.max(0, state.healingCoins - 1)
    elseif kind == "key" then
        if golden then state.goldenKey = true else state.keys = state.keys + 1 end
    elseif kind == "bomb" then
        if golden then state.goldenBomb = true else state.bombs = state.bombs + 1 end
    elseif kind == "poop" then
        state.poopMissing = state.poopMissing - 1
    elseif kind == "battery" then
        state.chargeMissing = state.chargeMissing - 6
    elseif kind == "trinket" then
        state.trinketSpace = state.trinketSpace - 1
    elseif kind == "soulCharge" then
        state.soulChargeMissing = state.soulChargeMissing - 2
    elseif kind == "bloodCharge" then
        state.bloodChargeMissing = state.bloodChargeMissing - 2
    elseif kind == "holyCard" then
        state.needsHolyCard = false
    elseif kind == "card" or kind == "rune" or kind == "pill" or kind == "soulStone" then
        state.pocketSpace = state.pocketSpace - 1
    end
end

local function plan(state, rng)
    local rewards, offered = {}, {}
    for index = 1, rewardCount(state.luck, rng) do
        local golden = rng:RandomFloat() < goldChance(state.luck)
        local kind = chooseNeeded(state, offered, golden, rng)
        rewards[index] = { kind = kind, subtype = projectReward(state, kind, golden), golden = golden }
        offered[kind] = true
    end
    return rewards
end

local fixedPickups = {
    red = { pickup.PICKUP_HEART },
    soul = { pickup.PICKUP_HEART },
    goldHeart = { pickup.PICKUP_HEART, heart.HEART_GOLDEN },
    soulCharge = { pickup.PICKUP_HEART, heart.HEART_SOUL },
    bloodCharge = { pickup.PICKUP_HEART, heart.HEART_FULL },
    coin = { pickup.PICKUP_COIN, CoinSubType.COIN_PENNY },
    nickel = { pickup.PICKUP_COIN, CoinSubType.COIN_NICKEL },
    key = { pickup.PICKUP_KEY, KeySubType.KEY_NORMAL },
    bomb = { pickup.PICKUP_BOMB, BombSubType.BOMB_NORMAL },
    battery = { pickup.PICKUP_LIL_BATTERY, BatterySubType.BATTERY_NORMAL },
    poop = { pickup.PICKUP_POOP, PoopPickupSubType.POOP_SMALL },
    holyCard = { pickup.PICKUP_TAROTCARD, Card.CARD_HOLY },
}

local goldPickups = {
    coin = { pickup.PICKUP_COIN, CoinSubType.COIN_GOLDEN },
    nickel = { pickup.PICKUP_COIN, CoinSubType.COIN_GOLDEN },
    key = { pickup.PICKUP_KEY, KeySubType.KEY_GOLDEN },
    bomb = { pickup.PICKUP_BOMB, BombSubType.BOMB_GOLDEN },
    pill = { pickup.PICKUP_PILL, PillColor.PILL_GOLD },
    chest = { pickup.PICKUP_LOCKEDCHEST, ChestSubType.CHEST_CLOSED },
}

local function resolveReward(reward, soulStones, itemPool, rng)
    local kind = reward.kind
    local gold = reward.golden and goldPickups[kind]
    if gold then return gold[1], gold[2] end
    local fixed = fixedPickups[kind]
    if fixed then return fixed[1], reward.subtype or fixed[2] end

    local variant, subtype
    if kind == "trinket" then
        variant, subtype = pickup.PICKUP_TRINKET, itemPool:GetTrinket()
        if subtype and subtype > 0 and reward.golden then subtype = subtype | TrinketType.TRINKET_GOLDEN_FLAG end
    elseif kind == "soulStone" then
        return pickup.PICKUP_TAROTCARD, soulStones[1 + rng:RandomInt(#soulStones)]
    elseif kind == "pill" then
        variant, subtype = pickup.PICKUP_PILL, itemPool:GetPill(math.max(1, rng:Next()))
    else
        local rune = kind == "rune"
        variant, subtype = pickup.PICKUP_TAROTCARD, itemPool:GetCard(math.max(1, rng:Next()), not rune, rune, rune)
    end
    if subtype and subtype > 0 then return variant, subtype end
    return pickup.PICKUP_TAROTCARD, itemPool:GetCard(math.max(1, rng:Next()), true, false, false)
end

local function isFreeTile(room, position, positions)
    if not room:IsPositionInRoom(position, 12) or room:GetGridCollisionAtPos(position) ~= GridCollisionClass.COLLISION_NONE then
        return false
    end
    for _, other in ipairs(positions) do
        if (position - other):LengthSquared() < 26 * 26 then return false end
    end
    return true
end

local function findSpawnPosition(room, index, count, positions)
    local center = room:GetCenterPos()
    for step = 0, 11 do
        local offset = Vector.FromAngle(45 + 360 * (index - 1) / count + 30 * step) * (64 + 40 * (step // 4))
        local target = center + offset
        local position = room:FindFreePickupSpawnPosition(target, 0, true)
        if isFreeTile(room, position, positions) then return position end
        if isFreeTile(room, target, positions) then return target end
    end
    return room:FindFreePickupSpawnPosition(center, 0, true)
end

function supplies.spawn(game, player, rng)
    local room = game:GetRoom()
    local itemPool = game:GetItemPool()
    local state = inspectPlayer(player)
    local rewards = plan(state, rng)
    local positions = {}
    for _, entity in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP, -1)) do
        positions[#positions + 1] = entity.Position
    end
    for index, reward in ipairs(rewards) do
        local variant, subtype = resolveReward(reward, state.soulStones, itemPool, rng)
        local position = findSpawnPosition(room, index, #rewards, positions)
        positions[#positions + 1] = position
        Isaac.Spawn(EntityType.ENTITY_PICKUP, variant, subtype, position, Vector.Zero, player)
    end
    return #rewards
end

supplies.plan = plan
supplies.rewardCount = rewardCount
supplies.goldChance = goldChance

return supplies
