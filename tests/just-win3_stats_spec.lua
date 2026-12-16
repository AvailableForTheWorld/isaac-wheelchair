local function enum(names)
    local result = {}
    local value = 0
    for name in names:gmatch("%S+") do
        value = value + 1
        result[name] = value
    end
    return result
end

CollectibleType = enum([[
    COLLECTIBLE_LUNCH COLLECTIBLE_DINNER COLLECTIBLE_DESSERT COLLECTIBLE_BREAKFAST
    COLLECTIBLE_ROTTEN_MEAT COLLECTIBLE_SNACK COLLECTIBLE_MIDNIGHT_SNACK COLLECTIBLE_SUPPER
    COLLECTIBLE_CRICKETS_HEAD COLLECTIBLE_MAGIC_MUSHROOM COLLECTIBLE_CROWN_OF_LIGHT
    COLLECTIBLE_SACRED_HEART COLLECTIBLE_20_20 COLLECTIBLE_HAEMOLACRIA COLLECTIBLE_EVES_MASCARA
    COLLECTIBLE_BRIMSTONE COLLECTIBLE_DR_FETUS COLLECTIBLE_POLYPHEMUS COLLECTIBLE_MUTANT_SPIDER
    COLLECTIBLE_INNER_EYE COLLECTIBLE_BINGE_EATER COLLECTIBLE_ROCK_BOTTOM COLLECTIBLE_STOP_WATCH
    COLLECTIBLE_MEGA_MUSH COLLECTIBLE_VOID COLLECTIBLE_SOY_MILK COLLECTIBLE_ALMOND_MILK
]])
CacheFlag = {
    CACHE_DAMAGE = 1, CACHE_FIREDELAY = 2, CACHE_SHOTSPEED = 4, CACHE_RANGE = 8,
    CACHE_SPEED = 16, CACHE_LUCK = 32, CACHE_TEARCOLOR = 64,
}
ModCallbacks = enum([[
    MC_EVALUATE_CACHE MC_POST_PEFFECT_UPDATE MC_PRE_SPAWN_CLEAN_AWARD MC_POST_UPDATE
    MC_POST_TEAR_UPDATE MC_POST_LASER_UPDATE MC_POST_BOMB_UPDATE MC_PRE_USE_ITEM MC_USE_ITEM MC_POST_GAME_STARTED
]])
UseFlag = { USE_OWNED = 1 << 2, USE_CARBATTERY = 1 << 5, USE_VOID = 1 << 6 }
WeaponType = enum("WEAPON_TEARS WEAPON_BRIMSTONE WEAPON_FETUS WEAPON_MONSTROS_LUNGS WEAPON_BOMBS")
PlayerType = enum("PLAYER_ISAAC PLAYER_LILITH PLAYER_LILITH_B")
FamiliarVariant = enum("INCUBUS TWISTED_BABY")
CallbackPriority = { LATE = 100 }
EntityType = { ENTITY_PICKUP = 5 }
PickupVariant = { PICKUP_HEART = 10 }
HeartSubType = { HEART_SOUL = 3, HEART_HALF_SOUL = 8 }
EntityFlag = { FLAG_FRIENDLY = 1 }
EntityRef = function(entity) return { Entity = entity } end
Vector = { Zero = {} }
Color = function() return {} end
GetPtrHash = function(entity) return entity end

local checks = 0
local function close(observed, expected, label)
    assert(math.abs(observed - expected) < 0.001, label .. ": expected " .. expected .. ", got " .. observed)
    checks = checks + 1
end

local C, Cache, Callbacks = CollectibleType, CacheFlag, ModCallbacks
local callbacks, itemFilters, run = {}, {}, {}
local mod = {}
function mod:AddCallback(event, callback, filter)
    callbacks[event] = callbacks[event] or {}
    table.insert(callbacks[event], callback)
    itemFilters[callback] = filter
end
function mod:AddPriorityCallback(event, _, callback) self:AddCallback(event, callback) end

local player = { inventory = {}, weapons = {}, state = {}, effects = {}, kind = PlayerType.PLAYER_ISAAC }
function player:GetCollectibleNum(id) return self.inventory[id] or 0 end
function player:HasCollectible(id) return self:GetCollectibleNum(id) > 0 end
function player:GetCollectibleCount()
    local count = 0
    for _, copies in pairs(self.inventory) do count = count + copies end
    return count
end
function player:HasWeaponType(id) return self.weapons[id] == true end
function player:GetEffects() return self.effects end
function player.effects:HasCollectibleEffect(id) return self[id] == true end
function player.effects:AddCollectibleEffect(id) self[id] = true end
function player:AddCacheFlags() end
function player:EvaluateItems() end
function player:GetPlayerType() return self.kind end
function player:GetData() return self.state end
function player:GetCollectibleRNG()
    return { RandomFloat = function() return self.roll end }
end

local spawned, roomEntities, debugMessages = {}, {}, {}
Isaac = {
    GetPlayer = function() return player end,
    GetRoomEntities = function() return roomEntities end,
    Spawn = function(_, _, subtype) spawned[#spawned + 1] = subtype end,
    DebugString = function(message) debugMessages[#debugMessages + 1] = message end,
}
local room = { IsClear = function() return false end, FindFreePickupSpawnPosition = function(_, position) return position end }
local game = {
    frame = 16,
    GetNumPlayers = function() return 1 end,
    GetRoom = function() return room end,
    GetFrameCount = function(self) return self.frame end,
}
dofile("mods/just-win3/content/scripts/stats.lua")(mod, game, function() return run end)

local function itemEvent(event, item, flags)
    for _, callback in ipairs(callbacks[event] or {}) do
        if not itemFilters[callback] or itemFilters[callback] == item then
            callback(mod, item, nil, player, flags)
        end
    end
end

local function evaluate(flag)
    for _, callback in ipairs(callbacks[Callbacks.MC_EVALUATE_CACHE]) do callback(mod, player, flag) end
end
local function evaluateRate(rate)
    player.MaxFireDelay = 30 / rate - 1
    evaluate(Cache.CACHE_FIREDELAY)
    return 30 / (player.MaxFireDelay + 1)
end

player.inventory = { [C.COLLECTIBLE_CRICKETS_HEAD] = 2, [C.COLLECTIBLE_MAGIC_MUSHROOM] = 1 }
player.Damage = 3.5 * 1.5
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 3.5 * 8, "two Cricket's Heads and one Magic Mushroom multiply independently")

player.inventory = { [C.COLLECTIBLE_20_20] = 1, [C.COLLECTIBLE_SACRED_HEART] = 1, [C.COLLECTIBLE_CROWN_OF_LIGHT] = 1 }
player.Damage = (3.5 * 2.3 + 1) * 0.8
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 3.5 * 2 * 2.5 + 1, "Crown remains active and Sacred Heart retains its flat point")
player.effects[C.COLLECTIBLE_CROWN_OF_LIGHT] = true
player.Damage = (3.5 * 2 * 2.3 + 1) * 0.8
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 3.5 * 2 * 2.5 + 1, "native activated Crown is not counted twice")
close(evaluateRate(5 - 0.4), 5.5, "Sacred Heart gives uncapped fire rate")
player.effects[C.COLLECTIBLE_CROWN_OF_LIGHT] = false
callbacks[Callbacks.MC_POST_PEFFECT_UPDATE][1](mod, player)
close(player.effects[C.COLLECTIBLE_CROWN_OF_LIGHT] and 1 or 0, 1, "the native crown effect is restored")

local function crownReward(luck, roll)
    player.Luck, player.roll = luck, roll
    local previous = #spawned
    local result = callbacks[Callbacks.MC_PRE_SPAWN_CLEAN_AWARD][1](mod, nil, {})
    assert(result == nil, "Crown leaves the ordinary room reward enabled")
    assert(#spawned - previous <= 1, "Crown spawns at most one pickup per clear reward")
    return spawned[previous + 1] or 0
end

local halfSoul = HeartSubType.HEART_HALF_SOUL
close(crownReward(0, 0.03125), 0, "zero luck misses at its 3.125% threshold")
close(crownReward(0, 0.031), halfSoul, "zero luck can drop a half soul heart at 3.1%")
close(crownReward(-2, 0.028), 0, "negative luck reduces the chance")
close(crownReward(5, 0.166), halfSoul, "five luck passes a 16.6% roll")
close(crownReward(5, 0.167), 0, "five luck misses a 16.7% roll")
close(crownReward(5.9, 0.18), halfSoul, "fractional luck improves the chance without rounding down")
close(crownReward(5.9, 0.194), 0, "fractional luck stays below the next whole-luck chance")
close(crownReward(10, 0.322), halfSoul, "ten luck passes a 32.2% roll")
close(crownReward(10, 0.323), 0, "ten luck misses a 32.3% roll")
close(crownReward(14, 0.462), halfSoul, "fourteen luck passes a 46.2% roll")
close(crownReward(14, 0.463), 0, "fourteen luck misses a 46.3% roll")
close(crownReward(15, 0.499), halfSoul, "fifteen luck passes just below 50%")
close(crownReward(15, 0.5), 0, "fifteen luck misses at its 50% threshold")
close(crownReward(30, 0.499), halfSoul, "very high luck keeps the 50% chance")
close(crownReward(30, 0.5), 0, "even very high luck is capped at 50%")

player.inventory = { [C.COLLECTIBLE_STOP_WATCH] = 1 }
close(crownReward(30, 0), 0, "a player without the crown never gets its reward")
local enemy = {}
function enemy:IsActiveEnemy() return true end
function enemy:HasEntityFlags() return false end
function enemy:AddSlowing(_, _, multiplier) self.slowMultiplier = multiplier end
roomEntities[1] = enemy
callbacks[Callbacks.MC_POST_UPDATE][1](mod)
close(enemy.slowMultiplier * 0.8, 0.5, "watch modifier combines with the native slowdown")

player.inventory = { [C.COLLECTIBLE_POLYPHEMUS] = 1 }
close(evaluateRate(2.73 * 0.42), 2.73, "Polyphemus fire-rate penalty is removed")
player.inventory[C.COLLECTIBLE_MUTANT_SPIDER] = 1
close(evaluateRate(2.73 * 0.42), 2.73 * 0.42, "Mutant Spider retains its own fire-rate penalty")
player.inventory = { [C.COLLECTIBLE_BRIMSTONE] = 1 }
player.weapons = { [WeaponType.WEAPON_BRIMSTONE] = true }
close(evaluateRate(2.73 / 3), 2.73, "Brimstone fire-rate multiplier is removed")
player.inventory[C.COLLECTIBLE_HAEMOLACRIA] = 1
close(evaluateRate(30 / (30 / 2.73 + 30) / 3), 2.73, "Brimstone and Haemolacria both lose fire-rate penalties")
player.inventory = { [C.COLLECTIBLE_HAEMOLACRIA] = 1 }
player.weapons = { [WeaponType.WEAPON_TEARS] = true }
close(evaluateRate(30 / (2 * 11 + 10)), 30 / 11, "Haemolacria fire-rate penalty is removed")

local cappedBaseRate = 5
local cappedHaemolacriaRate = 30 / (2 * (30 / cappedBaseRate) + 10)
local soyMilkMultiplier = 5.5
local almondMilkMultiplier = 4
player.inventory[C.COLLECTIBLE_SOY_MILK] = 1
close(evaluateRate(cappedHaemolacriaRate * soyMilkMultiplier), 27.5,
    "Capped Haemolacria with Soy Milk recovers its full 27.5 fire rate")
close(evaluateRate(30 / (2 * 11 + 10) * soyMilkMultiplier), 15,
    "Haemolacria with Soy Milk also recovers the fire rate below the ordinary cap")
player.inventory = { [C.COLLECTIBLE_HAEMOLACRIA] = 1, [C.COLLECTIBLE_ALMOND_MILK] = 1 }
close(evaluateRate(cappedHaemolacriaRate * almondMilkMultiplier), 20,
    "Haemolacria removes the penalty and retains the Almond Milk multiplier")
player.inventory[C.COLLECTIBLE_SOY_MILK] = 1
close(evaluateRate(cappedHaemolacriaRate * almondMilkMultiplier), 20,
    "Almond Milk takes precedence when Haemolacria is held with both milks")

player.inventory = {
    [C.COLLECTIBLE_HAEMOLACRIA] = 1, [C.COLLECTIBLE_BRIMSTONE] = 1, [C.COLLECTIBLE_SOY_MILK] = 1,
}
player.weapons = { [WeaponType.WEAPON_BRIMSTONE] = true }
local brimstoneHaemolacriaRate = 30 / (11 + 30) / 3
close(evaluateRate(brimstoneHaemolacriaRate * soyMilkMultiplier), 15,
    "Haemolacria and Brimstone remove both penalties while retaining Soy Milk")

player.weapons = { [WeaponType.WEAPON_TEARS] = true }
player.inventory = { [C.COLLECTIBLE_SOY_MILK] = 1 }
close(evaluateRate(27.5), 27.5, "Soy Milk without Haemolacria retains its native fire rate")
player.inventory = { [C.COLLECTIBLE_ALMOND_MILK] = 1 }
close(evaluateRate(20), 20, "Almond Milk without Haemolacria retains its native fire rate")

player.inventory = { [C.COLLECTIBLE_BINGE_EATER] = 1, [C.COLLECTIBLE_LUNCH] = 1, [C.COLLECTIBLE_SNACK] = 1 }
player.MoveSpeed = 0.94
evaluate(Cache.CACHE_SPEED)
close(player.MoveSpeed, 1, "food no longer lowers Binge Eater speed")
local oldFoodRate = 30 / (17 - 6 * math.sqrt(1 + 1.3 * 0.5))
close(evaluateRate(oldFoodRate), 30 / 11 + 0.5, "food grants direct fire rate")

player.inventory = { [C.COLLECTIBLE_ROCK_BOTTOM] = 1 }
player.Damage = 3.5
evaluate(Cache.CACHE_DAMAGE)
player.Damage = 10
evaluate(Cache.CACHE_DAMAGE)
player.Damage = 3.5
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 10, "temporary damage peak is retained")
player.inventory[C.COLLECTIBLE_LUNCH] = 1
player.Damage = 4.5
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 11, "the permanent gain is added to the previous peak")
player.Damage = 4.5
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 11, "ordinary reevaluation does not repeat a gain")
close(run.rockBottom["0"].Damage.peak, 11, "the saved state retains the peak")

local function evaluateProperty(flag, property, raw)
    player[property] = raw
    evaluate(flag)
    return player[property]
end

close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 2.25), 11, "a penalty does not lower the damage peak")
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 4.5), 11, "recovering damage does not add another gain")
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5), 11, "further drops keep the peak")
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 4.5), 11, "repeated recovery cannot accumulate damage")

for flag, stat in pairs({
    [Cache.CACHE_SHOTSPEED] = { "ShotSpeed", 1, 0.2 },
    [Cache.CACHE_RANGE] = { "TearRange", 260, 40 },
    [Cache.CACHE_SPEED] = { "MoveSpeed", 1, 0.15 },
    [Cache.CACHE_LUCK] = { "Luck", 0, 1 },
}) do
    local property, base, gain = table.unpack(stat)
    evaluateProperty(flag, property, base)
    close(evaluateProperty(flag, property, base + gain), base + gain, property .. " retains its first increase")
    close(evaluateProperty(flag, property, base), base + gain, property .. " does not lose its peak")
    close(evaluateProperty(flag, property, base + gain), base + gain, property .. " cannot farm recovery")
end
close(evaluateRate(3), 3, "Rock Bottom measures tears as shots per second")
close(evaluateRate(4), 4, "tears up improves the recorded rate")
close(evaluateRate(3), 4, "a higher native delay does not lower the recorded rate")
close(evaluateRate(4), 4, "tears recovery does not increase the recorded rate")
evaluateRate(3)
player.inventory[C.COLLECTIBLE_DINNER] = 1
close(evaluateRate(4), 5, "an actual pickup adds a tears gain even below the historical peak")
close(evaluateRate(5), 5, "the end of the tears penalty does not credit the pickup again")

player.state, run.rockBottom = {}, nil
player.inventory = { [C.COLLECTIBLE_ROCK_BOTTOM] = 1 }
evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5)
evaluateProperty(Cache.CACHE_RANGE, "TearRange", 260)
evaluateRate(3)
local function useMegaMush(flags, nativeDamage, recacheEarly)
    flags = flags or UseFlag.USE_OWNED
    itemEvent(Callbacks.MC_PRE_USE_ITEM, C.COLLECTIBLE_MEGA_MUSH, flags)
    player.effects[C.COLLECTIBLE_MEGA_MUSH] = true
    if recacheEarly then
        evaluateProperty(Cache.CACHE_DAMAGE, "Damage", nativeDamage)
        evaluateProperty(Cache.CACHE_RANGE, "TearRange", 340)
    end
    itemEvent(Callbacks.MC_USE_ITEM, C.COLLECTIBLE_MEGA_MUSH, flags)
    evaluateProperty(Cache.CACHE_DAMAGE, "Damage", nativeDamage or 14)
    evaluateProperty(Cache.CACHE_RANGE, "TearRange", 340)
    evaluateRate(1.2)
end
useMegaMush(nil, 14, true)
close(player.Damage, 17.5, "early evaluation still adds exactly four times the base damage")
close(player.TearRange, 340, "the first Mega Mush adds two range")
player.effects[C.COLLECTIBLE_MEGA_MUSH] = false
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5), 17.5, "Mega Mush damage persists after the effect ends")
close(evaluateProperty(Cache.CACHE_RANGE, "TearRange", 260), 340, "Mega Mush range persists after the effect ends")
close(evaluateRate(3), 3, "recovery from Mega Mush is not a tears up")
useMegaMush()
close(player.Damage, 31.5, "recasting after expiration adds the same flat bonus")
close(player.TearRange, 420, "the next Mega Mush adds two range to the old peak")
useMegaMush()
close(player.Damage, 45.5, "reusing Mega Mush while giant adds the same flat bonus")
close(player.TearRange, 500, "reusing Mega Mush while giant also increases range")
useMegaMush(UseFlag.USE_CARBATTERY)
close(player.Damage, 45.5, "a Car Battery or scripted extension retains the same damage peak")
close(player.TearRange, 500, "a duration extension does not grant additional range")
for _ = 1, 64 do
    game.frame = game.frame + 1
    useMegaMush()
end
local rapidUsePeak = 3.5 + (3 + 64) * 14
close(player.Damage, rapidUsePeak, "rapid reuses add to the peak linearly")
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 14), rapidUsePeak, "a later cache evaluation does not grant the bonus again")

callbacks[Callbacks.MC_POST_GAME_STARTED][1](mod, true)
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 7), rapidUsePeak, "continuing while penalized retains the saved peak")
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 14), rapidUsePeak, "recovering damage after continuing retains the saved peak")

callbacks[Callbacks.MC_POST_GAME_STARTED][1](mod, true)
player.effects[C.COLLECTIBLE_MEGA_MUSH] = false
run.rockBottom["0"].Damage = { peak = 224, raw = 14, itemCount = 1 }
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5), 224, "a continued save retains the old peak")
player.inventory[C.COLLECTIBLE_MAGIC_MUSHROOM] = 1
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5 * 1.5), 448,
    "Magic Mushroom's diamond multiplier also uses the old peak")
player.inventory[C.COLLECTIBLE_MAGIC_MUSHROOM] = nil
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5), 448, "losing a multiplier retains the peak")
player.inventory[C.COLLECTIBLE_MAGIC_MUSHROOM] = 1
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5 * 1.5), 448, "restoring the same multiplier cannot double it again")
useMegaMush(nil, 3.5 * 1.5 * 4)
close(player.Damage, 448 + 28, "Mega Mush adds four times the current upgraded damage to the saved peak")

player.state, run.rockBottom = {}, nil
player.inventory = { [C.COLLECTIBLE_ROCK_BOTTOM] = 1, [C.COLLECTIBLE_VOID] = 1 }
player.effects[C.COLLECTIBLE_MEGA_MUSH] = false
local loggedBaseDamage = 19.713241577148
evaluateProperty(Cache.CACHE_DAMAGE, "Damage", loggedBaseDamage)
evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 8.5)
evaluateProperty(Cache.CACHE_RANGE, "TearRange", 360)
local function useVoid(flags, absorbedMushrooms)
    itemEvent(Callbacks.MC_PRE_USE_ITEM, C.COLLECTIBLE_VOID, flags)
    for _ = 1, absorbedMushrooms do
        -- The stock Void always sends 0x43 to its children, even on Car Battery replays.
        useMegaMush(0x43, 34)
    end
    itemEvent(Callbacks.MC_USE_ITEM, C.COLLECTIBLE_VOID, flags)
end
useVoid(UseFlag.USE_OWNED, 1)
close(player.Damage, loggedBaseDamage + 34, "an absorbed Mega Mush adds four times the current damage")
useVoid(0x621, 1)
close(player.Damage, loggedBaseDamage + 34, "the Car Battery Void replay does not add damage")
close(player.TearRange, 440, "the Car Battery Void replay does not add range")
game.frame = game.frame + 1
useVoid(UseFlag.USE_OWNED, 1)
useVoid(0x621, 1)
close(player.Damage, loggedBaseDamage + 68, "repeated Void activations each add the same damage bonus")
close(player.TearRange, 520, "two Void presses each credit the range bonus once")
useVoid(UseFlag.USE_OWNED, 2)
close(player.Damage, loggedBaseDamage + 136, "two absorbed copies each add the same damage bonus")
close(player.TearRange, 680, "two absorbed copies each credit the range bonus")
useMegaMush(UseFlag.USE_OWNED, 34)
close(player.Damage, loggedBaseDamage + 170, "direct use on the same frame still adds damage")
close(player.TearRange, 760, "direct use on the same frame still adds range")
useMegaMush(UseFlag.USE_OWNED, 50)
close(player.Damage, loggedBaseDamage + 220, "a higher current damage grants a larger bonus while giant")
player.effects[C.COLLECTIBLE_MEGA_MUSH] = false
close(evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 12.5), loggedBaseDamage + 220, "the higher peak is retained after shrinking")

player.state, run.rockBottom = {}, nil
player.inventory = { [C.COLLECTIBLE_ROCK_BOTTOM] = 1, [C.COLLECTIBLE_SACRED_HEART] = 1 }
local sacredBaseDamage = 1 + 2.5 * 3.5
evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 1 + 2.3 * 3.5)
useMegaMush(nil, 1 + 2.3 * 3.5 * 4)
close(player.Damage, sacredBaseDamage * 5, "each bonus includes Sacred Heart's flat point")
useMegaMush(nil, 1 + 2.3 * 3.5 * 4)
close(player.Damage, sacredBaseDamage * 9, "Sacred Heart and Mega Mush still grow additively on reuses")

player.state, run.rockBottom = {}, nil
player.inventory = {}
player.effects[C.COLLECTIBLE_MEGA_MUSH] = false
evaluateProperty(Cache.CACHE_DAMAGE, "Damage", 3.5)
useMegaMush()
close(player.Damage, 14, "Mega Mush still uses its ordinary damage multiplier without Rock Bottom")

local familiar = { Variant = FamiliarVariant.INCUBUS, Player = player }
function familiar:ToFamiliar() return self end
local shot = { SpawnerEntity = familiar, CollisionDamage = 7.5, state = {} }
function shot:GetData() return self.state end
callbacks[Callbacks.MC_POST_TEAR_UPDATE][1](mod, shot)
callbacks[Callbacks.MC_POST_TEAR_UPDATE][1](mod, shot)
close(shot.CollisionDamage, 10, "ordinary Incubus matches its owner's damage")
player.kind = PlayerType.PLAYER_LILITH
shot.CollisionDamage, shot.state = 10, {}
callbacks[Callbacks.MC_POST_TEAR_UPDATE][1](mod, shot)
close(shot.CollisionDamage, 15, "Lilith Incubus deals 150%")
familiar.Variant = FamiliarVariant.TWISTED_BABY
shot.CollisionDamage, shot.state = 5, {}
callbacks[Callbacks.MC_POST_TEAR_UPDATE][1](mod, shot)
close(shot.CollisionDamage, 7.5, "Lilith Twisted Pair deals 75% per familiar")

print("Just Win 3 stats: " .. checks .. " checks passed")
