local dataminer = CollectibleType.COLLECTIBLE_DATAMINER
local cb = ModCallbacks
local cache = CacheFlag
local pickupType, pedestalVariant = EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COLLECTIBLE
-- The native shuffle uses this order for the six stat modifiers.
local modifiers = {
    { flag = cache.CACHE_SPEED, property = "MoveSpeed", step = 0.2, native = "Speed" },
    { flag = cache.CACHE_FIREDELAY, property = "MaxFireDelay", step = 0.5, native = "FireDelay" },
    { flag = cache.CACHE_DAMAGE, property = "Damage", step = 1, native = "Damage" },
    { flag = cache.CACHE_RANGE, property = "TearRange", step = 100, native = "TearRange" },
    { flag = cache.CACHE_SHOTSPEED, property = "ShotSpeed", step = 0.2, native = "ShotSpeed" },
    { flag = cache.CACHE_LUCK, property = "Luck", step = 1, native = "Luck" },
}
local modifierByFlag, statFlags = {}, 0
for _, modifier in ipairs(modifiers) do
    modifierByFlag[modifier.flag] = modifier
    statFlags = statFlags | modifier.flag
end

local function readStat(player, modifier)
    local value = player[modifier.property]
    if modifier.flag == cache.CACHE_FIREDELAY then
        -- Vanilla can expose a signed delay before applying its final clamp.
        return value == -1 and 120 or 30 / (value + 1)
    end
    return value
end

local function addStat(player, modifier, raw, bonus)
    local value = raw + bonus
    if modifier.flag == cache.CACHE_FIREDELAY then
        value = 30 / math.max(0.01, math.min(120, value)) - 1
    elseif modifier.flag == cache.CACHE_SPEED and raw <= 2 then
        value = math.min(2, value)
    end
    player[modifier.property] = value
end

local function nativeAccess(player, modifier)
    if not REPENTOGON then return end
    local available, get, set = pcall(function()
        return player["Get" .. modifier.native .. "Modifier"], player["Set" .. modifier.native .. "Modifier"]
    end)
    if available and get and set then return get, set end
end

local function glitchKey(id)
    local subtype = id & 0xffffffff
    if subtype >= 0x80000000 then return tostring(subtype) end
end

local function trackGlitch(state, key, increases)
    state.items = state.items or {}
    if state.items[key] then return end
    local id = tonumber(key) - 0x100000000
    local item = Isaac.GetItemConfig():GetCollectible(id)
    if not item then return end
    state.items[key] = { active = item.Type == ItemType.ITEM_ACTIVE, increases = increases }
end

return function(mod, game, getRunState)
    local function bonusesFor(player, create)
        local state = getRunState()
        local key = tostring(player.InitSeed)
        if create then state[key] = state[key] or {} end
        return state[key]
    end

    local function syncHeldBonuses(player)
        if player.Variant ~= 0 then return end
        local data = player:GetData()
        local previous, items = data.JustWin3DataminerHeld, getRunState().items
        if not previous and not items then return end

        local held = {}
        if items then
            local activeCopies = {}
            for slot = ActiveSlot.SLOT_PRIMARY, ActiveSlot.SLOT_POCKET2 do
                local key = glitchKey(player:GetActiveItem(slot))
                if key and items[key] then activeCopies[key] = (activeCopies[key] or 0) + 1 end
            end
            for key, item in pairs(items) do
                local copies = activeCopies[key] or 0
                if not item.active and player:HasCollectible(tonumber(key) - 0x100000000, true) then
                    copies = 1
                end
                if copies > 0 then
                    for _, increase in ipairs(item.increases) do
                        local flag = increase.flag
                        held[flag] = (held[flag] or 0) + increase.amount * copies
                    end
                end
            end
        end

        local changed = 0
        for flag in pairs(modifierByFlag) do
            if (previous and previous[flag] or 0) ~= (held[flag] or 0) then changed = changed | flag end
        end
        data.JustWin3DataminerHeld = next(held) and held or nil
        if changed ~= 0 then
            player:AddCacheFlags(changed)
            player:EvaluateItems()
        end

        -- Apply after native cache processing so Rock Bottom cannot retain a dropped item's bonus.
        local dirty = (data.JustWin3DataminerDirty or 0) | changed
        data.JustWin3DataminerDirty = nil
        for flag, amount in pairs(held) do
            if dirty & flag ~= 0 then
                local modifier = modifierByFlag[flag]
                local base = readStat(player, modifier)
                data.JustWin3DataminerBase = data.JustWin3DataminerBase or {}
                data.JustWin3DataminerBase[modifier.property] = base
                addStat(player, modifier, base, amount)
            end
        end
    end

    mod:AddPriorityCallback(cb.MC_PRE_USE_ITEM, CallbackPriority.LATE, function(_, _, rng, player)
        if player.Variant ~= 0 then return end
        local seed = rng:GetSeed()
        local preview = RNG()
        preview:SetSeed(seed, 35)
        local order = { table.unpack(modifiers) }
        for index = #order, 2, -1 do
            local selected = preview:RandomInt(index) + 1
            order[index], order[selected] = order[selected], order[index]
        end

        local data = player:GetData()
        local flags = order[1].flag | order[2].flag
        local use = { changes = {}, flags = flags, rng = rng, pedestals = {} }
        for index = 1, 2 do
            local modifier = order[index]
            local get, set = nativeAccess(player, modifier)
            use.changes[modifier.flag] = {
                sign = index == 1 and 1 or -1, get = get, set = set, previous = get and get(player),
            }
        end
        data.JustWin3DataminerUse = use
        player:AddCacheFlags(flags)
        player:EvaluateItems()
        if rng:GetSeed() ~= seed then
            data.JustWin3DataminerUse = nil
            return
        end
        for _, pedestal in ipairs(Isaac.FindByType(pickupType, pedestalVariant)) do
            use.pedestals[GetPtrHash(pedestal)] = pedestal.SubType & 0xffffffff
        end
        use.expectedSeed = preview:GetSeed()
    end, dataminer)

    mod:AddPriorityCallback(cb.MC_EVALUATE_CACHE, CallbackPriority.EARLY, function(_, player, flag)
        local modifier = modifierByFlag[flag]
        if not modifier then return end
        local data = player:GetData()
        local base = data.JustWin3DataminerBase
        if base then base[modifier.property] = nil end
        local held = data.JustWin3DataminerHeld
        if held and held[flag] then data.JustWin3DataminerDirty = (data.JustWin3DataminerDirty or 0) | flag end
        local bonuses = bonusesFor(player)
        local bonus = bonuses and bonuses[modifier.property] or 0
        local use = data.JustWin3DataminerUse
        local change = use and use.changes[flag]
        if bonus == 0 and not change then return end
        local raw = readStat(player, modifier)
        if change then
            if not use.expectedSeed then
                change.before = raw
            elseif change.before and (change.delta or use.rng:GetSeed() == use.expectedSeed) then
                -- Hold both stats at their old values during native use, including for Rock Bottom.
                change.delta = change.delta or raw - change.before
                addStat(player, modifier, change.before, bonus)
                return
            end
        end
        if bonus ~= 0 then addStat(player, modifier, raw, bonus) end
    end)

    mod:AddPriorityCallback(cb.MC_USE_ITEM, CallbackPriority.EARLY, function(_, _, _, player)
        local data = player:GetData()
        local use = data.JustWin3DataminerUse
        data.JustWin3DataminerUse = nil
        if not use then return end

        local increases = {}
        for flag, change in pairs(use.changes) do
            local modifier = modifierByFlag[flag]
            local delta = change.delta or 0
            if flag == cache.CACHE_SPEED and change.before == 2 and change.delta and change.sign < 0 then
                -- A loss can be hidden above the speed cap, then reappear when speed changes later.
                delta = math.min(delta, -modifier.step)
            end
            if change.set and change.get(player) == change.previous + change.sign then
                change.set(player, change.previous)
            elseif delta ~= 0 then
                local bonuses = bonusesFor(player, true)
                local property = modifier.property
                bonuses[property] = (bonuses[property] or 0) - delta
            end
            local amount = delta * change.sign
            if amount < 0.0001 or amount == math.huge
                or flag == cache.CACHE_SPEED and amount < modifier.step then
                amount = modifier.step
            end
            increases[#increases + 1] = { flag = flag, amount = amount }
        end

        for _, pedestal in ipairs(Isaac.FindByType(pickupType, pedestalVariant)) do
            local before = use.pedestals[GetPtrHash(pedestal)]
            local after = pedestal.SubType & 0xffffffff
            local id = glitchKey(after)
            if before and before ~= 0 and before ~= after and id then
                trackGlitch(getRunState(), id, increases)
            end
        end

        player:AddCacheFlags(use.flags)
        player:EvaluateItems()
        syncHeldBonuses(player)
    end, dataminer)

    mod:AddPriorityCallback(cb.MC_POST_PEFFECT_UPDATE, CallbackPriority.LATE, function(_, player)
        -- A different mod can cancel the use after the pre-use snapshot.
        player:GetData().JustWin3DataminerUse = nil
        syncHeldBonuses(player)
    end)

    local registeredEID
    mod:AddCallback(cb.MC_POST_GAME_STARTED, function(_, continued)
        local state = getRunState()
        if continued and state.offers and state.rewards then
            for id, key in pairs(state.offers) do
                local reward = state.rewards[key]
                if reward then trackGlitch(state, id, reward.increases) end
            end
            state.offers, state.rewards, state.nextReward, state.pickups = nil, nil, nil, nil
        end
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            if continued and bonusesFor(player) then
                player:AddCacheFlags(statFlags)
                player:EvaluateItems()
            end
            syncHeldBonuses(player)
        end
        if not EID or registeredEID == EID or not EID.addCollectible then return end
        EID:addCollectible(dataminer, "Turns item pedestals into native glitched items#Each resulting item grants two stackable stat increases while held#Random tear effects and distortion for the room",
            nil, "en_us")
        EID:addCollectible(dataminer, "将底座道具变成原版故障道具#每持有一件由此生成的道具，就获得一份可叠加的随机双属性加成#本房间获得随机泪弹效果并使画面扭曲",
            nil, "zh_cn")
        registeredEID = EID
    end)
end
