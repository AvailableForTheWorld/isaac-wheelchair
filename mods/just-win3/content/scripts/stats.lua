local C = CollectibleType
local Cache = CacheFlag
local Callbacks = ModCallbacks
local Weapons = WeaponType

local foodItems = {
    C.COLLECTIBLE_LUNCH, C.COLLECTIBLE_DINNER, C.COLLECTIBLE_DESSERT, C.COLLECTIBLE_BREAKFAST,
    C.COLLECTIBLE_ROTTEN_MEAT, C.COLLECTIBLE_SNACK, C.COLLECTIBLE_MIDNIGHT_SNACK, C.COLLECTIBLE_SUPPER,
}
local tearsFoods = { C.COLLECTIBLE_LUNCH, C.COLLECTIBLE_DINNER, C.COLLECTIBLE_SUPPER }
local rockStats = {
    [Cache.CACHE_DAMAGE] = "Damage",
    [Cache.CACHE_FIREDELAY] = "MaxFireDelay",
    [Cache.CACHE_SHOTSPEED] = "ShotSpeed",
    [Cache.CACHE_RANGE] = "TearRange",
    [Cache.CACHE_SPEED] = "MoveSpeed",
    [Cache.CACHE_LUCK] = "Luck",
}
local rockFlags = Cache.CACHE_DAMAGE | Cache.CACHE_FIREDELAY | Cache.CACHE_SHOTSPEED
    | Cache.CACHE_RANGE | Cache.CACHE_SPEED | Cache.CACHE_LUCK
local megaMushStats = { Damage = true, TearRange = true, MaxFireDelay = true }
local megaMushDamageMultiplier = 4
local rockDamageFactors = {
    { C.COLLECTIBLE_CRICKETS_HEAD, 2 },
    { C.COLLECTIBLE_MAGIC_MUSHROOM, 2 },
    { C.COLLECTIBLE_SACRED_HEART, 2.5, 1 },
    { C.COLLECTIBLE_CROWN_OF_LIGHT, 2, 1 },
}
-- Leave room for downstream damage multipliers in the engine's 32-bit floats.
local maxRockDamage = 1e30

local function ownedCopies(player, ids)
    local copies = 0
    for _, id in ipairs(ids) do copies = copies + player:GetCollectibleNum(id) end
    return copies
end

local function fireRate(delay)
    return 30 / math.max(0.25, delay + 1)
end

local function statWithoutHeldGlitches(player, property)
    local base = player:GetData().JustWin3DataminerBase
    if base and base[property] then return base[property] end
    if property == "MaxFireDelay" then return fireRate(player.MaxFireDelay) end
    return player[property]
end

local function baseFireRate(tears)
    local delay
    if tears >= 0 then
        delay = math.max(5, 16 - 6 * math.sqrt(1 + 1.3 * tears))
    elseif tears > -1 / 1.3 then
        delay = 16 - 6 * math.sqrt(1 + 1.3 * tears) - 6 * tears
    else
        delay = 16 - 6 * tears
    end
    return fireRate(delay)
end

local function removeFoodTears(rate, foodTears)
    if foodTears == 0 or rate > 5.001 then return rate end

    -- The inventory contributes the old bonuses before the vanilla tears curve and its cap.
    local low, high = -100, (121 / 36 - 1) / 1.3
    for _ = 1, 24 do
        local middle = (low + high) / 2
        if baseFireRate(middle) < rate then low = middle else high = middle end
    end
    return baseFireRate(high - foodTears)
end

local function crownActive(player)
    return player:GetEffects():HasCollectibleEffect(C.COLLECTIBLE_CROWN_OF_LIGHT)
end

local function stackedDamageMultiplier(player)
    local cricket = player:GetCollectibleNum(C.COLLECTIBLE_CRICKETS_HEAD)
    local mushroom = player:GetCollectibleNum(C.COLLECTIBLE_MAGIC_MUSHROOM)
    return 2 ^ (cricket + mushroom)
end

local function damageMultiplier(player)
    local multiplier = stackedDamageMultiplier(player)
    return multiplier == 1 and 1 or multiplier / 1.5
end

local function rockDamageMultipliers(player, stat, observed)
    local copies = stat.damageCopies or {}
    local current, earned = 1, 1
    for _, item in ipairs(rockDamageFactors) do
        local id, factor, limit = table.unpack(item)
        local count = math.min(player:GetCollectibleNum(id, true), limit or math.huge)
        local key = tostring(id)
        local recorded = copies[key] or 0
        current = current * factor ^ count
        if observed and count > recorded then earned = earned * factor ^ (count - recorded) end
        copies[key] = math.max(recorded, count)
    end
    stat.damageCopies = copies
    return current, earned
end

local function damageWithoutMegaMush(stat, raw, giant)
    if not giant then
        stat.normalDamage, stat.mushDamageOffset = raw, nil
        return raw
    end

    local scaledBack = raw / megaMushDamageMultiplier
    if not stat.mushDamageOffset then
        -- Some flat bonuses and weapon effects are applied after the multiplier.
        -- Pair the first giant sample with the damage measured just before using it.
        -- Keep that offset through the transformation to estimate later raw damage.
        stat.mushDamageOffset = (stat.normalDamage or scaledBack) - scaledBack
    end
    return math.max(0, scaledBack + stat.mushDamageOffset)
end

local function applyDamage(player, intermediateStats)
    local damage = player.Damage
    if player:HasCollectible(C.COLLECTIBLE_20_20) then damage = damage / 0.8 end
    if intermediateStats then
        player.Damage = damage
        return
    end

    local multiplier = damageMultiplier(player)
    if player:HasCollectible(C.COLLECTIBLE_CROWN_OF_LIGHT) and not crownActive(player) then
        multiplier = multiplier * 2
    end
    if player:HasCollectible(C.COLLECTIBLE_SACRED_HEART) then
        -- Sacred Heart adds its flat point after multiplying its input by 2.3.
        player.Damage = 1 + (damage - 1) * multiplier * (2.5 / 2.3)
    else
        player.Damage = damage * multiplier
    end
end

local function restoreHaemolacria(player, rate, brimWeapon)
    -- Undo the multipliers that run after Haemolacria before subtracting its delay.
    -- Brimstone and Dr. Fetus add extra delay to their arcing-tear interactions.
    local hasBrimstone = player:HasCollectible(C.COLLECTIBLE_BRIMSTONE)
    local cSection = player:HasWeaponType(Weapons.WEAPON_FETUS)
    local lungs = player:HasWeaponType(Weapons.WEAPON_MONSTROS_LUNGS)
    local bombs = player:HasWeaponType(Weapons.WEAPON_BOMBS)
    local extraDelay = hasBrimstone and 20 or player:HasCollectible(C.COLLECTIBLE_DR_FETUS) and 10 or 0
    if lungs then extraDelay = extraDelay / 2 end
    local delay = (cSection and 4 or 10) + extraDelay

    local lateMultiplier = brimWeapon and 1 / 3 or bombs and 0.4 or 1
    if lungs then lateMultiplier = lateMultiplier / 4.3 end
    if player:HasCollectible(C.COLLECTIBLE_EVES_MASCARA) then lateMultiplier = lateMultiplier * 0.66 end
    if player:HasCollectible(C.COLLECTIBLE_ALMOND_MILK) then
        lateMultiplier = lateMultiplier * 4
    elseif player:HasCollectible(C.COLLECTIBLE_SOY_MILK) then
        lateMultiplier = lateMultiplier * 5.5
    end

    local restoredDelay = 30 * lateMultiplier / rate - delay
    if restoredDelay < 0.25 then return rate end
    local restored = 30 / restoredDelay
    if not hasBrimstone and player:HasWeaponType(Weapons.WEAPON_TEARS) then restored = restored * 2 end
    return restored * lateMultiplier
end

local function applyFireRate(player, intermediateStats)
    local rate = fireRate(player.MaxFireDelay)
    local brimWeapon = player:HasWeaponType(Weapons.WEAPON_BRIMSTONE)
    if player:HasCollectible(C.COLLECTIBLE_HAEMOLACRIA) then
        rate = restoreHaemolacria(player, rate, brimWeapon)
    end
    if player:HasCollectible(C.COLLECTIBLE_BRIMSTONE) and brimWeapon then rate = rate * 3 end

    if player:HasCollectible(C.COLLECTIBLE_POLYPHEMUS)
        and not player:HasCollectible(C.COLLECTIBLE_20_20)
        and not player:HasCollectible(C.COLLECTIBLE_MUTANT_SPIDER)
        and not player:HasWeaponType(Weapons.WEAPON_FETUS)
    then
        local remainingMultiplier = player:HasCollectible(C.COLLECTIBLE_INNER_EYE) and 0.51 or 1
        rate = rate * remainingMultiplier / 0.42
    end

    if not intermediateStats then
        local sacredHearts = player:GetCollectibleNum(C.COLLECTIBLE_SACRED_HEART)
        rate = rate + 0.4 * sacredHearts
        if player:HasCollectible(C.COLLECTIBLE_BINGE_EATER) then
            local foodTears = 0.5 * ownedCopies(player, tearsFoods)
            rate = removeFoodTears(rate, foodTears) + foodTears
        end
        rate = rate + 0.5 * sacredHearts
    end

    player.MaxFireDelay = 30 / math.min(120, math.max(0.01, rate)) - 1
end

local function familiarShot(shot, damageField)
    local spawner = shot.SpawnerEntity
    local familiar = spawner and spawner:ToFamiliar()
    if not familiar and shot.Parent then familiar = shot.Parent:ToFamiliar() end
    if not familiar or not familiar.Player then return end

    local variant = familiar.Variant
    if variant ~= FamiliarVariant.INCUBUS and variant ~= FamiliarVariant.TWISTED_BABY then return end
    local kind = familiar.Player:GetPlayerType()
    local lilith = kind == PlayerType.PLAYER_LILITH or kind == PlayerType.PLAYER_LILITH_B
    local multiplier = lilith and 1.5 or (4 / 3)

    local data = shot:GetData()
    local current = shot[damageField]
    if not data.JustWin3FamiliarDamage or math.abs(current - data.JustWin3FamiliarDamage) > 0.0001 then
        shot[damageField] = current * multiplier
        data.JustWin3FamiliarDamage = shot[damageField]
    end
end

return function(mod, game, getRunState)
    local intermediateStats = REPENTOGON and Callbacks.MC_EVALUATE_STAT and EvaluateStatStage
    if intermediateStats then
        mod:AddCallback(Callbacks.MC_EVALUATE_STAT, function(_, player, _, tears)
            if player:HasCollectible(C.COLLECTIBLE_BINGE_EATER) then
                return tears - 0.5 * ownedCopies(player, tearsFoods)
            end
        end, EvaluateStatStage.TEARS_UP)
        mod:AddCallback(Callbacks.MC_EVALUATE_STAT, function(_, player, _, tears)
            local increase = 0.9 * player:GetCollectibleNum(C.COLLECTIBLE_SACRED_HEART)
            if player:HasCollectible(C.COLLECTIBLE_BINGE_EATER) then
                increase = increase + 0.5 * ownedCopies(player, tearsFoods)
            end
            return tears + increase
        end, EvaluateStatStage.FLAT_TEARS)
        mod:AddCallback(Callbacks.MC_EVALUATE_STAT, function(_, player, _, damage)
            local multiplier = damageMultiplier(player)
            if player:HasCollectible(C.COLLECTIBLE_CROWN_OF_LIGHT) and not crownActive(player) then
                multiplier = multiplier * 2
            end
            if player:HasCollectible(C.COLLECTIBLE_SACRED_HEART) then multiplier = multiplier * (2.5 / 2.3) end
            return damage * multiplier
        end, EvaluateStatStage.FLAT_DAMAGE)
    end

    mod:AddCallback(Callbacks.MC_EVALUATE_CACHE, function(_, player, flag)
        if flag == Cache.CACHE_DAMAGE then
            applyDamage(player, intermediateStats)
        elseif flag == Cache.CACHE_FIREDELAY then
            local delayItems = player:HasCollectible(C.COLLECTIBLE_POLYPHEMUS)
                or player:HasCollectible(C.COLLECTIBLE_BRIMSTONE)
                or player:HasCollectible(C.COLLECTIBLE_HAEMOLACRIA)
            if delayItems or not intermediateStats and (player:HasCollectible(C.COLLECTIBLE_SACRED_HEART)
                or player:HasCollectible(C.COLLECTIBLE_BINGE_EATER)) then
                applyFireRate(player, intermediateStats)
            end
        elseif flag == Cache.CACHE_SPEED and player.MoveSpeed < 2 and player:HasCollectible(C.COLLECTIBLE_BINGE_EATER) then
            player.MoveSpeed = math.min(2, player.MoveSpeed + 0.03 * ownedCopies(player, foodItems))
        end
    end)

    local function playerRockStats(player)
        local run = getRunState()
        if not run then return end
        local hash = GetPtrHash(player)
        for index = 0, game:GetNumPlayers() - 1 do
            if GetPtrHash(Isaac.GetPlayer(index)) == hash then
                run.rockBottom = run.rockBottom or {}
                local key = tostring(index)
                run.rockBottom[key] = run.rockBottom[key] or {}
                return run.rockBottom[key]
            end
        end
    end

    -- Void passes fresh flags to absorbed items, even during its Car Battery replay.
    mod:AddCallback(Callbacks.MC_PRE_USE_ITEM, function(_, _, _, player, flags)
        if flags & UseFlag.USE_VOID ~= 0 then return end
        player:GetData().JustWin3RockVoidBatteryFrame = flags & UseFlag.USE_CARBATTERY ~= 0
            and game:GetFrameCount() or nil
    end, C.COLLECTIBLE_VOID)

    mod:AddCallback(Callbacks.MC_USE_ITEM, function(_, _, _, player, flags)
        if flags & UseFlag.USE_VOID == 0 then player:GetData().JustWin3RockVoidBatteryFrame = nil end
    end, C.COLLECTIBLE_VOID)

    local function countsForMushBonuses(player, flags)
        if flags & UseFlag.USE_CARBATTERY ~= 0 or not player:HasCollectible(C.COLLECTIBLE_ROCK_BOTTOM) then return false end
        return flags & UseFlag.USE_VOID == 0 or player:GetData().JustWin3RockVoidBatteryFrame ~= game:GetFrameCount()
    end

    mod:AddCallback(Callbacks.MC_PRE_USE_ITEM, function(_, _, _, player, flags)
        if not countsForMushBonuses(player, flags) then return end
        local tracked = playerRockStats(player)
        if not tracked then return end
        player:GetData().JustWin3RockMushRange = tracked.TearRange and tracked.TearRange.peak
            or statWithoutHeldGlitches(player, "TearRange")
        if not player:GetEffects():HasCollectibleEffect(C.COLLECTIBLE_MEGA_MUSH) then
            player:AddCacheFlags(Cache.CACHE_DAMAGE)
            player:EvaluateItems()
        end
    end, C.COLLECTIBLE_MEGA_MUSH)

    mod:AddCallback(Callbacks.MC_USE_ITEM, function(_, _, _, player, flags)
        if not countsForMushBonuses(player, flags) then return end
        local data = player:GetData()
        local previousRange = data.JustWin3RockMushRange
        data.JustWin3RockMushRange = nil
        if not player:GetEffects():HasCollectibleEffect(C.COLLECTIBLE_MEGA_MUSH) then return end
        local tracked = playerRockStats(player)
        if not tracked then return end

        local range = tracked.TearRange or { peak = statWithoutHeldGlitches(player, "TearRange") }
        range.peak = math.max(range.peak, (previousRange or range.peak) + 80)
        tracked.TearRange = range
        -- The engine refreshes the damage cache after this callback.
        data.JustWin3RockMushUses = (data.JustWin3RockMushUses or 0) + 1
    end, C.COLLECTIBLE_MEGA_MUSH)

    -- This runs before the native Rock Bottom clamp. Keep the raw samples per
    -- player for this session so a continued save does not replay old gains.
    mod:AddPriorityCallback(Callbacks.MC_EVALUATE_CACHE, CallbackPriority.LATE, function(_, player, flag)
        local property = rockStats[flag]
        if not property or not player:HasCollectible(C.COLLECTIBLE_ROCK_BOTTOM) then return end
        local tracked = playerRockStats(player)
        if not tracked then return end

        local raw = property == "MaxFireDelay" and fireRate(player[property]) or player[property]
        local data = player:GetData()
        local samples = data.JustWin3RockSamples or {}
        local previous = samples[property]
        local giant = megaMushStats[property] and player:GetEffects():HasCollectibleEffect(C.COLLECTIBLE_MEGA_MUSH)
        local stat = tracked[property] or {}
        if property == "Damage" then
            raw = damageWithoutMegaMush(stat, raw, giant)
            giant = false
        end
        stat.peak = stat.peak or raw
        local rawPeakKey = giant and "giantRawPeak" or "rawPeak"
        local rawPeak = stat[rawPeakKey] or raw
        local count = player:GetCollectibleCount()
        local multiplier, earned = 1, 1
        if property == "Damage" then multiplier, earned = rockDamageMultipliers(player, stat, previous ~= nil) end

        -- Ignore recoveries to a previously observed native value. Actual new
        -- pickups can still add their gain even while the native stat is depressed.
        if previous and previous.giant == giant and raw > previous.raw + 0.0001 then
            local ratio = math.max(1, multiplier / previous.multiplier)
            if earned > 1 or (ratio == 1 and count > previous.count) then
                local gain = math.max(0, raw - previous.raw * ratio)
                local before = stat.peak
                stat.peak = stat.peak * earned + gain
                rawPeak = rawPeak * earned + gain
                if earned > 1 then
                    Isaac.DebugString(("[just-win3] Rock Bottom / damage multiplier x%.2f: %.2f -> %.2f")
                        :format(earned, before, stat.peak))
                end
            elseif ratio == 1 and raw > rawPeak + 0.0001 then
                stat.peak = stat.peak + raw - rawPeak
            end
        end
        stat[rawPeakKey] = math.max(rawPeak, raw)
        stat.peak = math.max(stat.peak, raw)
        if property == "Damage" then
            local uses = data.JustWin3RockMushUses
            data.JustWin3RockMushUses = nil
            if uses then
                local gain = raw * megaMushDamageMultiplier * uses
                stat.peak = stat.peak + gain
                Isaac.DebugString(("[just-win3] Rock Bottom / Mega Mush: +%.2f from %.2f base (frame %d)")
                    :format(gain, raw, game:GetFrameCount()))
            end
            stat.peak = math.min(maxRockDamage, stat.peak)
        end
        tracked[property] = stat
        samples[property] = { raw = raw, giant = giant, multiplier = multiplier, count = count }
        data.JustWin3RockSamples = samples

        local value = stat.peak
        player[property] = property == "MaxFireDelay" and (30 / value - 1) or value
    end)

    mod:AddCallback(Callbacks.MC_POST_GAME_STARTED, function()
        for index = 0, game:GetNumPlayers() - 1 do
            local data = Isaac.GetPlayer(index):GetData()
            data.JustWin3RockCount, data.JustWin3RockSamples, data.JustWin3RockMushRange = nil, nil, nil
            data.JustWin3RockVoidBatteryFrame, data.JustWin3RockMushUses = nil, nil
        end
    end)

    mod:AddCallback(Callbacks.MC_POST_PEFFECT_UPDATE, function(_, player)
        if player:HasCollectible(C.COLLECTIBLE_CROWN_OF_LIGHT) and not crownActive(player) then
            player:GetEffects():AddCollectibleEffect(C.COLLECTIBLE_CROWN_OF_LIGHT, true)
            player:AddCacheFlags(Cache.CACHE_DAMAGE | Cache.CACHE_SHOTSPEED | Cache.CACHE_TEARCOLOR)
            player:EvaluateItems()
        end

        local data = player:GetData()
        data.JustWin3RockMushRange = nil
        if player:HasCollectible(C.COLLECTIBLE_ROCK_BOTTOM) then
            local count = player:GetCollectibleCount()
            if data.JustWin3RockCount ~= count then
                data.JustWin3RockCount = count
                local tracked = playerRockStats(player)
                for _, property in pairs(rockStats) do
                    if tracked and not tracked[property] then
                        tracked[property] = { peak = statWithoutHeldGlitches(player, property) }
                    end
                end
                player:AddCacheFlags(rockFlags)
                player:EvaluateItems()
            end
        else
            data.JustWin3RockCount, data.JustWin3RockSamples = nil, nil
            data.JustWin3RockMushUses = nil
        end
    end)

    mod:AddCallback(Callbacks.MC_PRE_SPAWN_CLEAN_AWARD, function(_, _, position)
        local owner
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            if player:HasCollectible(C.COLLECTIBLE_CROWN_OF_LIGHT) and (not owner or player.Luck > owner.Luck) then
                owner = player
            end
        end
        if not owner then return end
        local luck = owner.Luck
        local baseChance, maxChance = 0.03125, 0.5
        local chance
        if luck < 0 then
            chance = maxChance / (16 - math.floor(luck))
        else
            local progress = math.min(1, luck / 15)
            -- A small quadratic contribution makes each point of luck worth slightly more.
            chance = baseChance + (maxChance - baseChance) * progress * (0.8 + 0.2 * progress)
        end
        if owner:GetCollectibleRNG(C.COLLECTIBLE_CROWN_OF_LIGHT):RandomFloat() < chance then
            Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF_SOUL,
                game:GetRoom():FindFreePickupSpawnPosition(position, 40, true), Vector.Zero, owner)
        end
    end)

    local slowColor = Color(1, 1, 1, 1)
    mod:AddCallback(Callbacks.MC_POST_UPDATE, function()
        if game:GetFrameCount() % 8 ~= 0 or game:GetRoom():IsClear() then return end
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            if player:HasCollectible(C.COLLECTIBLE_STOP_WATCH) then
                local source = EntityRef(player)
                for _, entity in ipairs(Isaac.GetRoomEntities()) do
                    if entity:IsActiveEnemy(false) and not entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
                        -- The native watch still applies its 0.8 global time scale.
                        entity:AddSlowing(source, 12, 0.625, slowColor)
                    end
                end
                return
            end
        end
    end)

    mod:AddCallback(Callbacks.MC_POST_TEAR_UPDATE, function(_, shot)
        familiarShot(shot, "CollisionDamage")
    end)
    mod:AddCallback(Callbacks.MC_POST_LASER_UPDATE, function(_, shot)
        familiarShot(shot, "CollisionDamage")
    end)
    mod:AddCallback(Callbacks.MC_POST_BOMB_UPDATE, function(_, shot)
        familiarShot(shot, "ExplosionDamage")
    end)
end
