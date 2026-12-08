local env = setmetatable({}, { __index = _ENV })
env.ModCallbacks = setmetatable({}, { __index = function(_, name) return name end })
env.CollectibleType = { COLLECTIBLE_MOMS_SHOVEL = 552, COLLECTIBLE_WE_NEED_TO_GO_DEEPER = 84 }
env.GridEntityType = { GRID_TRAPDOOR = 17, GRID_STAIRS = 18 }
env.GridRooms = { ROOM_DUNGEON_IDX = -4, ROOM_GIDEON_DUNGEON_IDX = -11 }
env.RoomType = { ROOM_DEFAULT = 1, ROOM_DUNGEON = 16 }
env.LevelStateFlag = { STATE_ITEM_DUNGEON_FOUND = 13 }
env.CallbackPriority = { EARLY = -100, DEFAULT = 0, LATE = 100 }
env.EntityType = { ENTITY_PICKUP = 5 }
env.PickupVariant = { PICKUP_COLLECTIBLE = 100 }
env.UseFlag = { USE_OWNED = 1 << 2, USE_CARBATTERY = 1 << 5 }

local vectorMethods = {}
function vectorMethods:DistanceSquared(other)
    return (self.X - other.X)^2 + (self.Y - other.Y)^2
end
function vectorMethods:Distance(other) return math.sqrt(self:DistanceSquared(other)) end
function vectorMethods:LengthSquared() return self.X^2 + self.Y^2 end
local vector = {}
setmetatable(vector, { __call = function(_, x, y)
    return setmetatable({ X = x, Y = y }, {
        __index = vectorMethods,
        __sub = function(a, b) return vector(a.X - b.X, a.Y - b.Y) end,
        __eq = function(a, b) return a.X == b.X and a.Y == b.Y end,
    })
end })
vector.Zero = vector(0, 0)
env.Vector = vector
env.GetPtrHash = function(entity) return entity end

local C, Grid, Rooms = env.CollectibleType, env.GridEntityType, env.GridRooms
local OWNED = env.UseFlag.USE_OWNED
local SHOVEL = C.COLLECTIBLE_MOMS_SHOVEL
local DUNGEON_FOUND = env.LevelStateFlag.STATE_ITEM_DUNGEON_FOUND
local QUEST = 99
local options = { 10, 11, 12, 13, 14 }
local callbacks, run = {}, {}
local currentIndex, stageSeed, frame = 7, 300, 1
local rooms, spawnCount, rerollCount = {}, 0, 0
local dungeonFound = false
local playerData = {}
local player = { Position = vector(120, 80), GetData = function() return playerData end }

local function roomFor(index)
    local data = rooms[index]
    if not data then
        data = { grid = {}, pickups = {}, seed = stageSeed * 100 + index }
        rooms[index] = data
    end
    return data
end

local function gridPosition(_, index) return vector(40 + index * 40, 80) end
local room = {
    GetGridSize = function() return 8 end,
    GetGridEntity = function(_, i) return roomFor(currentIndex).grid[i] end,
    GetGridPosition = gridPosition,
    GetGridIndex = function(_, pos) return math.floor((pos.X - 40) / 40 + 0.5) end,
    GetSpawnSeed = function() return roomFor(currentIndex).seed end,
    GetType = function() return currentIndex < 0 and env.RoomType.ROOM_DUNGEON or env.RoomType.ROOM_DEFAULT end,
    FindFreePickupSpawnPosition = function(_, pos) return pos end,
    GetCenterPos = function() return vector(320, 280) end,
}
local level = {
    GetDungeonPlacementSeed = function() return stageSeed end,
    GetCurrentRoomIndex = function() return currentIndex end,
    GetCurrentRoomDesc = function()
        return { SafeGridIndex = currentIndex, Data = { Type = room:GetType() }, SpawnSeed = room:GetSpawnSeed() }
    end,
    GetStateFlag = function(_, flag)
        assert(flag == DUNGEON_FOUND, "Only the native item-generated Crawl Space flag is read")
        return dungeonFound
    end,
    SetStateFlag = function(_, flag, enabled)
        assert(flag == DUNGEON_FOUND, "Only the native item-generated Crawl Space flag is changed")
        dungeonFound = enabled
    end,
}
local game = {
    GetRoom = function() return room end,
    GetLevel = function() return level end,
    GetNumPlayers = function() return 1 end,
    GetFrameCount = function() return frame end,
}
local mod = {}
function mod:AddPriorityCallback(event, priority, fn, filter)
    callbacks[event] = callbacks[event] or {}
    local entries = callbacks[event]
    entries[#entries + 1] = { fn = fn, filter = filter, priority = priority, order = #entries + 1 }
    table.sort(entries, function(a, b)
        if a.priority == b.priority then return a.order < b.order end
        return a.priority < b.priority
    end)
end

function mod:AddCallback(event, fn, filter)
    self:AddPriorityCallback(event, env.CallbackPriority.DEFAULT, fn, filter)
end

local function pedestal(id)
    local pickups = roomFor(currentIndex).pickups
    local data = {}
    local pickup = {
        SubType = id, InitSeed = 901 + #pickups, Position = vector(200 + #pickups * 40, 140),
        Touched = false, Price = 0, OptionsPickupIndex = 0,
        ToPickup = function(self) return self end,
        Exists = function() return true end,
        GetData = function() return data end,
        Remove = function(self) self.SubType = 0 end,
    }
    pickups[#pickups + 1] = pickup
    return pickup
end

env.Isaac = {
    FindByType = function() return roomFor(currentIndex).pickups end,
    GetPlayer = function() return player end,
    Spawn = function(kind, variant, id, pos)
        assert(kind == env.EntityType.ENTITY_PICKUP and variant == env.PickupVariant.PICKUP_COLLECTIBLE,
            "Shovel rewards spawn as collectible pedestals")
        spawnCount = spawnCount + 1
        local p = pedestal(id)
        p.Position = pos
        return p
    end,
}

local function fire(event, ...)
    local id = select(1, ...)
    for _, callback in ipairs(callbacks[event] or {}) do
        if not callback.filter or callback.filter == id then
            local result = callback.fn(mod, ...)
            if event == "MC_PRE_USE_ITEM" and result ~= nil then return result end
        end
    end
end

local function isOrdinary(id) return id ~= QUEST and id > 0 end
local function setItem(pickup, id)
    assert(isOrdinary(pickup.SubType), "Only ordinary pedestals may reroll")
    rerollCount = rerollCount + 1
    pickup.SubType = id
end

local rollCalls = 0
local function rollRoomItem(seed, excluded, seen)
    assert(type(seed) == "number" and seed > 0, "Shovel rolls have a deterministic seed")
    rollCalls = rollCalls + 1
    for _, id in ipairs(options) do
        if id ~= excluded and not (seen[id] or seen[tostring(id)]) then return id end
    end
end

local function loadModule(continued)
    callbacks = {}
    local module = assert(loadfile("mods/just-win3/content/scripts/shovel-crawlspace.lua", "t", env))()
    module(mod, game, function() return run end, isOrdinary, setItem, rollRoomItem)
    fire("MC_POST_GAME_STARTED", continued == true)
end

local function gridEntity(index, kind, variant)
    roomFor(currentIndex).grid[index] = {
        GetType = function() return kind end,
        GetVariant = function() return variant end,
        GetGridIndex = function() return index end,
        Position = gridPosition(nil, index),
    }
end

local function use(item, index, kind, variant, flags)
    flags = flags or OWNED
    if index then player.Position = room:GetGridPosition(index) end
    if fire("MC_PRE_USE_ITEM", item, nil, player, flags) ~= true then
        if index and not room:GetGridEntity(index) then
            if kind == Grid.GRID_STAIRS and (variant or 0) == 0 then
                if level:GetStateFlag(DUNGEON_FOUND) then
                    kind = Grid.GRID_TRAPDOOR
                else
                    level:SetStateFlag(DUNGEON_FOUND, true)
                end
            end
            gridEntity(index, kind, variant or 0)
        end
        fire("MC_USE_ITEM", item, nil, player, flags)
    end
    frame = frame + 1
    fire("MC_POST_UPDATE")
end

local function enter(index, exitRoom, exitGrid, pickupIds)
    currentIndex = index
    level.DungeonReturnRoomIndex = exitRoom
    level.DungeonReturnPosition = exitGrid and gridPosition(nil, exitGrid) or vector.Zero
    if pickupIds then
        roomFor(index).pickups = {}
        for _, id in ipairs(pickupIds) do pedestal(id) end
    end
    fire("MC_POST_NEW_ROOM")
    frame = frame + 1
    fire("MC_POST_UPDATE")
end

local function nextFloor(seed)
    stageSeed, rooms, currentIndex = seed, {}, 7
    dungeonFound = false
    fire("MC_POST_NEW_LEVEL")
    fire("MC_POST_NEW_ROOM")
end

loadModule(false)

gridEntity(1, Grid.GRID_STAIRS, 0)
use(SHOVEL, 3, Grid.GRID_TRAPDOOR)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 1, {})
assert(spawnCount == 0 and rollCalls == 0, "A next-floor trapdoor and an old staircase grant nothing")

enter(7)
use(C.COLLECTIBLE_WE_NEED_TO_GO_DEEPER, 2, Grid.GRID_STAIRS)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 2, {})
assert(spawnCount == 0 and rollCalls == 0, "Other active items keep their native Crawl Space behavior")

enter(7)
use(SHOVEL, 4, Grid.GRID_STAIRS)
enter(Rooms.ROOM_GIDEON_DUNGEON_IDX, 7, 4, {})
assert(spawnCount == 0 and rollCalls == 0, "Gideon's dungeon is excluded")
enter(7)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 1, {})
assert(spawnCount == 0 and rollCalls == 0, "A different staircase in the same source room leaves the dig pending")
enter(7)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 4, { 10, QUEST })
assert(spawnCount == 0 and rollCalls == 0, "The first Shovel visit keeps a fresh native pedestal")
assert(roomFor(currentIndex).pickups[1].SubType == 10 and roomFor(currentIndex).pickups[2].SubType == QUEST,
    "Both the native reward and the quest item remain")

enter(7)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 4, {})
assert(spawnCount == 0 and rollCalls == 0, "Reusing the same Shovel opening grants nothing after the first visit")

nextFloor(301)
use(SHOVEL, 5, Grid.GRID_STAIRS)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 5, { 10, QUEST })
assert(spawnCount == 0 and rerollCount == 1 and roomFor(currentIndex).pickups[1].SubType == 11,
    "Later Shovel digs reroll a repeated native reward in place")
assert(roomFor(currentIndex).pickups[2].SubType == QUEST, "Reroll leaves the quest pickup unchanged")

nextFloor(302)
use(SHOVEL, 4, Grid.GRID_STAIRS)
loadModule(true)
enter(Rooms.ROOM_DUNGEON_IDX, 7, 4, { QUEST })
assert(spawnCount == 1 and roomFor(currentIndex).pickups[2].SubType == 12,
    "Continuing retains attribution and excludes previous Shovel rewards when adding a missing pedestal")
local quest = roomFor(currentIndex).pickups[1]
assert(quest.SubType == QUEST, "Quest-only dungeons receive a reward without replacing their quest item")

local bossRushIndex = -5
nextFloor(303)
enter(bossRushIndex)
use(SHOVEL, 4, Grid.GRID_STAIRS)
enter(Rooms.ROOM_DUNGEON_IDX, 7, nil, { 10 })
assert(roomFor(currentIndex).pickups[1].SubType == 13,
    "An unambiguous staircase in an off-grid origin uses the actual previous room")

nextFloor(304)
enter(bossRushIndex)
gridEntity(2, Grid.GRID_STAIRS, 0)
use(SHOVEL, 4, Grid.GRID_STAIRS)
player.Position = gridPosition(nil, 7)
fire("MC_POST_UPDATE")
enter(Rooms.ROOM_DUNGEON_IDX, 7, nil, { 10 })
assert(roomFor(currentIndex).pickups[1].SubType == 10,
    "Without a return position or contact, two possible off-grid entrances cannot be attributed")
enter(bossRushIndex)
player.Position = gridPosition(nil, 4)
fire("MC_POST_UPDATE")
enter(Rooms.ROOM_DUNGEON_IDX, 7, nil, { 10 })
assert(roomFor(currentIndex).pickups[1].SubType == 14,
    "Standing over one of several off-grid entrances identifies the correct dig")

run = {}
nextFloor(305)
local initialSpawns, initialRerolls = spawnCount, rerollCount
use(SHOVEL, 1, Grid.GRID_STAIRS)
assert(room:GetGridEntity(1):GetType() == Grid.GRID_STAIRS and level:GetStateFlag(DUNGEON_FOUND),
    "The first Mom's Shovel dig keeps vanilla's discovery flag")
enter(Rooms.ROOM_DUNGEON_IDX, 7, 1, {})
assert(spawnCount == initialSpawns + 1 and roomFor(currentIndex).pickups[1].SubType == 10,
    "The first tracked opening offers one reward")
roomFor(currentIndex).pickups[1].SubType = 0

enter(7)
use(SHOVEL, 2, Grid.GRID_STAIRS)
assert(room:GetGridEntity(2):GetType() == Grid.GRID_STAIRS and level:GetStateFlag(DUNGEON_FOUND),
    "A distinct Mom's Shovel dig on the same floor bypasses and then restores the flag")
enter(Rooms.ROOM_DUNGEON_IDX, 7, 2)
assert(spawnCount == initialSpawns + 2 and roomFor(currentIndex).pickups[2].SubType == 11,
    "A second opening on the same floor offers a new reward after the first is taken")
roomFor(currentIndex).pickups[2].SubType = 0
enter(7)
use(SHOVEL, 2, Grid.GRID_STAIRS)
assert(room:GetGridEntity(2):GetType() == Grid.GRID_STAIRS,
    "Using Mom's Shovel on an existing opening leaves the staircase in place")
enter(Rooms.ROOM_DUNGEON_IDX, 7, 2)
assert(spawnCount == initialSpawns + 2 and rerollCount == initialRerolls,
    "Revisiting the second dig creates no additional reward")

enter(7)
use(C.COLLECTIBLE_WE_NEED_TO_GO_DEEPER, 3, Grid.GRID_STAIRS)
assert(room:GetGridEntity(3):GetType() == Grid.GRID_TRAPDOOR,
    "We Need to Go Deeper still sees the native same-floor restriction")
use(SHOVEL, nil)
assert(level:GetStateFlag(DUNGEON_FOUND), "A failed dig restores a previously set flag")

local cancelShovel = true
mod:AddPriorityCallback(env.ModCallbacks.MC_PRE_USE_ITEM, env.CallbackPriority.LATE + 1, function()
    if cancelShovel then
        assert(not level:GetStateFlag(DUNGEON_FOUND), "Cancellation happens after the temporary flag clear")
        return true
    end
end, SHOVEL)
use(SHOVEL, 4, Grid.GRID_STAIRS)
assert(not room:GetGridEntity(4) and level:GetStateFlag(DUNGEON_FOUND),
    "A canceled active use cannot leave the native Crawl Space flag cleared")
assert(fire("MC_PRE_USE_ITEM", SHOVEL, nil, player, OWNED) == true,
    "Another canceled dig leaves the flag temporarily cleared")
fire("MC_PRE_USE_ITEM", C.COLLECTIBLE_WE_NEED_TO_GO_DEEPER, nil, player, OWNED)
assert(level:GetStateFlag(DUNGEON_FOUND), "Another item sees the original flag even before the frame ends")
cancelShovel = false
use(C.COLLECTIBLE_WE_NEED_TO_GO_DEEPER, 4, Grid.GRID_STAIRS)
assert(room:GetGridEntity(4):GetType() == Grid.GRID_TRAPDOOR, "An unrelated dig after cancellation is still restricted")
use(SHOVEL, 5, Grid.GRID_STAIRS, 0, OWNED | env.UseFlag.USE_CARBATTERY)
assert(room:GetGridEntity(5):GetType() == Grid.GRID_TRAPDOOR, "Car Battery does not bypass the native restriction")

nextFloor(306)
use(SHOVEL, nil)
assert(not level:GetStateFlag(DUNGEON_FOUND), "A failed dig does not consume an undiscovered floor")

print("Just Win 3 Mom's Shovel Crawl Space checks passed")
