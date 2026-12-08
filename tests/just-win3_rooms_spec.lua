local scriptDir = "mods/just-win3/content/scripts/"
local env = setmetatable({}, { __index = _ENV })
local callbacks = {}
local function check(value, label) assert(value, label) end
local itemDefs = {}

local function define(id, quality, available, quest)
    itemDefs[id] = {
        ID = id, Quality = quality, GfxFileName = "item" .. id,
        IsAvailable = function() return available ~= false end,
        HasTags = function() return quest == true end,
        IsCollectible = function() return true end,
    }
end

env.CollectibleType = { COLLECTIBLE_BREAKFAST = 1, COLLECTIBLE_MAGIC_SKIN = 9,
    COLLECTIBLE_GLITCHED_CROWN = 12, COLLECTIBLE_SACRED_ORB = 13, COLLECTIBLE_FLIP = 14,
    COLLECTIBLE_CHAOS = 15, COLLECTIBLE_MOMS_SHOVEL = 552 }
env.ItemConfig = { TAG_QUEST = 1 }
env.ItemPoolType = { POOL_NULL = -1, POOL_TREASURE = 0 }
env.PickupVariant = { PICKUP_COLLECTIBLE = 100 }
env.EntityType = { ENTITY_PICKUP = 5 }
env.LevelCurse = { CURSE_OF_BLIND = 64 }
env.LevelStateFlag = { STATE_ITEM_DUNGEON_FOUND = 13 }
env.CallbackPriority = { EARLY = -100, LATE = 100 }
env.GridRooms = { ROOM_DUNGEON_IDX = -4 }
env.ActiveSlot = { SLOT_POCKET = 2 }
env.UseFlag = { USE_OWNED = 1 << 2, USE_CARBATTERY = 1 << 5 }
env.ModCallbacks = setmetatable({}, { __index = function(_, name) return name end })
env.ModCallbacks.MC_POST_ADD_COLLECTIBLE = false
env.GetPtrHash = function(entity) return entity end
env.EntityPtr = function(entity) return { Ref = entity } end
local roll = 0
env.RNG = function()
    return {
        SetSeed = function() end,
        RandomInt = function(_, size) return roll % size end,
        Next = function() return 223344 end,
    }
end
env.include = function(path)
    return assert(loadfile(scriptDir .. assert(path:match("scripts/(.*)")) .. ".lua", "t", env))()
end

define(1, 0)
define(2, 2)
define(3, 3)
define(4, 4)
define(5, 3, true, true)
define(6, 4, false)
define(7, 1)
define(8, 1)
define(10, 1)
define(11, 1)

local owned, entities, run = {}, {}, {}
local frame, spawnSeed, actualPool, removed = 0, 445566, 0, {}
local certificate = false
local poolDraws = 0
local player = {
    ToPlayer = function(self) return self end,
    HasCollectible = function(_, id) return owned[id] == true end,
    GetActiveItem = function() return 0 end,
    GetCollectibleCount = function() return 0 end,
}
local config = {
    GetCollectibles = function() return { Size = 16 } end,
    GetCollectible = function(_, id) return itemDefs[id] end,
}
env.Isaac = {
    GetPlayer = function() return player end,
    GetItemConfig = function() return config end,
    FindByType = function() return entities end,
}
local room = {
    GetSpawnSeed = function() return spawnSeed end,
    GetGridIndex = function() return 11 end,
    GetType = function() return 3 end,
}
local roomDesc = { Data = {}, SafeGridIndex = 15 }
local level = {
    GetCurrentRoomDesc = function() return roomDesc end,
    GetCurrentRoomIndex = function() return roomDesc.SafeGridIndex end,
    GetDungeonPlacementSeed = function() return 123456 end,
    GetRoomByIdx = function(_, index, dimension)
        if index < 0 or dimension == (certificate and 2 or 0) then return roomDesc end
        return {}
    end,
    GetCurses = function() return 0 end,
}
local function fire(name, ...)
    local result
    for _, entry in ipairs(callbacks[name] or {}) do
        local useItem = name == "MC_PRE_USE_ITEM" or name == "MC_USE_ITEM"
        if not useItem or not entry.filter or entry.filter == select(1, ...) then
            local returned = entry.fn(nil, ...)
            if returned ~= nil then result = returned end
        end
    end
    return result
end
local pool = {
    GetLastPool = function() return actualPool end,
    GetPoolForRoom = function() return 0 end,
    CanSpawnCollectible = function(_, id) return not removed[id] end,
    GetCollectible = function(_, poolType, decrease, seed)
        poolDraws = poolDraws + 1
        return fire("MC_POST_GET_COLLECTIBLE", 3, poolType, decrease, seed) or 3
    end,
}
local game = {
    GetFrameCount = function() return frame end,
    GetLevel = function() return level end,
    GetRoom = function() return room end,
    GetNumPlayers = function() return 1 end,
    GetItemPool = function() return pool end,
}
local mod = {
    AddCallback = function(_, name, fn, filter)
        callbacks[name] = callbacks[name] or {}
        table.insert(callbacks[name], { fn = fn, filter = filter })
    end,
}
function mod:AddPriorityCallback(name, _, fn, filter) self:AddCallback(name, fn, filter) end
local function reset()
    owned, entities, run, removed = {}, {}, {}, {}
    frame, spawnSeed, actualPool, certificate, roll, poolDraws = 0, spawnSeed + 1, 0, false, 0, 0
    env.EID = nil
    roomDesc.SafeGridIndex = 15
    player.QueuedItem = nil
    fire("MC_POST_GAME_STARTED")
end
local function pedestal(id)
    local data = {}
    local pickup = {
        SubType = id, InitSeed = 11 + #entities, FrameCount = 1, Charge = 0, OptionsPickupIndex = 1,
        ShopItemId = 2, Price = 15, AutoUpdatePrice = true, Timeout = -1, Wait = 20,
        ToPickup = function(self) return self end,
        Exists = function() return true end,
        GetData = function() return data end,
        GetSprite = function() return { ReplaceSpritesheet = function() end, LoadGraphics = function() end } end,
        Morph = function(self, _, _, newId, keepPrice, keepSeed, ignoreModifiers)
            check(keepPrice and keepSeed and ignoreModifiers, "cycle/flip morph preserves price and seed")
            self.SubType, self.OptionsPickupIndex = newId, 0
        end,
    }
    entities[#entities + 1] = pickup
    return pickup
end

env.include("scripts/rooms")(mod, game, function() return run end)

reset()
owned[13] = true
check(fire("MC_POST_GET_COLLECTIBLE", 2, 0, true, 100) == 3, "Q2 always becomes Q3")
check(fire("MC_POST_GET_COLLECTIBLE", 3, 0, true, 101) == 4, "Q3 can become diamond")
check(fire("MC_POST_GET_COLLECTIBLE", 3, 0, true, 102) == nil, "diamond reservation prevents duplicate")
check(fire("MC_POST_GET_COLLECTIBLE", 2, 0, true, 102) == 3, "Q3 fallback still upgrades Q2 after normal Q3 choices run out")
spawnSeed = spawnSeed + 1
roll = 33
check(fire("MC_POST_GET_COLLECTIBLE", 3, 0, true, 102) == nil, "Q3 remains Q3 at 33 or greater")
roll = 0
check(fire("MC_POST_GET_COLLECTIBLE", 3, 0, true, 103) == nil,
    "Sacred Orb cannot recycle a previously offered diamond in a later room")
player.QueuedItem = { Item = itemDefs[4] }
fire("MC_POST_UPDATE")
player.QueuedItem = nil
check(fire("MC_POST_GET_COLLECTIBLE", 3, 0, true, 103) == nil, "Q3 after diamond exhaustion")
check(fire("MC_POST_GET_COLLECTIBLE", 5, 0, true, 104) == nil, "quest items protected")

reset()
owned[12], actualPool = true, 0
player.QueuedItem = { Item = itemDefs[1] }
fire("MC_POST_UPDATE")
player.QueuedItem = nil
removed[2] = true
check(fire("MC_POST_GET_COLLECTIBLE", 1, 0, true, 104) == 2, "Crown fallbacks can recover removed unseen IDs")
check(fire("MC_POST_GET_COLLECTIBLE", 1, 0, true, 105) == 3, "Crown fallbacks avoid same room duplicates")
local rotating = pedestal(2)
local function observeCrown(pickup, choices, startFrame)
    for index, id in ipairs(choices) do
        pickup.SubType, frame = id, startFrame + 6 * (index - 1)
        fire("MC_POST_PICKUP_UPDATE", pickup)
    end
end
observeCrown(rotating, { 2, 3, 4, 7, 8 }, 0)
check(rotating.Wait == 20 and rotating.OptionsPickupIndex == 1, "Crown preserves pedestal wait and options group")
frame = 53
fire("MC_POST_PICKUP_UPDATE", rotating)
check(rotating.SubType == 8, "Crown shows one choice for 30 frames")
frame = 54
fire("MC_POST_PICKUP_UPDATE", rotating)
check(rotating.SubType == 2, "Crown advances to next choice at one second")

-- Stock rerolls can reuse the same address but have a new seed and new offers.
rotating.InitSeed = rotating.InitSeed + 1
rotating.Price, rotating.ShopItemId, rotating.OptionsPickupIndex = 11, 4, 2
observeCrown(rotating, { 4, 3, 10, 11, 7 }, 60)
frame = 113
fire("MC_POST_PICKUP_UPDATE", rotating)
check(rotating.SubType == 7, "a rerolled pedestal holds a new choice for a full second without reentry")
frame = 114
fire("MC_POST_PICKUP_UPDATE", rotating)
check(rotating.SubType == 4, "a rerolled pedestal advances through the new offers")
check(rotating.Price == 11 and rotating.ShopItemId == 4 and rotating.OptionsPickupIndex == 2,
    "slowing a shop reroll preserves the new price, shop slot and options group")

observeCrown(rotating, { 10, 8, 2, 11, 1 }, 120)
frame = 174
fire("MC_POST_PICKUP_UPDATE", rotating)
check(rotating.SubType == 10, "an overlapping same-seed reroll also discards the old offers")

reset()
owned[12] = true
local initiallyStatic = pedestal(2)
observeCrown(initiallyStatic, { 2, 2, 2, 2, 2, 2, 2 }, 0)
frame = 42
fire("MC_POST_PICKUP_UPDATE", initiallyStatic)
check(initiallyStatic.SubType == 2, "a static item stays static after observation times out")
initiallyStatic.InitSeed = initiallyStatic.InitSeed + 1
observeCrown(initiallyStatic, { 3, 4, 7, 8, 10 }, 48)
frame = 102
fire("MC_POST_PICKUP_UPDATE", initiallyStatic)
check(initiallyStatic.SubType == 3, "a previously static pedestal can start cycling after a reroll")

reset()
owned[14] = true
local function useFlip(native, flags)
    flags = flags or env.UseFlag.USE_OWNED
    fire("MC_PRE_USE_ITEM", 14, nil, player, flags)
    if native then native() end
    fire("MC_USE_ITEM", 14, nil, player, flags)
    fire("MC_POST_UPDATE")
end
local flippable = pedestal(2)
fire("MC_POST_PICKUP_UPDATE", flippable)
useFlip()
check(flippable.SubType == 3 and flippable.Price == 15, "Flip gives the ghost item at an unchanged shop pedestal")
useFlip(nil, env.UseFlag.USE_OWNED | env.UseFlag.USE_CARBATTERY)
check(flippable.SubType == 3, "Car Battery does not automatically swap the scripted alternate back")
useFlip()
check(flippable.SubType == 2, "Flip swaps back to the original side")
flippable.SubType = 0
useFlip()
check(flippable.SubType == 3, "Flip restores the second item after collection")
flippable.SubType = 0
useFlip()
check(flippable.SubType == 0, "Flip does not generate a third side after taking both")
flippable.SubType, flippable.Touched = 7, true
fire("MC_POST_PICKUP_UPDATE", flippable)
useFlip()
check(flippable.SubType == 7, "a previously held active does not reopen an exhausted pedestal")

for _, withEID in ipairs({ true, false }) do
    reset()
    owned[14] = true
    if withEID then
        env.EID = { getEntityData = function(_, pickup) return pickup.NativeAlternate end }
    end
    local native = pedestal(2)
    native.NativeAlternate = 4
    fire("MC_POST_PICKUP_UPDATE", native)
    local firstSeed = native.InitSeed
    useFlip(function()
        native.SubType, native.InitSeed, native.NativeAlternate = 4, firstSeed + 1, 2
    end)
    useFlip(function()
        native.SubType, native.InitSeed, native.NativeAlternate = 2, firstSeed, 4
    end)
    check(native.SubType == 2 and native.NativeAlternate == 4, "untaken native sides remain reversible")
    native.SubType = 0
    local drawsBeforeReveal = poolDraws
    useFlip(function()
        -- The stock game restores the last item with a new seed and clears its alternate.
        native.SubType, native.InitSeed, native.NativeAlternate = 4, native.InitSeed + 1, nil
    end)
    fire("MC_POST_PICKUP_UPDATE", native)
    check(native.SubType == 4 and poolDraws == drawsBeforeReveal, "the final native side does not roll a new alternate")

    fire("MC_POST_NEW_ROOM")
    fire("MC_POST_GAME_STARTED")
    native.SubType = 0
    useFlip()
    check(native.SubType == 0 and poolDraws == drawsBeforeReveal, "a continued native pedestal stays exhausted")

    entities = {}
    local newPickup = pedestal(2)
    newPickup.InitSeed = native.InitSeed + 1
    fire("MC_POST_PICKUP_UPDATE", newPickup)
    useFlip()
    check(newPickup.SubType == 3, "a new pedestal at the same position gets its own alternate")
end

reset()
owned[14] = true
local extended = pedestal(2)
function extended:HasFlipData() return self.NativeAlternate ~= nil end
function extended:InitFlipState(id) self.NativeAlternate = id end
fire("MC_POST_PICKUP_UPDATE", extended)
check(extended.NativeAlternate == 3, "the extended API installs the scripted alternate once")
extended.SubType = 0
useFlip(function()
    extended.SubType, extended.InitSeed, extended.NativeAlternate = 3, extended.InitSeed + 1, nil
end)
fire("MC_POST_PICKUP_UPDATE", extended)
check(extended.NativeAlternate == nil, "the extended API does not reinitialize the last side")
extended.SubType = 0
useFlip()
check(extended.SubType == 0, "the extended API leaves both sides consumed")

reset()
local teleportScheduled = false
local function nativeChoice(pickup)
    local group = pickup.OptionsPickupIndex
    if group ~= 0 then
        for _, other in ipairs(entities) do
            if other ~= pickup and other.OptionsPickupIndex == group then other.SubType = 0 end
        end
    end
    teleportScheduled = certificate and group == 1
    pickup.OptionsPickupIndex, pickup.SubType = 0, 0
end

roomDesc.SafeGridIndex = -5
local rushChoice, rushSibling = pedestal(2), pedestal(4)
fire("MC_POST_NEW_ROOM")
fire("MC_POST_PICKUP_UPDATE", rushSibling)
fire("MC_PRE_PICKUP_COLLISION", rushChoice, player)
check(rushChoice.OptionsPickupIndex == 1 and rushSibling.OptionsPickupIndex == 1,
    "off-grid Boss Rush keeps its native options despite dimension lookup aliasing")
nativeChoice(rushChoice)
check(rushSibling.SubType == 0 and not teleportScheduled, "Boss Rush clears the unchosen option normally")

reset()
certificate = true
local first, second = pedestal(2), pedestal(4)
local chestDrop = pedestal(7)
chestDrop.OptionsPickupIndex = 0
fire("MC_POST_NEW_ROOM")
check(first.OptionsPickupIndex == 0 and second.OptionsPickupIndex == 0, "certificate pedestals are independent")
fire("MC_PRE_PICKUP_COLLISION", chestDrop, player)
check(chestDrop.OptionsPickupIndex == 0, "a chest drop does not start a certificate return")
fire("MC_PRE_PICKUP_COLLISION", first, player)
check(first.OptionsPickupIndex == 1 and second.OptionsPickupIndex == 0, "only the selected exhibit gets the return marker")
fire("MC_POST_UPDATE")
check(first.OptionsPickupIndex == 0, "a failed collision releases the return marker")
local lateExhibit = pedestal(8)
fire("MC_PRE_PICKUP_COLLISION", first, player)
check(lateExhibit.OptionsPickupIndex == 0, "late exhibits are separated before collecting the chosen exhibit")
nativeChoice(first)
check(teleportScheduled and second.SubType == 4 and lateExhibit.SubType == 8,
    "a successful choice starts the native return and leaves other exhibits in place")
check(fire("MC_PRE_PICKUP_COLLISION", second, player) == true, "return countdown prevents taking another exhibit")
fire("MC_POST_GAME_STARTED")
check(fire("MC_PRE_PICKUP_COLLISION", second, player) == true, "a continued countdown still allows only one choice")
local exhibitRoomSeed = spawnSeed
entities, spawnSeed = {}, spawnSeed + 1
local nextRoomExhibit = pedestal(3)
fire("MC_POST_NEW_ROOM")
check(fire("MC_PRE_PICKUP_COLLISION", nextRoomExhibit, player) == true,
    "walking across the annex during the return still permits only one choice")
entities, certificate = {}, false
fire("MC_POST_NEW_ROOM")
entities, certificate, spawnSeed = { second }, true, exhibitRoomSeed
fire("MC_POST_GAME_STARTED")
check(fire("MC_PRE_PICKUP_COLLISION", second, player) == nil and second.OptionsPickupIndex == 1,
    "saved unchosen exhibits can still trigger a return on a new visit")
nativeChoice(second)
check(teleportScheduled, "the next certificate visit returns normally")

print("Just Win 3 room rules passed")
