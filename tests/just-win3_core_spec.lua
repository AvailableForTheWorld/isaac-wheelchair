local C = {
    COLLECTIBLE_D6 = 105, COLLECTIBLE_SPINDOWN_DICE = 723, COLLECTIBLE_D_INFINITY = 489,
    COLLECTIBLE_MEGA_MUSH = 625, COLLECTIBLE_MEGA_BLAST = 441, COLLECTIBLE_R_KEY = 636,
    COLLECTIBLE_HOLY_MANTLE = 313, COLLECTIBLE_PYROMANIAC = 223, COLLECTIBLE_IPECAC = 149,
    COLLECTIBLE_WAFER = 108, COLLECTIBLE_SHARP_PLUG = 205, COLLECTIBLE_FLIP = 711, COLLECTIBLE_DATAMINER = 481,
    COLLECTIBLE_4_5_VOLT = 647, COLLECTIBLE_BATTERY = 63,
}
CollectibleType = C
ModCallbacks = setmetatable({}, { __index = function(_, key) return key end })
LevelStage = { STAGE1_1 = 1 }
StageType = { STAGETYPE_ORIGINAL = 0, STAGETYPE_REPENTANCE = 4, STAGETYPE_REPENTANCE_B = 5 }
ActiveSlot = { SLOT_PRIMARY = 0, SLOT_SECONDARY = 1, SLOT_POCKET = 2, SLOT_POCKET2 = 3 }
PlayerType = {
    PLAYER_ISAAC = 0, PLAYER_JUDAS = 3, PLAYER_BLACKJUDAS = 12, PLAYER_JACOB = 19, PLAYER_ESAU = 20,
    PLAYER_LAZARUS_B = 29, PLAYER_LAZARUS2_B = 38,
}
UseFlag = {
    USE_NOANIM = 1 << 0, USE_NOCOSTUME = 1 << 1, USE_OWNED = 1 << 2, USE_ALLOWNONMAIN = 1 << 3,
    USE_CARBATTERY = 1 << 5, USE_VOID = 1 << 6, USE_NOANNOUNCER = 1 << 8, USE_ALLOWWISPSPAWN = 1 << 9,
}
InputHook = { IS_ACTION_PRESSED = 0, IS_ACTION_TRIGGERED = 1 }
ButtonAction = { ACTION_ITEM = 9, ACTION_PILLCARD = 10 }
DamageFlag = {
    DAMAGE_NOKILL = 1 << 0, DAMAGE_EXPLOSION = 1 << 2, DAMAGE_RED_HEARTS = 1 << 5, DAMAGE_SPIKES = 1 << 7,
    DAMAGE_DEVIL = 1 << 10, DAMAGE_ISSAC_HEART = 1 << 11, DAMAGE_TNT = 1 << 12,
    DAMAGE_INVINCIBLE = 1 << 13, DAMAGE_IV_BAG = 1 << 18, DAMAGE_FAKE = 1 << 21,
    DAMAGE_NO_MODIFIERS = 1 << 25, DAMAGE_NO_PENALTIES = 1 << 28,
}
EntityType = { ENTITY_PLAYER = 1, ENTITY_PICKUP = 5 }
PickupVariant = { PICKUP_COLLECTIBLE = 100 }
ItemType = { ITEM_PASSIVE = 1, ITEM_ACTIVE = 3 }
ItemConfig = { CHARGE_NORMAL = 0, CHARGE_SPECIAL = 2 }
EntityFlag = { FLAG_NO_KNOCKBACK = 1 }
FamiliarVariant = { PSY_FLY = 204 }
EffectVariant = { BOMB_EXPLOSION = 1 }
LaserVariant = { GIANT_RED = 6 }
SoundEffect = { SOUND_MEGA_BLAST_START = 278, SOUND_MEGA_BLAST_END = 280 }
GetPtrHash = function(entity) return entity end
EntityPtr = function(entity) return { Ref = entity } end
local function newVector(x, y)
    return {
        X = x, Y = y,
        LengthSquared = function() return x * x + y * y end,
        GetAngleDegrees = function() return 0 end,
    }
end
Vector = setmetatable({ Zero = newVector(0, 0) }, { __call = function(_, x, y) return newVector(x, y) end })
SFXManager = function() return { Play = function() end } end
Color = function(r, g, b, a, ro) return { R = r, G = g, B = b, A = a, RO = ro } end
include = function(path) return dofile("mods/just-win3/content/" .. path .. ".lua") end

local shots = {}
EntityLaser = {
    ShootAngle = function(variant, _, _, duration)
        local laser = {
            variant = variant, duration = duration, Remove = function(self) self.removed = true end,
            ToLaser = function(self) return self end,
        }
        shots[#shots + 1] = laser
        return laser
    end,
}
local function install(name, savedState)
    local callbacks, state = {}, savedState or {}
    local game = {
        frame = 0, GetFrameCount = function(self) return self.frame end,
        GetNumPlayers = function() return 1 end,
        IsGreedMode = function(self) return self.greedMode == true end,
    }
    local mod = {
        AddCallback = function(_, id, fn, filter)
            callbacks[id] = callbacks[id] or {}
            table.insert(callbacks[id], { fn = fn, filter = filter })
        end,
    }
    dofile("mods/just-win3/content/scripts/" .. name .. ".lua")(mod, game, function() return state end)
    local function call(id, filter, ...)
        for _, entry in ipairs(callbacks[id] or {}) do
            if entry.filter == nil or entry.filter == filter then
                local result = entry.fn(mod, ...)
                if result ~= nil then return result end
            end
        end
    end
    return game, call, state
end

local checks = 0
local function equal(actual, expected, message)
    assert(actual == expected, message .. " (got " .. tostring(actual) .. ", expected " .. tostring(expected) .. ")")
    checks = checks + 1
end

local nativeCosts = { [105] = 6, [723] = 6, [489] = 6, [711] = 6, [625] = 12, [441] = 12 }
local function nativeChargeLimit(player, slot)
    local item = player.items[slot]
    if item == C.COLLECTIBLE_FLIP and (player.kind == PlayerType.PLAYER_LAZARUS_B
        or player.kind == PlayerType.PLAYER_LAZARUS2_B) then return 4 end
    return nativeCosts[item]
end
local function getNativeItemConfig()
    return {
        GetCollectible = function(_, id)
            return {
                MaxCharges = nativeCosts[id],
                Type = nativeCosts[id] and ItemType.ITEM_ACTIVE or ItemType.ITEM_PASSIVE,
                ChargeType = ItemConfig.CHARGE_NORMAL,
            }
        end,
    }
end
Isaac = { GetItemConfig = getNativeItemConfig }
local player = {
    Type = EntityType.ENTITY_PLAYER, InitSeed = 13, Position = Vector(10, 20), Damage = 3.5, FireDelay = 0,
    charges = {}, battery = {}, items = {}, data = {}, inventory = {}, flags = 0, discharges = 0,
    mushFrames = 0,
    hearts = 3, soulHearts = 0, maxHearts = 6, mantles = 1, rng = 0,
    GetData = function(self) return self.data end,
    GetPlayerType = function(self) return self.kind or PlayerType.PLAYER_ISAAC end,
    GetActiveItem = function(self, slot) return self.items[slot] or 0 end,
    GetActiveCharge = function(self, slot) return self.charges[slot] or 0 end,
    GetBatteryCharge = function(self, slot) return self.battery[slot] or 0 end,
    NeedsCharge = function(self, slot) return self.charges[slot] < nativeChargeLimit(self, slot) end,
    FullCharge = function(self, slot)
        local maximum = nativeChargeLimit(self, slot)
        self.charges[slot], self.battery[slot] = maximum, maximum
    end,
    SetActiveCharge = function(self, charge, slot)
        local maximum = nativeChargeLimit(self, slot)
        self.charges[slot] = math.min(maximum, charge)
        self.battery[slot] = math.max(0, charge - maximum)
    end,
    DischargeActiveItem = function(self, slot)
        self.discharges = self.discharges + 1
        self.charges[slot] = 0
    end,
    AnimateCollectible = function() end,
    GetAimDirection = function() return Vector(0, 0) end,
    GetLastDirection = function() return Vector(1, 0) end,
    IsDead = function() return false end,
    SetMinDamageCooldown = function(self, frames) self.damageCooldown = frames end,
    ToPlayer = function(self) return self end,
    GetCollectibleNum = function(self, id)
        local count = self.inventory[id]
        return count == true and 1 or count or 0
    end,
    HasCollectible = function(self, id) return self:GetCollectibleNum(id) > 0 end,
    GetHearts = function(self) return self.hearts end,
    GetEffectiveMaxHearts = function(self) return self.maxHearts end,
    AddHearts = function(self, hearts) self.hearts = math.min(self.maxHearts, self.hearts + hearts) end,
    AddSoulHearts = function(self, hearts) self.soulHearts = self.soulHearts + hearts end,
    GetEffects = function(self)
        return {
            AddCollectibleEffect = function(_, id, _, count)
                if id == C.COLLECTIBLE_MEGA_MUSH then
                    self.mushFrames = self.mushFrames + 900 * count
                elseif id == C.COLLECTIBLE_HOLY_MANTLE then
                    self.mantles = self.mantles + count
                end
            end,
            GetCollectibleEffect = function(_, id)
                if id == C.COLLECTIBLE_MEGA_MUSH and self.mushFrames > 0 then
                    return setmetatable({}, {
                        __index = { Cooldown = self.mushFrames },
                        __newindex = function() error("TemporaryEffect is read-only") end,
                    })
                end
            end,
            HasCollectibleEffect = function(_, id)
                return id == C.COLLECTIBLE_MEGA_MUSH and self.mushFrames > 0
            end,
        }
    end,
    GetCollectibleRNG = function(self) return { RandomFloat = function() return self.rng end } end,
    HasEntityFlags = function(self, flags) return self.flags & flags ~= 0 end,
    AddEntityFlags = function(self, flags) self.flags = self.flags | flags end,
    ClearEntityFlags = function(self, flags) self.flags = self.flags & ~flags end,
}

local game, active = install("actives")
for _, item in ipairs({ C.COLLECTIBLE_D6, C.COLLECTIBLE_SPINDOWN_DICE, C.COLLECTIBLE_D_INFINITY, C.COLLECTIBLE_FLIP,
    C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_MEGA_BLAST }) do
    local required = (item == C.COLLECTIBLE_MEGA_MUSH or item == C.COLLECTIBLE_MEGA_BLAST) and 4 or 2
    player.items[0], player.charges[0] = item, required - 1
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    equal(player.charges[0], required - 1, "Acquired too few charges")
    player.charges[0] = required
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    equal(player.charges[0], nativeCosts[item], "Native active is usable after its diamond charge cost")
    equal(player.battery[0], 0, "A single set of charges does not grant a free battery")
end

player.items[0], player.charges[0], player.battery[0] = C.COLLECTIBLE_D6, 6, 1
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.battery[0], 1, "Partial spare charge stays partial")
player.battery[0] = 2
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.battery[0], 6, "Two spare charges can ready the second use")
player.items[0], player.charges[0], player.battery[0] = C.COLLECTIBLE_D_INFINITY, 2, 0
active("MC_POST_PEFFECT_UPDATE", nil, player)
nativeCosts[C.COLLECTIBLE_D_INFINITY] = 4
active("MC_USE_ITEM", C.COLLECTIBLE_D_INFINITY, C.COLLECTIBLE_D_INFINITY, nil, player, UseFlag.USE_OWNED, 0)
player.charges[0] = 2
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.charges[0], 4, "D Infinity follows the engine after its die changes")

local pocket = ActiveSlot.SLOT_POCKET
for _, kind in ipairs({ PlayerType.PLAYER_LAZARUS_B, PlayerType.PLAYER_LAZARUS2_B }) do
    player.kind = kind
    player.items[pocket], player.charges[pocket], player.battery[pocket] = C.COLLECTIBLE_FLIP, 1, 0
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    equal(player.charges[pocket], 1, "Pocket Flip still needs its second charge")
    player.charges[pocket] = 2
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    equal(player.charges[pocket], 4, "Pocket Flip is ready at two charges in both forms")
    equal(player.battery[pocket], 0, "Pocket Flip uses the form's native cap without granting spare charges")
end
player.kind = nil
player.items[pocket], player.charges[pocket] = 0, 0

local sharpPlugFlags = 0x02042821
local function useSharpPlug(slot, item, charge, health, action)
    player.items[slot], player.charges[slot], player.battery[slot] = item, charge, 0
    local defaultAction = slot == ActiveSlot.SLOT_POCKET and ButtonAction.ACTION_PILLCARD or ButtonAction.ACTION_ITEM
    active("MC_INPUT_ACTION", nil, player, InputHook.IS_ACTION_TRIGGERED, action or defaultAction)
    while player.charges[slot] < nativeChargeLimit(player, slot) and health > 1 do
        if active("MC_ENTITY_TAKE_DMG", EntityType.ENTITY_PLAYER, player, 1,
                sharpPlugFlags, { Entity = player }, 30) == false then break end
        health = health - 1
        player.charges[slot] = player.charges[slot] + 1
    end
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    return health, player.charges[slot]
end

player.inventory[C.COLLECTIBLE_SHARP_PLUG] = true
local health, charge = useSharpPlug(0, C.COLLECTIBLE_D6, 0, 12)
equal(health, 10, "Sharp Plug pays two half hearts for an empty D6")
equal(charge, 6, "After paying two charges, an empty D6 is ready")
health, charge = useSharpPlug(0, C.COLLECTIBLE_D6, 1, 12)
equal(health, 11, "A half-charged D6 only pays for the missing charge")
equal(charge, 6, "A half-charged D6 becomes ready after one purchased charge")
health, charge = useSharpPlug(0, C.COLLECTIBLE_D6, 2, 12)
equal(health, 12, "Sharp Plug does not charge for D6 at its effective maximum")
equal(charge, 6, "A ready D6 stays ready")
health, charge = useSharpPlug(0, C.COLLECTIBLE_D6, 0, 12, ButtonAction.ACTION_PILLCARD)
equal(health, 10, "Esau can pay the reduced charge using the other active button")
equal(charge, 6, "Using Esau's active button does not require a rechargeable pocket item")
health, charge = useSharpPlug(0, C.COLLECTIBLE_SPINDOWN_DICE, 0, 2)
equal(health, 1, "Native Sharp Plug preserves the player's last half heart")
equal(charge, 1, "Sharp Plug keeps partial charge when the player cannot afford the rest")
health, charge = useSharpPlug(0, C.COLLECTIBLE_D_INFINITY, 0, 12)
equal(health, 10, "Sharp Plug uses D Infinity's two-charge limit")
equal(charge, 4, "D Infinity is ready after paying its diamond charge")
player.kind = PlayerType.PLAYER_LAZARUS_B
health, charge = useSharpPlug(pocket, C.COLLECTIBLE_FLIP, 1, 12)
equal(health, 11, "Sharp Plug pays for only one missing pocket Flip charge")
equal(charge, 4, "Pocket Flip is ready after the purchased charge")
player.kind = nil
health, charge = useSharpPlug(2, C.COLLECTIBLE_MEGA_MUSH, 0, 12)
equal(health, 8, "A pocket Mega Mush costs four half hearts even with a charged primary")
equal(charge, 12, "A pocket Mega Mush becomes ready after four charges")
health, charge = useSharpPlug(2, C.COLLECTIBLE_MEGA_BLAST, 3, 12)
equal(health, 11, "A pocket Mega Blast pays only for its missing charge")
equal(charge, 12, "A Mega Blast at three charges becomes ready after one purchased charge")
local unmodifiedActive = 34
nativeCosts[unmodifiedActive] = 6
health, charge = useSharpPlug(0, unmodifiedActive, 0, 12)
equal(health, 6, "An ordinary active still uses its native Sharp Plug cost")
equal(charge, 6, "An ordinary active still requires its full native charge")
player.items[0], player.charges[0] = C.COLLECTIBLE_D6, 2
equal(active("MC_ENTITY_TAKE_DMG", EntityType.ENTITY_PLAYER, player, 1, DamageFlag.DAMAGE_IV_BAG,
    { Entity = player }, 30), nil, "Sharp Plug cap does not affect other self-payments")
equal(active("MC_ENTITY_TAKE_DMG", EntityType.ENTITY_PLAYER, player, 1, sharpPlugFlags, { Entity = {} }, 30),
    nil, "Sharp Plug cap requires native self-damage")
player.inventory[C.COLLECTIBLE_SHARP_PLUG] = nil
player.items[2], player.charges[2] = 0, 0

do
    local startRoom, otherRoom = 84, 81
    local giftPosition = Vector(140, 160)
    local gifts = {}
    local restartPlayer = setmetatable({
        items = {}, charges = {}, battery = {}, data = {},
    }, { __index = player })
    Isaac.GetPlayer = function() return restartPlayer end
    Isaac.Spawn = function(kind, variant, subtype, position)
        equal(kind, EntityType.ENTITY_PICKUP, "R Key spawns a pickup")
        equal(variant, PickupVariant.PICKUP_COLLECTIBLE, "R Key spawns a collectible pedestal")
        equal(position, giftPosition, "R Key uses a free starting-room position")
        local pickup = { SubType = subtype, Price = 0, ToPickup = function(self) return self end }
        gifts[#gifts + 1] = pickup
        return pickup
    end
    local function setupRestart(seed, index, savedState)
        local restartGame, emit, state = install("actives", savedState)
        local level = {
            seed = seed, index = index,
            GetStage = function() return 1 end,
            GetDungeonPlacementSeed = function(self) return self.seed end,
            GetCurrentRoomIndex = function(self) return self.index end,
            GetStartingRoomIndex = function() return startRoom end,
            GetCurrentRoomDesc = function(self)
                return { ListIndex = self.index, SpawnSeed = self.seed + self.index }
            end,
        }
        local room = {
            GetSpawnSeed = function() return level.seed + level.index end,
            GetCenterPos = function() return Vector(120, 160) end,
            FindFreePickupSpawnPosition = function() return giftPosition end,
        }
        restartGame.GetLevel = function() return level end
        restartGame.GetRoom = function() return room end
        restartGame.GetSeeds = function()
            return { GetStageSeed = function() return level.firstStageSeed or level.seed end,
                GetStartSeed = function() return 419 end }
        end
        emit("MC_POST_GAME_STARTED", nil, savedState ~= nil)
        return restartGame, emit, state, level
    end
    local function contactPedestal(emit, item)
        emit("MC_PRE_PICKUP_COLLISION", PickupVariant.PICKUP_COLLECTIBLE, {
            Type = EntityType.ENTITY_PICKUP, Variant = PickupVariant.PICKUP_COLLECTIBLE,
            SubType = item, InitSeed = 532, Position = restartPlayer.Position,
        }, restartPlayer, true)
    end
    local function useRKey(emit, flags, slot)
        emit("MC_USE_ITEM", C.COLLECTIBLE_R_KEY, C.COLLECTIBLE_R_KEY, nil, restartPlayer, flags, slot)
        if slot >= 0 and restartPlayer.items[slot] == C.COLLECTIBLE_R_KEY then restartPlayer.items[slot] = 0 end
    end

    local restartGame, emit, state, level = setupRestart(101, startRoom)
    restartPlayer.items[0], restartPlayer.items[pocket] = C.COLLECTIBLE_D6, C.COLLECTIBLE_FLIP
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[0] = C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    restartGame.TimeCounter = 1200
    useRKey(emit, UseFlag.USE_OWNED, 0)
    equal(restartGame.TimeCounter, 0, "R Key resets the clock immediately")
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 0, "R Key does not spawn in the old starting room on the same stage")
    level.seed, level.firstStageSeed = 700, 101
    emit("MC_POST_NEW_LEVEL")
    equal(#gifts, 0, "A floor change without an R Key seed reset does not grant the active")
    restartGame.TimeCounter = 1201
    level.seed, level.firstStageSeed, level.index = 102, nil, otherRoom
    emit("MC_POST_NEW_LEVEL")
    equal(restartGame.TimeCounter, 0, "R Key preserves the reset after the floor transition")
    equal(#gifts, 0, "R Key waits for the starting room on the new floor")
    level.index = startRoom
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 1, "R Key spawns one pedestal on arrival")
    equal(gifts[1].SubType, C.COLLECTIBLE_D6, "R Key restores only the active displaced by its pickup")
    equal(restartPlayer.items[pocket], C.COLLECTIBLE_FLIP, "The other held active is left alone")
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 1, "Revisiting the start room never duplicates the pedestal")

    restartPlayer.items[0], restartPlayer.items[pocket] = C.COLLECTIBLE_D_INFINITY, C.COLLECTIBLE_FLIP
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[pocket] = C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    restartGame, emit, state, level = setupRestart(102, startRoom, state)
    useRKey(emit, UseFlag.USE_OWNED, pocket)
    restartGame, emit, state, level = setupRestart(103, startRoom, state)
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 2, "The recorded active and pending gift both survive continue")
    equal(gifts[2].SubType, C.COLLECTIBLE_FLIP, "R Key restores a displaced pocket active by its own slot")
    equal(restartPlayer.items[0], C.COLLECTIBLE_D_INFINITY, "An undisplaced primary active is untouched")

    restartPlayer.items[pocket] = 0
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[pocket] = C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    useRKey(emit, UseFlag.USE_OWNED, pocket)
    level.seed = 104
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 2, "An empty displaced slot grants no item or stale reward")

    restartPlayer.items[0] = C.COLLECTIBLE_D6
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    contactPedestal(emit, C.COLLECTIBLE_MEGA_MUSH)
    restartPlayer.items[0] = C.COLLECTIBLE_MEGA_MUSH
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    useRKey(emit, UseFlag.USE_VOID, -1)
    level.seed = 105
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 2, "Merely touching the R Key pedestal grants nothing after an indirect use")

    restartPlayer.items[0], restartPlayer.items[1] = C.COLLECTIBLE_D6, 0
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[0], restartPlayer.items[1] = C.COLLECTIBLE_R_KEY, C.COLLECTIBLE_D6
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    useRKey(emit, UseFlag.USE_OWNED, 0)
    level.seed = 106
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 2, "Moving the old active into an empty Schoolbag slot does not create a gift")

    restartPlayer.items[0], restartPlayer.items[1] = C.COLLECTIBLE_D6, C.COLLECTIBLE_D6
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[0] = C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    useRKey(emit, UseFlag.USE_OWNED, 0)
    level.seed = 107
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 3, "A lost copy of an active still qualifies when another copy is held")
    equal(gifts[3].SubType, C.COLLECTIBLE_D6, "The gift corresponds to the one displaced copy")

    restartPlayer.items[0], restartPlayer.items[1] = C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_FLIP
    contactPedestal(emit, C.COLLECTIBLE_R_KEY)
    restartPlayer.items[0] = C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    restartPlayer.items[0], restartPlayer.items[1] = C.COLLECTIBLE_FLIP, C.COLLECTIBLE_R_KEY
    emit("MC_POST_PEFFECT_UPDATE", nil, restartPlayer)
    useRKey(emit, UseFlag.USE_OWNED, 1)
    level.seed = 108
    emit("MC_POST_NEW_LEVEL")
    emit("MC_POST_NEW_ROOM")
    equal(#gifts, 4, "Moving the R Key to a different slot preserves its reward")
    equal(gifts[4].SubType, C.COLLECTIBLE_MEGA_MUSH, "Moving the R Key keeps the originally displaced active")
end

active("MC_USE_ITEM", C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_MEGA_MUSH, nil, player, UseFlag.USE_OWNED)
player.mushFrames = 899
game.frame = 1
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mushFrames, 899, "Mega Mush keeps its native 30-second duration")

active("MC_USE_ITEM", C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_MEGA_MUSH, nil, player, UseFlag.USE_OWNED)
active("MC_USE_ITEM", C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_MEGA_MUSH, nil, player, UseFlag.USE_CARBATTERY)
player.mushFrames = 1799
game.frame = 2
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mushFrames, 1799, "Mega Mush preserves the native duration supplied by Car Battery")

game.greedMode = true
function player:UseActiveItem()
    error("Mega Mush should not be replayed to change its duration")
end
active("MC_USE_ITEM", C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_MEGA_MUSH, nil, player, UseFlag.USE_OWNED)
player.mushFrames = 299
game.frame = 3
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mushFrames, 299, "Mega Mush keeps its native 10-second duration in Greed mode")
game.greedMode = false

local blastStartedAt = game.frame
equal(active("MC_PRE_USE_ITEM", C.COLLECTIBLE_MEGA_BLAST, C.COLLECTIBLE_MEGA_BLAST, nil, player,
    UseFlag.USE_OWNED, 0), true, "Mega Blast bypasses the native recoil")
equal(player.discharges, 0, "Mega Blast lets the engine handle discharge")
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[1].duration, 450, "Mega Blast lasts 15 seconds at 30 updates per second")
equal(shots[1].CollisionDamage, 17.5, "Mega Blast retains 5x damage")
game.frame = blastStartedAt + 449
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[1].removed, nil, "Mega Blast remains active on its final frame")
game.frame = blastStartedAt + 450
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[1].removed, true, "Mega Blast ends on time")

game.greedMode = true
local greedBlastStartedAt = game.frame
active("MC_PRE_USE_ITEM", C.COLLECTIBLE_MEGA_BLAST, C.COLLECTIBLE_MEGA_BLAST, nil, player, UseFlag.USE_OWNED, 0)
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[2].duration, 150, "Greed mode uses Mega Blast's native 5-second duration")
game.frame = greedBlastStartedAt + 1
active("MC_PRE_USE_ITEM", C.COLLECTIBLE_MEGA_BLAST, C.COLLECTIBLE_MEGA_BLAST, nil, player,
    UseFlag.USE_CARBATTERY, 0)
game.frame = greedBlastStartedAt + 149
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[2].removed, nil, "Car Battery does not replace the Greed mode beam")
equal(#shots, 2, "Car Battery does not spawn a second beam")
game.frame = greedBlastStartedAt + 150
active("MC_POST_PEFFECT_UPDATE", nil, player)
equal(shots[2].removed, true, "Greed mode Mega Blast ends on time")
game.greedMode = false

local defenseGame, defend, defenseState = install("defense")
Isaac = { GetPlayer = function() return player end }
player.Position.DistanceSquared = function(_, other) return other.distanceSquared end
player.inventory[C.COLLECTIBLE_HOLY_MANTLE] = 1
defend("MC_POST_PEFFECT_UPDATE", nil, player)
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 2, "One Holy Mantle has two layers")
player.mantles = 1
player.inventory[C.COLLECTIBLE_HOLY_MANTLE] = 2
player.mantles = player.mantles + 1
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 3, "Picking up the second Mantle adds two layers without restoring the spent one")
player.inventory[C.COLLECTIBLE_HOLY_MANTLE] = 3
player.mantles = player.mantles + 1
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 5, "The third Mantle adds another two layers in the same room")
player.mantles = 0
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 0, "Spent shields are not granted again on the next update")
defend("MC_POST_NEW_ROOM")
player.mantles = 1
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 6, "Three Mantles refresh to six layers on the next visit")

player.inventory[C.COLLECTIBLE_HOLY_MANTLE] = 0
defend("MC_POST_NEW_ROOM")
player.inventory[C.COLLECTIBLE_HOLY_MANTLE], player.mantles = 2, 2
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 4, "Two native pickups before the first update grant four layers total")
defend("MC_POST_NEW_ROOM")
player.mantles = 2
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 5, "The four Mantle layers stack with an independent shield")

player.inventory[C.COLLECTIBLE_HOLY_MANTLE], player.mantles = 1, 0
defenseState.mantles[tostring(player.InitSeed)] = true
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 0, "Continuing a legacy room does not restore a spent layer")
player.inventory[C.COLLECTIBLE_HOLY_MANTLE], player.mantles = 2, 1
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.mantles, 2, "A new Mantle still adds two layers after continuing a legacy room")
player.inventory[C.COLLECTIBLE_HOLY_MANTLE] = nil

local source = {}
local function hit(amount, flags)
    return defend("MC_ENTITY_TAKE_DMG", EntityType.ENTITY_PLAYER, player, amount, flags, source, 0)
end
player.inventory[C.COLLECTIBLE_PYROMANIAC] = true
equal(hit(2, DamageFlag.DAMAGE_EXPLOSION), false, "Pyromaniac cancels blast damage")
equal(player.hearts, 5, "Pyromaniac heals a full red heart")
player.hearts = 6
hit(2, DamageFlag.DAMAGE_EXPLOSION)
equal(player.soulHearts, 2, "Pyromaniac heals a soul heart when red hearts are full")
local blast = { Scale = 1, Position = { distanceSquared = 25 }, ToEffect = function(self) return self end }
defenseGame.frame = 1
player.hearts = 3
defend("MC_POST_UPDATE")
defend("MC_POST_EFFECT_INIT", EffectVariant.BOMB_EXPLOSION, blast)
player.hearts = 4
defend("MC_POST_UPDATE")
equal(player.hearts, 5, "Pyromaniac tops up the half-heart handled before the Lua damage callback")
player.hearts = 6
defend("MC_POST_UPDATE")
defend("MC_POST_EFFECT_INIT", EffectVariant.BOMB_EXPLOSION, blast)
defend("MC_POST_UPDATE")
equal(player.soulHearts, 4, "Pyromaniac gives a soul heart at full health on vanilla")
player.inventory[C.COLLECTIBLE_PYROMANIAC] = nil

player.inventory[C.COLLECTIBLE_IPECAC] = true
source.Entity = { GetData = function() return { JustWin3BlastOwner = player } end }
equal(hit(2, DamageFlag.DAMAGE_EXPLOSION), false, "Own Ipecac blast is blocked")
equal(player.flags, EntityFlag.FLAG_NO_KNOCKBACK, "Ipecac temporarily suppresses explosion knockback")
defenseGame.frame = 2
defend("MC_POST_PEFFECT_UPDATE", nil, player)
equal(player.flags, 0, "Protection does not interfere with later attacks")
source.Entity = { GetData = function() return { JustWin3BlastOwner = {} } end }
equal(hit(2, DamageFlag.DAMAGE_EXPLOSION), nil, "A different player's blast still deals damage")

player.inventory[C.COLLECTIBLE_WAFER] = true
equal(hit(2, 0), false, "Wafer dodges a hit on a successful roll")
player.rng = 0.9
local delivered
player.TakeDamage = function(_, amount, flags)
    delivered = amount
    equal(hit(amount, flags), nil, "Replacement damage is allowed without recursion")
end
equal(hit(2, 0), false, "Wafer replaces a larger hit")
equal(delivered, 1, "Replacement costs half a heart")
equal(hit(2, DamageFlag.DAMAGE_IV_BAG), nil, "Explicit health payment still works")

local fleshDoorPayment = DamageFlag.DAMAGE_SPIKES | DamageFlag.DAMAGE_INVINCIBLE
    | DamageFlag.DAMAGE_NO_MODIFIERS | DamageFlag.DAMAGE_NO_PENALTIES
for _, roll in ipairs({ 0.1, 0.9 }) do
    player.rng, player.damageCooldown, delivered = roll, 0, nil
    equal(hit(2, fleshDoorPayment), nil, "The flesh door can complete its native health payment")
    equal(delivered, nil, "The flesh door payment does not trigger replacement damage")
    equal(player.damageCooldown, 0, "The flesh door payment does not trigger a Wafer dodge cooldown")
end

equal(hit(2, DamageFlag.DAMAGE_SPIKES), false, "Wafer still replaces ordinary spike damage")
equal(delivered, 1, "Ordinary spike damage is still limited to half a heart")

local drawCount = 0
local vectorMeta = {}
vectorMeta.__add = function() return setmetatable({}, vectorMeta) end
vectorMeta.__sub = vectorMeta.__add
Vector = function() return setmetatable({}, vectorMeta) end
Sprite = function()
    return {
        Load = function() end, SetFrame = function() end,
        Render = function() drawCount = drawCount + 1 end,
        IsPlaying = function() return false end,
    }
end
EntityType.ENTITY_PICKUP = 5
PickupVariant = { PICKUP_COLLECTIBLE = 100 }
LevelCurse = { CURSE_OF_BLIND = 1 }
local officialDiamondIds = {
    4, 12, 52, 105, 108, 114, 118, 149, 168, 169, 182, 223, 232, 245, 313, 331, 360, 395, 415, 441,
    481, 489, 531, 550, 551, 552, 562, 581, 625, 628, 636, 643, 664, 678, 689, 691, 698, 711, 723,
}
local moddedQuality4 = 1001
local itemConfigs = { [moddedQuality4] = { Quality = 4 } }
for _, id in ipairs(officialDiamondIds) do
    itemConfigs[id] = { Quality = id == C.COLLECTIBLE_DATAMINER and 0 or 4 }
end
itemConfigs[2] = { Quality = 3 }
Isaac = {
    WorldToScreen = Vector,
    GetItemConfig = function()
        return { GetCollectible = function(_, id) return itemConfigs[id] end }
    end,
}
local currentLanguage = "en_us"
local modifierCount = 0
local eidFilter, modify, modifierPosition
EID = {
    getLanguage = function() return currentLanguage end,
    addIcon = function(_, id) equal(id, "Quality5", "EID icon is available for all diamond items") end,
    addDescriptionModifier = function(_, _, filter, callback, position)
        modifierCount = modifierCount + 1
        eidFilter, modify, modifierPosition = filter, callback, position
    end,
}
local qualityGame, quality = install("quality")
local blindness = 0
qualityGame.GetRoom = function() return { GetRenderScrollOffset = Vector } end
qualityGame.GetLevel = function() return { GetCurses = function() return blindness end } end
qualityGame.frame = 12
local pedestal = {
    Visible = true, SubType = moddedQuality4, InitSeed = 0, Position = Vector(), PositionOffset = Vector(), GetSprite = Sprite,
}
quality("MC_POST_GAME_STARTED")
quality("MC_POST_GAME_STARTED")
equal(modifierCount, 1, "One EID modifier provides diamond quality and localized descriptions")
equal(modifierPosition, 1, "The description applies before other EID modifiers append previews")

local diamondDescriptions = include("scripts/diamond-descriptions")
local descriptionCount = 0
for _ in pairs(diamondDescriptions) do descriptionCount = descriptionCount + 1 end
equal(descriptionCount, #officialDiamondIds, "Only the official diamond items have custom EID text")

local function eidDescription(id, variant)
    return {
        ObjType = EntityType.ENTITY_PICKUP,
        ObjVariant = variant or PickupVariant.PICKUP_COLLECTIBLE,
        ObjSubType = id,
        Quality = itemConfigs[id] and itemConfigs[id].Quality,
        Description = "Original EID description",
        Name = "Original localized item name",
        Charges = 6,
    }
end

for _, id in ipairs(officialDiamondIds) do
    local text = assert(diamondDescriptions[id], "Missing EID description for diamond item " .. id)
    assert(type(text.en_us) == "string" and text.en_us:find("%S"), "Missing English EID text for diamond item " .. id)
    assert(type(text.zh_cn) == "string" and text.zh_cn:find("%S"), "Missing Chinese EID text for diamond item " .. id)
    assert(text.en_us ~= text.zh_cn, "EID translations must differ for diamond item " .. id)
    for _, language in ipairs({ "en_us", "zh_cn" }) do
        currentLanguage = language
        local desc = eidDescription(id)
        local nativeQuality = desc.Quality
        equal(eidFilter(desc), true, "Official diamond matches EID item filter for ID " .. id)
        local result = modify(desc)
        equal(result.Quality, 5, "EID displays the diamond tier for ID " .. id)
        equal(result.Description, text[language], "EID applies " .. language .. " text for ID " .. id)
        equal(result.Name, "Original localized item name", "EID preserves the existing localized item name")
        equal(result.Charges, 6, "The quality modifier preserves the existing charge information")
        equal(itemConfigs[id].Quality, nativeQuality, "ItemConfig remains compatible with vanilla quality checks")
    end
end

currentLanguage = "fr"
local dataminerDesc = eidDescription(C.COLLECTIBLE_DATAMINER)
equal(modify(dataminerDesc).Description, diamondDescriptions[C.COLLECTIBLE_DATAMINER].en_us,
    "Other EID languages fall back to the English diamond description")
local moddedDesc = eidDescription(moddedQuality4)
moddedDesc.Quality = nil
equal(eidFilter(moddedDesc), true, "Other mods' quality 4 items still receive the diamond tier")
equal(modify(moddedDesc).Quality, 5, "EID displays the diamond tier without a custom description")
equal(moddedDesc.Description, "Original EID description", "A quality upgrade alone preserves the original EID text")
local ordinaryDesc = eidDescription(2)
ordinaryDesc.Quality = 4
equal(not eidFilter(ordinaryDesc), true, "A native quality 3 item stays outside the modifier")
equal(not eidFilter(eidDescription(4, 350)), true, "A non-collectible uses its original EID text even with a diamond ID")
quality("MC_POST_PICKUP_RENDER", 100, pedestal, Vector())
equal(drawCount, 1, "An exposed diamond draws its black badge")
blindness = LevelCurse.CURSE_OF_BLIND
quality("MC_POST_PICKUP_RENDER", 100, pedestal, Vector())
equal(drawCount, 1, "Curse of the Blind does not reveal the diamond badge")

local drawCalls = {}
Sprite = function()
    return {
        Load = function(self, path) self.path = path end,
        SetFrame = function(self, animation) self.animation = animation end,
        Render = function(self, position, clamp, endClamp)
            drawCalls[#drawCalls + 1] = {
                path = self.path, animation = self.animation, position = position,
                size = self.Scale, color = self.Color, clamp = clamp, endClamp = endClamp,
            }
        end,
    }
end
Vector = function(x, y) return { X = x, Y = y } end
Isaac.GetScreenWidth = function() return 512 end
Isaac.GetScreenHeight = function() return 288 end
local hudPlayers = { player }
Isaac.GetPlayer = function(index) return hudPlayers[index + 1] end
SeedEffect = { SEED_NO_HUD = 10 }
Options = { HUDOffset = 1 }
player.IsCoopGhost = function() return false end
player.IsSubPlayer = function() return false end
player.GetMainTwin = function(self) return self end
player.GetCard = function() return 0 end
player.GetPill = function() return 0 end
player.GetMaxPocketItems = function() return 4 end
game.IsPaused = function() return false end
game.GetHUD = function() return { IsVisible = function() return true end } end
game.GetSeeds = function() return { HasSeedEffect = function() return false end } end
game.GetNumPlayers = function() return #hudPlayers end

-- The installer copies PACKAGE_ROOT into the mod directory. The engine reads
-- shader definitions from the content subfolder inside that installed package.
local shaderFile = assert(io.open("mods/just-win3/content/content/shaders.xml", "r"))
local shaderName = assert(shaderFile:read("*a"):match('<shader%s+name="([^"]+)"'))
shaderFile:close()

local function renderActiveHud()
    return active("MC_GET_SHADER_PARAMS", nil, shaderName)
end

local chargeModifiers = {}
EID.addDescriptionModifier = function(_, name, filter, callback)
    chargeModifiers[name] = { filter = filter, callback = callback }
end
Isaac.GetItemConfig = getNativeItemConfig
player.items[0], player.charges[0], player.battery[0] = C.COLLECTIBLE_D6, 6, 0
active("MC_POST_GAME_STARTED")
active("MC_POST_RENDER")
equal(#drawCalls, 0, "The charge overlay cannot draw before the vanilla HUD")
active("MC_GET_SHADER_PARAMS", nil, "OtherMod")
equal(#drawCalls, 0, "Other screen passes do not duplicate the overlay")

local function assertStartingD6Fill(earned)
    drawCalls = {}
    renderActiveHud()
    equal(drawCalls[#drawCalls].animation, "BarOverlay2", "Starting D6 uses the vanilla two-charge dividers")
    equal(drawCalls[1].animation, "BarEmpty", "The charge track always uses the native background")
    if earned > 0 then
        equal(drawCalls[2].animation, "BarFull", "The charge fill comes from the native bar")
        equal(drawCalls[2].clamp.Y, 3 + 23 * (1 - earned / 2), "Fill matches the visible two-charge capacity")
    else
        equal(#drawCalls, 2, "An empty bar has no fill")
    end
end

assertStartingD6Fill(2)
for earned = 0, 2 do
    player.charges[0] = earned
    active("MC_POST_PEFFECT_UPDATE", nil, player)
    local engineCharge = earned == 2 and nativeCosts[C.COLLECTIBLE_D6] or earned
    equal(player.charges[0], engineCharge, "Starting D6 becomes ready after two normal charges")
    assertStartingD6Fill(earned)
end

for activeId, expected in pairs({ [105] = 2, [723] = 2, [489] = 2, [711] = 2, [625] = 4, [441] = 4 }) do
    player.items[0], player.charges[0], player.battery[0] = activeId, 1, 0
    drawCalls = {}
    equal(renderActiveHud(), nil, "The post-HUD callback leaves its screen shader disabled")
    equal(drawCalls[3].path, "gfx/ui/ui_chargebar.anm2", "The charge graphics use the original game asset")
    equal(drawCalls[3].animation, "BarOverlay" .. expected, "The native dividers match the new capacity")
    equal(drawCalls[2].clamp.Y, 3 + 23 * (1 - 1 / expected), "The native fill is scaled to the new capacity")
    equal(drawCalls[1].position.X, 58, "Primary overlay is centered on the native bar")
    equal(drawCalls[1].position.Y, 35, "The dividers line up with the native bar")
    equal(drawCalls[1].endClamp.X, 6, "The native shadow is clipped on the right")
    equal(drawCalls[1].endClamp.Y, 5, "The native shadow is clipped at the bottom")
    local modifier = chargeModifiers.JustWin3ActiveCharges
    local chargeType = activeId == C.COLLECTIBLE_D_INFINITY and ItemConfig.CHARGE_SPECIAL or ItemConfig.CHARGE_NORMAL
    local desc = {
        ObjType = 5, ObjVariant = 100, ObjSubType = activeId, Charges = nativeCosts[activeId], ChargeType = chargeType,
    }
    equal(modifier.filter(desc), true, "Target item matches the EID modifier")
    local result = modifier.callback(desc)
    equal(result.Charges, expected, "EID and the HUD use the same capacity")
    equal(result.ChargeType, ItemConfig.CHARGE_NORMAL, "EID prints the charge count as a numeral")
end
player.items[0], player.charges[0], player.battery[0] = C.COLLECTIBLE_D6, 6, 1
drawCalls = {}
renderActiveHud()
equal(drawCalls[2].clamp.Y, 3, "Normal fill is limited to one full cycle")
equal(drawCalls[3].clamp.Y, 14.5, "One spare charge fills half the native battery track")
equal(drawCalls[3].color.RO, 1, "The native red color offset turns battery fill gold")
equal(drawCalls[4].color.RO, nil, "The battery color does not tint the native dividers")

player.items[0] = C.COLLECTIBLE_R_KEY
drawCalls = {}
renderActiveHud()
equal(#drawCalls, 0, "An active with untouched charge behavior keeps the native UI")
player.kind = PlayerType.PLAYER_LAZARUS2_B
player.items[1], player.items[pocket] = C.COLLECTIBLE_D6, C.COLLECTIBLE_FLIP
player.charges[1], player.charges[2] = 1, 1
renderActiveHud()
equal(drawCalls[1].position.X, 14, "Schoolbag uses the secondary slot")
equal(drawCalls[3].size.Y, 0.5, "Schoolbag renders the normal charge bar at native half scale")
equal(drawCalls[4].position.X, 494, "Pocket active uses the right-hand position")
equal(drawCalls[6].animation, "BarOverlay2", "Pocket Flip uses the native two-charge dividers")
player.GetCard = function(_, slot) return slot == 0 and 1 or 0 end
drawCalls = {}
renderActiveHud()
equal(drawCalls[4].position.X, 493, "Pocket active follows the compact slot after a card")
equal(drawCalls[4].position.Y, 254.5, "Compact pocket charge bar uses the correct vertical position")

player.kind = nil
player.items[1], player.items[pocket] = 0, 0

do
    local voltGame, volt = install("actives")
    local voltPlayer = setmetatable({
        items = { [0] = C.COLLECTIBLE_D6, [1] = C.COLLECTIBLE_MEGA_MUSH, [pocket] = C.COLLECTIBLE_FLIP },
        charges = {}, battery = {}, data = {}, inventory = { [C.COLLECTIBLE_4_5_VOLT] = true },
        GetCard = function() return 0 end,
        NeedsCharge = function(self, slot)
            local maximum = nativeChargeLimit(self, slot)
            return maximum ~= nil and (self:GetActiveCharge(slot) < maximum
                or self:HasCollectible(C.COLLECTIBLE_BATTERY) and self:GetBatteryCharge(slot) < maximum)
        end,
    }, { __index = player })
    local enemyDamage = 0
    local stageType = StageType.STAGETYPE_ORIGINAL
    local room = { GetEnemyDamageInflicted = function() return enemyDamage end }
    local level = {
        GetStage = function() return LevelStage.STAGE1_1 end,
        GetStageType = function() return stageType end,
    }
    voltGame.GetRoom = function() return room end
    voltGame.GetLevel = function() return level end
    voltGame.GetHUD, voltGame.GetSeeds, voltGame.IsPaused = game.GetHUD, game.GetSeeds, game.IsPaused
    hudPlayers[1] = voltPlayer

    local function updateVolt(damage, slot, nativeCharge, nativeSpare)
        enemyDamage = damage
        voltGame.frame = voltGame.frame + 1
        voltPlayer.FrameCount = voltGame.frame
        if slot then
            voltPlayer.charges[slot] = nativeCharge
            voltPlayer.battery[slot] = nativeSpare
        end
        volt("MC_POST_PEFFECT_UPDATE", nil, voltPlayer)
        drawCalls = {}
        volt("MC_GET_SHADER_PARAMS", nil, shaderName)
    end

    local function assertPartial(x, charge, capacity, battery, label)
        for _, draw in ipairs(drawCalls) do
            if draw.animation == "BarFull" and draw.position.X == x and draw.color.A == 0.5 then
                equal(draw.clamp.Y, 3 + 23 * (1 - charge / capacity), label)
                equal(draw.color.RO or 0, battery and 1 or 0, label .. " uses the correct charge color")
                return
            end
        end
        error(label .. " is missing the partial charge fill")
    end

    updateVolt(0, 0, 0)
    updateVolt(30)
    assertPartial(58, 0.5, 2, false, "30 Basement I damage fills half a D6 charge")
    equal(voltPlayer:GetActiveCharge(0), 0, "A partial D6 charge does not grant an integer pip")
    updateVolt(0)
    assertPartial(58, 0.5, 2, false, "The previous frame's damage is not counted again")
    updateVolt(30)
    assertPartial(58, 1, 2, false, "60 damage fills the first D6 charge before the engine awards its pip")
    equal(voltPlayer:GetActiveCharge(0), 0, "Only the engine converts fractional progress into a pip")
    updateVolt(60, 0, 1)
    equal(voltPlayer:GetActiveCharge(0), 1, "One native damage charge leaves D6 unready")
    updateVolt(0, 0, 2)
    equal(voltPlayer:GetActiveCharge(0), 6, "Two native damage charges ready a diamond D6")
    equal(drawCalls[2].clamp.Y, 3, "The D6 HUD is completely full after 120 damage")

    updateVolt(30)
    assertPartial(14, 0.5, 4, false, "4.5 Volt charges Schoolbag after the primary active is ready")
    updateVolt(30)
    for earned = 1, 4 do
        updateVolt(earned < 4 and 60 or 0, 1, earned)
        equal(voltPlayer:GetActiveCharge(1), earned == 4 and 12 or earned,
            "Mega Mush readies on the fourth native damage charge")
    end
    updateVolt(30)
    assertPartial(494, 0.5, 2, false, "4.5 Volt charges the pocket active after Schoolbag is ready")

    voltPlayer.inventory[C.COLLECTIBLE_BATTERY] = true
    updateVolt(0, 0, 6, 1)
    updateVolt(30)
    assertPartial(58, 1.5, 2, true, "4.5 Volt displays progress on the shortened spare battery")
    equal(voltPlayer:GetBatteryCharge(0), 1, "Fractional battery progress does not grant a free pip")
    updateVolt(30)
    updateVolt(0, 0, 6, 2)
    equal(voltPlayer:GetBatteryCharge(0), 6, "Two native spare charges ready the second use")

    stageType = StageType.STAGETYPE_REPENTANCE
    voltPlayer.items[0] = C.COLLECTIBLE_SPINDOWN_DICE
    updateVolt(0, 0, 0)
    updateVolt(40)
    assertPartial(58, 0.5, 2, false, "The alt-path first floor uses 80 damage per charge")

    stageType = StageType.STAGETYPE_ORIGINAL
    voltGame.greedMode = true
    voltPlayer.items[0] = C.COLLECTIBLE_D6
    updateVolt(0, 0, 0)
    updateVolt(30)
    assertPartial(58, 0.5, 2, false, "Greed Basement I also uses 60 damage per charge")

    voltPlayer.inventory[C.COLLECTIBLE_BATTERY] = nil
    updateVolt(0)
    voltPlayer.items[0], voltPlayer.items[1] = C.COLLECTIBLE_MEGA_MUSH, C.COLLECTIBLE_D6
    voltPlayer.charges[0], voltPlayer.charges[1] = 12, 0
    updateVolt(0)
    assertPartial(14, 0.5, 2, false, "The D6 keeps its partial charge when swapped with a full Schoolbag active")

    hudPlayers[1] = player
end

local secondPlayer = setmetatable({
    items = { [0] = C.COLLECTIBLE_D6 }, charges = { [0] = 1 }, battery = {},
}, { __index = player })
hudPlayers[2] = secondPlayer
drawCalls = {}
renderActiveHud()
equal(drawCalls[1].position.X, 351, "Second player's bar is laid out separately")
game.GetHUD = function() return { IsVisible = function() return false end } end
drawCalls = {}
renderActiveHud()
equal(#drawCalls, 0, "The overlay respects the HUD being hidden")

print("Just Win 3 core: " .. checks .. " checks passed")
