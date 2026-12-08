local env = setmetatable({}, { __index = _ENV })
env.CollectibleType = { COLLECTIBLE_DATAMINER = 481 }
env.PlayerVariant = { PLAYER = 0, FOUND_SOUL = 2 }
env.EntityType = { ENTITY_PICKUP = 5 }
env.PickupVariant = { PICKUP_COLLECTIBLE = 100 }
env.ItemType = { ITEM_PASSIVE = 1, ITEM_ACTIVE = 3 }
env.ActiveSlot = { SLOT_PRIMARY = 0, SLOT_SECONDARY = 1, SLOT_POCKET = 2, SLOT_POCKET2 = 3 }
env.UseFlag = { USE_OWNED = 1 << 2, USE_NOANIM = 1 << 4, USE_CARBATTERY = 1 << 5 }
env.ModCallbacks = setmetatable({}, { __index = function(_, name) return name end })
env.CallbackPriority = { EARLY = -100, DEFAULT = 0, LATE = 100 }
env.CacheFlag = {
    CACHE_DAMAGE = 1, CACHE_FIREDELAY = 2, CACHE_SHOTSPEED = 4,
    CACHE_RANGE = 8, CACHE_SPEED = 16, CACHE_LUCK = 32,
}

local Events, Cache, Priority = env.ModCallbacks, env.CacheFlag, env.CallbackPriority
local dataminer, owned = env.CollectibleType.COLLECTIBLE_DATAMINER, env.UseFlag.USE_OWNED
local stats = {
    { "Speed", "MoveSpeed", Cache.CACHE_SPEED, 1, 0.2 },
    { "FireDelay", "MaxFireDelay", Cache.CACHE_FIREDELAY, 2.73, 0.5 },
    { "Damage", "Damage", Cache.CACHE_DAMAGE, 3.5, 1 },
    { "TearRange", "TearRange", Cache.CACHE_RANGE, 260, 100 },
    { "ShotSpeed", "ShotSpeed", Cache.CACHE_SHOTSPEED, 1, 0.2 },
    { "Luck", "Luck", Cache.CACHE_LUCK, 0, 1 },
}
local fullCache = Cache.CACHE_DAMAGE | Cache.CACHE_FIREDELAY | Cache.CACHE_SHOTSPEED
    | Cache.CACHE_RANGE | Cache.CACHE_SPEED | Cache.CACHE_LUCK

-- Each scripted stream models a known native shuffle. Both the item and an
-- independent clone can read the same stream, but only the item may consume it.
local draws = {}
local function stream(seed, values)
    for index, value in ipairs(values) do draws[seed + index - 1] = value end
end
stream(100, { 0, 4, 3, 1, 1, 8 })
stream(106, { 0, 4, 3, 1, 1, 8 })
stream(200, { 0, 4, 3, 2, 1 })
stream(300, { 0, 4, 3, 1, 1 })
stream(400, { 0, 4, 3, 1, 1, 8 })
stream(500, { 1, 4, 3, 2, 0 })
stream(600, { 0, 4, 3, 2, 1, 8 })
stream(700, { 0, 4, 3, 1, 1, 8 })

local function newRng(seed)
    local rng = { seed = seed, consumed = 0 }
    function rng:SetSeed(value, shift)
        assert(shift == 35, "clone the native item RNG with its shift index")
        self.seed = value
    end
    function rng:GetSeed() return self.seed end
    function rng:RandomInt(bound)
        local value = assert(draws[self.seed], "fixture has a value for each native draw")
        assert(value < bound, "native shuffle reads the specified decreasing bounds")
        self.seed, self.consumed = self.seed + 1, self.consumed + 1
        return value
    end
    return rng
end
env.RNG = function() return newRng(0) end

local callbacks, players, pedestals, run = {}, {}, {}, {}
local game = { frame = 1 }
function game:GetFrameCount() return self.frame end
function game:GetNumPlayers() return #players end
function game:GetRoom()
    return { GetSpawnSeed = function() return 17 end }
end
env.GetPtrHash = function(player) return player end
env.Isaac = {
    GetPlayer = function(index) return players[index + 1] end,
    DebugString = function() end,
    GetItemConfig = function()
        return { GetCollectible = function(_, id)
            local itemType = id == -7 and env.ItemType.ITEM_ACTIVE or env.ItemType.ITEM_PASSIVE
            return { Type = itemType }
        end }
    end,
    FindByType = function(kind, variant)
        assert(kind == env.EntityType.ENTITY_PICKUP and variant == env.PickupVariant.PICKUP_COLLECTIBLE,
            "compare collectible pedestals only")
        local found = {}
        for _, pickup in ipairs(pedestals) do
            if pickup:Exists() then found[#found + 1] = pickup end
        end
        return found
    end,
}
local mod = {}
function mod:AddPriorityCallback(event, priority, callback, filter)
    callbacks[event] = callbacks[event] or {}
    local entries = callbacks[event]
    entries[#entries + 1] = { callback = callback, filter = filter, priority = priority, order = #entries + 1 }
    table.sort(entries, function(a, b)
        if a.priority == b.priority then return a.order < b.order end
        return a.priority < b.priority
    end)
end
function mod:AddCallback(event, callback, filter) self:AddPriorityCallback(event, Priority.DEFAULT, callback, filter) end

local function emit(event, filter, ...)
    for _, entry in ipairs(callbacks[event] or {}) do
        if entry.filter == nil or entry.filter == filter then
            local result = entry.callback(mod, ...)
            if event == Events.MC_PRE_USE_ITEM or event == Events.MC_USE_ITEM then
                assert(result == nil, "leave the entire native item use in control")
            end
        end
    end
end

local function pedestal(id)
    local pickup = {
        SubType = id, Variant = env.PickupVariant.PICKUP_COLLECTIBLE,
        InitSeed = 1000 + #pedestals, data = {},
    }
    function pickup:ToPickup() return self end
    function pickup:GetData() return self.data end
    function pickup:Exists() return not self.removed end
    pedestals[#pedestals + 1] = pickup
    return pickup
end

local function newPlayer(seed, exact)
    local player = {
        InitSeed = seed, Variant = env.PlayerVariant.PLAYER, data = {},
        modifiers = {}, base = {}, flags = 0, nativeUses = 0, QueuedItem = {}, inventory = {}, actives = {},
    }
    for _, stat in ipairs(stats) do
        local name, _, _, base = table.unpack(stat)
        player.base[name], player.modifiers[name] = base, 0
        if exact then
            player["Get" .. name .. "Modifier"] = function(self) return self.modifiers[name] end
            player["Set" .. name .. "Modifier"] = function(self, value) self.modifiers[name] = value end
        end
    end
    function player:ToPlayer() return self end
    function player:GetData() return self.data end
    function player:GetCollectibleNum(id) return self.inventory[id & 0xffffffff] or 0 end
    function player:HasCollectible(id) return self:GetCollectibleNum(id) > 0 end
    function player:GetActiveItem(slot) return self.actives[slot] or 0 end
    function player:AddCacheFlags(flags) self.flags = self.flags | flags end
    function player:EvaluateItems()
        local flags = self.flags
        self.flags = 0
        for _, stat in ipairs(stats) do
            local name, property, flag, _, step = table.unpack(stat)
            if flags & flag ~= 0 then
                local value = self.base[name] + self.modifiers[name] * step
                if name == "Speed" then value = math.min(value, 2) end
                self[property] = name == "FireDelay" and (30 / value - 1) or value
                emit(Events.MC_EVALUATE_CACHE, flag, self, flag)
                if name == "FireDelay" then self[property] = math.max(self[property], -0.75) end
                if name == "Damage" and self.rockPeak then
                    self.rockPeak = math.max(self.rockPeak, self.Damage)
                    self.Damage = self.rockPeak
                end
            end
        end
    end
    players[#players + 1] = player
    return player
end

local function reeval(player)
    player:AddCacheFlags(fullCache)
    player:EvaluateItems()
end

local function playerTick(player)
    game.frame = game.frame + 1
    emit(Events.MC_POST_PEFFECT_UPDATE, player.Variant, player)
end

local function boot(continued, exact)
    callbacks = {}
    env.REPENTOGON = exact or nil
    local loadModule = assert(loadfile("mods/just-win3/content/scripts/dataminer.lua", "t", env))
    loadModule()(mod, game, function() return run end)
    emit(Events.MC_POST_GAME_STARTED, nil, continued)
    for _, player in ipairs(players) do
        reeval(player)
        playerTick(player)
    end
end

local function use(player, rng, positive, negative, conversions)
    local seed = rng:GetSeed()
    emit(Events.MC_PRE_USE_ITEM, dataminer, dataminer, rng, player, owned, 0)
    assert(rng:GetSeed() == seed, "prediction leaves the item RNG at its original seed")
    for bound = 6, 2, -1 do rng:RandomInt(bound) end
    player.modifiers[positive] = player.modifiers[positive] + 1
    player.modifiers[negative] = player.modifiers[negative] - 1
    player.nativeUses = player.nativeUses + 1
    reeval(player)
    if conversions then
        rng:RandomInt(16)
        for _, conversion in ipairs(conversions) do conversion[1].SubType = conversion[2] end
    end
    emit(Events.MC_USE_ITEM, dataminer, dataminer, rng, player, owned, 0)
    assert(rng:GetSeed() == seed + (conversions and 6 or 5), "only the original item consumes RNG")
    playerTick(player)
end

local function queuePickup(player, pickup, queuedId)
    local id = queuedId or pickup.SubType
    emit(Events.MC_PRE_PICKUP_COLLISION, pickup.Variant, pickup, player, false)
    pickup.SubType = 0
    player.QueuedItem.Item = { ID = id, IsCollectible = function() return true end }
    playerTick(player)
    return id
end

local function completePickup(player, id)
    player.QueuedItem.Item = nil
    local key = id & 0xffffffff
    player.inventory[key] = (player.inventory[key] or 0) + 1
    playerTick(player)
end

local function take(player, pickup, queuedId)
    completePickup(player, queuePickup(player, pickup, queuedId))
end

local checks = 0
local function close(observed, expected, label)
    assert(math.abs(observed - expected) < 0.001, label .. ": expected " .. expected .. ", got " .. observed)
    checks = checks + 1
end

local player = newPlayer(10)
local other = newPlayer(20)
boot(false)
local rng = newRng(100)
local signed, unsigned, unrelated = pedestal(10), pedestal(11), pedestal(-20)
use(player, rng, "Luck", "Damage", { { signed, -2 }, { unsigned, 0x80000003 } })
close(player.Damage, 3.5, "using Dataminer cancels its native damage penalty")
close(player.Luck, 0, "generating the native glitch does not award stats")
close(other.Damage, 3.5, "native stat cancellation affects only the Dataminer user")
reeval(player)
reeval(player)
close(player.Damage, 3.5, "cache updates before acquisition do not award stats")
emit(Events.MC_PRE_PICKUP_COLLISION, signed.Variant, signed, other, false)
playerTick(other)
close(other.Damage, 3.5, "an attempted pickup without engine acceptance gives no reward")
take(other, unrelated)
close(other.Damage, 3.5, "an unrelated native glitch gives no reward")
local signedId = queuePickup(other, signed, 0xfffffffe)
close(other.Damage, 3.5, "a queued glitch without confirmed ownership gives no reward")
completePickup(other, signedId)
close(other.Damage, 4.5, "the collector gains the deferred damage roll from a signed glitch")
close(other.Luck, 1, "the collector gains the deferred luck roll")
close(player.Damage, 3.5, "the player who used Dataminer is not rewarded for another player's pickup")
other.QueuedItem.Item = { ID = signedId, IsCollectible = function() return true end }
playerTick(other)
close(other.Damage, 4.5, "a repeated engine queue observation does not earn another reward")
take(player, unsigned)
close(player.Damage, 4.5, "each pedestal corrupted in the same activation grants its own pair")
close(player.Luck, 1, "a sibling glitch also grants its luck bonus")
player.QueuedItem.Item, other.QueuedItem.Item = nil, nil

other.inventory[signedId & 0xffffffff] = nil
playerTick(other)
close(other.Damage, 3.5, "a passive reroll removes the previous holder's bonus")
close(other.Luck, 0, "a passive reroll removes both stats tied to the lost item")
take(player, pedestal(signedId))
close(player.Damage, 5.5, "the two glitches from the same activation stack while held by one player")
close(player.Luck, 2, "both held glitches apply the selected pair")
player.inventory[signedId & 0xffffffff] = nil
playerTick(player)
close(player.Damage, 4.5, "losing one held glitch leaves the other item's damage intact")
close(player.Luck, 1, "losing one held glitch leaves the other item's luck intact")

local canceled = newRng(300)
emit(Events.MC_PRE_USE_ITEM, dataminer, dataminer, canceled, player, owned, 0)
assert(canceled:GetSeed() == 300 and canceled.consumed == 0, "a canceled use does not consume item RNG")
playerTick(player)
emit(Events.MC_POST_UPDATE, nil)
reeval(player)
playerTick(player)
close(player.Damage, 4.5, "a canceled use does not modify persisted correction or the held buff")

local secondUsePickup = pedestal(12)
use(player, rng, "Luck", "Damage", { { secondUsePickup, 0x80000004 } })
close(player.Damage, 4.5, "a second use still leaves damage unchanged before pickup")
close(player.Luck, 1, "a second use still leaves luck unchanged before pickup")
assert(player.nativeUses == 2 and rng.consumed == 12, "two native uses consume exactly two shuffles and their pedestal draws")

local previous = player
players = {}
player = newPlayer(10)
player.modifiers, player.inventory = previous.modifiers, previous.inventory
boot(true)
close(player.Damage, 4.5, "continued run restores the bonus for the held item and the native cancellations")
close(player.Luck, 1, "continued run restores the held luck and the signed luck cancellations")
take(player, secondUsePickup, -2147483644)
close(player.Damage, 5.5, "continued run preserves the offer for an unsigned pedestal picked up as signed")
close(player.Luck, 2, "the second activation's item grants another pair while held")
player.base.Damage = 6
reeval(player)
playerTick(player)
close(player.Damage, 8, "ordinary future stat changes stack with the held boosts")

run, players = {}, {}
local tearsPlayer = newPlayer(30)
tearsPlayer.base.FireDelay = 0.25
boot(false)
local lateTearRates = {}
mod:AddPriorityCallback(Events.MC_EVALUATE_CACHE, Priority.LATE, function(_, evaluated, flag)
    if evaluated == tearsPlayer and flag == Cache.CACHE_FIREDELAY then
        lateTearRates[#lateTearRates + 1] = 30 / (evaluated.MaxFireDelay + 1)
    end
end)
use(tearsPlayer, newRng(200), "Luck", "FireDelay")
assert(#lateTearRates > 0, "the fixture sampled fire rate during native evaluation")
for _, rate in ipairs(lateTearRates) do
    close(rate, 0.25, "Rock Bottom's later cache phase sees neither underflow nor an early gain")
end
close(30 / (tearsPlayer.MaxFireDelay + 1), 0.25, "a no-target use cancels its signed tears loss")
close(tearsPlayer.Luck, 0, "a no-target use cancels its native increase as well")
reeval(tearsPlayer)
close(30 / (tearsPlayer.MaxFireDelay + 1), 0.25, "the tears cancellation survives the next cache pass")
local tearsPickup = pedestal(14)
use(tearsPlayer, newRng(600), "Luck", "FireDelay", { { tearsPickup, -6 } })
close(30 / (tearsPlayer.MaxFireDelay + 1), 0.25, "a converted pedestal still leaves tears unchanged until pickup")
take(tearsPlayer, tearsPickup)
close(30 / (tearsPlayer.MaxFireDelay + 1), 0.75, "acquiring the glitched item awards the deferred signed tears bonus")

run, players = {}, {}
local exactPlayer = newPlayer(40, true)
boot(false, true)
local exactPickup = pedestal(13)
use(exactPlayer, newRng(400), "Luck", "Damage", { { exactPickup, -5 } })
close(exactPlayer.modifiers.Damage, 0, "the REPENTOGON path restores the native damage counter")
close(exactPlayer.modifiers.Luck, 0, "the REPENTOGON path restores the native luck counter")
close(exactPlayer.Damage, 3.5, "the exact route defers its bonus until acquisition")
close(exactPlayer.Luck, 0, "the exact route defers both stats")
take(exactPlayer, exactPickup)
close(exactPlayer.modifiers.Damage, 0, "a held bonus does not persist in the native damage counter")
close(exactPlayer.modifiers.Luck, 0, "a held bonus does not persist in the native luck counter")
close(exactPlayer.Damage, 4.5, "the exact route applies the damage bonus once while held")
close(exactPlayer.Luck, 1, "the exact route applies the luck bonus once while held")
exactPlayer.inventory[(-5) & 0xffffffff] = nil
playerTick(exactPlayer)
close(exactPlayer.Damage, 3.5, "the exact route drops its damage bonus without the item")

run, players = {}, {}
local cappedPlayer = newPlayer(50)
cappedPlayer.base.Speed = 2.3
boot(false)
use(cappedPlayer, newRng(500), "Luck", "Speed")
cappedPlayer.base.Speed = 1
reeval(cappedPlayer)
close(cappedPlayer.MoveSpeed, 1, "a native speed cap hiding the loss still cancels the negative modifier")

run, players = {}, {}
local partlyCappedPlayer = newPlayer(60)
partlyCappedPlayer.base.Speed = 2.1
boot(false)
use(partlyCappedPlayer, newRng(500), "Luck", "Speed")
partlyCappedPlayer.base.Speed = 1
reeval(partlyCappedPlayer)
close(partlyCappedPlayer.MoveSpeed, 1, "a partial speed loss at the cap still cancels the full negative modifier")

run, players, pedestals = {}, {}, {}
local directPlayer = newPlayer(70)
boot(false)
local activePickup, passivePickup = pedestal(15), pedestal(17)
use(directPlayer, newRng(700), "Luck", "Damage", { { activePickup, -7 }, { passivePickup, -11 } })
emit(Events.MC_PRE_PICKUP_COLLISION, activePickup.Variant, activePickup, directPlayer, false)
playerTick(directPlayer)
close(directPlayer.Damage, 3.5, "colliding with the pedestal without picking it up gives no active bonus")
emit(Events.MC_PRE_PICKUP_COLLISION, activePickup.Variant, activePickup, directPlayer, false)
directPlayer.actives[env.ActiveSlot.SLOT_POCKET2] = 0xfffffff9
activePickup.SubType = 0
playerTick(directPlayer)
close(directPlayer.Damage, 4.5, "an unsigned pocket active matches the signed Dataminer item")
close(directPlayer.Luck, 1, "holding the glitched active applies both stats")
take(directPlayer, passivePickup)
close(directPlayer.Damage, 5.5, "the glitched active stacks with the held passive")

local primary, pocket = env.ActiveSlot.SLOT_PRIMARY, env.ActiveSlot.SLOT_POCKET2
directPlayer.actives[pocket], directPlayer.actives[primary] = nil, -7
playerTick(directPlayer)
close(directPlayer.Damage, 5.5, "moving the same active between slots does not change its bonus")
directPlayer.actives[primary] = 93
playerTick(directPlayer)
close(directPlayer.Damage, 4.5, "swapping away the active removes only its damage")
close(directPlayer.Luck, 1, "swapping away the active preserves the other glitch's luck")
directPlayer.actives[primary] = 0xfffffff9
playerTick(directPlayer)
playerTick(directPlayer)
close(directPlayer.Damage, 5.5, "reacquiring the active restores exactly one damage bonus")
close(directPlayer.Luck, 2, "reacquiring the active restores exactly one luck bonus")

run, players, pedestals = {}, {}, {}
local rockPlayer = newPlayer(75)
rockPlayer.rockPeak = rockPlayer.base.Damage
boot(false)
local rockPickup = pedestal(18)
use(rockPlayer, newRng(700), "Luck", "Damage", { { rockPickup, -12 } })
take(rockPlayer, rockPickup)
close(rockPlayer.Damage, 4.5, "held damage is applied on top of the Rock Bottom floor")
close(rockPlayer.rockPeak, 3.5, "Rock Bottom never records temporary held damage as a new peak")
rockPlayer.inventory[(-12) & 0xffffffff] = nil
rockPlayer.base.Damage = 2.5
playerTick(rockPlayer)
close(rockPlayer.Damage, 3.5, "losing the glitch leaves the original Rock Bottom floor")

run, players, pedestals = {}, {}, {}
local rerollPlayer = newPlayer(80)
boot(false)
local rerolled = pedestal(16)
local rerollRng = newRng(100)
use(rerollPlayer, rerollRng, "Luck", "Damage", { { rerolled, -8 } })
use(rerollPlayer, rerollRng, "Luck", "Damage", { { rerolled, -9 } })
take(rerollPlayer, pedestal(-8))
close(rerollPlayer.Damage, 4.5, "a surviving copy of an older Dataminer glitch retains its bonus")
take(rerollPlayer, rerolled)
close(rerollPlayer.Damage, 5.5, "a newly corrupted glitch also applies its own held bonus")
take(rerollPlayer, pedestal(-8))
close(rerollPlayer.Damage, 5.5, "copies of the same native glitch ID never multiply its held bonus")

local legacyId = -13
run = {
    ["90"] = { Damage = 2, Luck = -1 },
    offers = { [tostring(legacyId & 0xffffffff)] = "1" },
    rewards = { ["1"] = { increases = { { flag = Cache.CACHE_DAMAGE, amount = 1 }, { flag = Cache.CACHE_LUCK, amount = 1 } } } },
}
players, pedestals = {}, {}
local legacyPlayer = newPlayer(90)
legacyPlayer.modifiers.Damage = -1
legacyPlayer.modifiers.Luck = 1
boot(true)
close(legacyPlayer.Damage, 4.5, "an old run preserves an unattributed permanent bonus")
close(legacyPlayer.Luck, 0, "an old run preserves its signed native cancellation")
take(legacyPlayer, pedestal(legacyId))
close(legacyPlayer.Damage, 5.5, "an old outstanding offer gains a held bonus")
legacyPlayer.inventory[legacyId & 0xffffffff] = nil
playerTick(legacyPlayer)
close(legacyPlayer.Damage, 4.5, "dropping the migrated item clears only the attributable held bonus")

local descriptions = { en_us = {}, zh_cn = {} }
env.EID = {
    ItemNames = { en_us = { [dataminer] = "Dataminer" }, zh_cn = { [dataminer] = "现有数据矿工译名" } },
}
function env.EID:addCollectible(id, description, name, language)
    if name then self.ItemNames[language][id] = name end
    local localization = assert(descriptions[language], "use a language key registered by EID Online+")
    assert(id == dataminer and not localization[id], "register the native description once per supported language")
    localization[id] = description
end
boot(false)
emit(Events.MC_POST_GAME_STARTED, nil, true)
assert(descriptions.en_us[dataminer] and descriptions.zh_cn[dataminer],
    "Dataminer's descriptions register in both EID languages")
assert(descriptions.en_us[dataminer]:find("while held", 1, true) and descriptions.zh_cn[dataminer]:find("持有", 1, true),
    "both localized descriptions explain that the bonus lasts while held")
assert(env.EID.ItemNames.en_us[dataminer] == "Dataminer" and env.EID.ItemNames.zh_cn[dataminer] == "现有数据矿工译名",
    "the native collectible retains EID's names and translations")

print("just-win3 Dataminer spec passed (" .. checks .. " numerical checks)")
