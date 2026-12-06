local mod = RegisterMod("假如我直接赢 2", 1)
local game = Game()
local starSet = include("scripts/planetarium-set")(mod, game)
local latePlanetarium = include("scripts/late-planetarium")
local treasureType = RoomType.ROOM_TREASURE
local planetariumType = RoomType.ROOM_PLANETARIUM
local layoutVariants = {
    [RoomShape.ROOMSHAPE_1x1] = { normal = 0, greed = 59100 },
    [RoomShape.ROOMSHAPE_IH] = { normal = 4, greed = 59101 },
    [RoomShape.ROOMSHAPE_IV] = { normal = 3, greed = 59102 },
}
local layoutShapes = { RoomShape.ROOMSHAPE_1x1, RoomShape.ROOMSHAPE_IH, RoomShape.ROOMSHAPE_IV }

local layouts = {}
local active = false
local pending = false
local roomCount
local converting = false

local function hasQuestPedestal(data)
    -- Downpour and Dross use this dedicated layout to generate Knife Piece 1.
    if data.Name == "Knife Piece Room" then return true end

    local config = Isaac.GetItemConfig()
    for index = 0, data.SpawnCount - 1 do
        local spawn = data.Spawns:Get(index)
        for entryIndex = 0, spawn.EntryCount - 1 do
            local entry = spawn.Entries:Get(entryIndex)
            if entry.Type == EntityType.ENTITY_PICKUP and entry.Variant == PickupVariant.PICKUP_COLLECTIBLE
                and entry.Subtype > 0 then
                local item = config:GetCollectible(entry.Subtype)
                if item and item:HasTags(ItemConfig.TAG_QUEST) then return true end
            end
        end
    end
    return false
end

local function findMapRoom(level, descriptor)
    for dimension = 0, 1 do
        local room = level:GetRoomByIdx(descriptor.SafeGridIndex, dimension)
        if room.Data and room.ListIndex == descriptor.ListIndex then return room, dimension end
    end
end

local function findTargets(level, rooms, current)
    local targets = {}
    for index = 0, rooms.Size - 1 do
        local descriptor = rooms:Get(index)
        local data = descriptor and descriptor.Data
        if data and data.Type == treasureType and layoutVariants[data.Shape]
            and descriptor.SafeGridIndex >= 0 and descriptor.ListIndex ~= current.ListIndex
            and descriptor.VisitedCount == 0 and not hasQuestPedestal(data) then
            local writable = findMapRoom(level, descriptor)
            if writable then targets[#targets + 1] = writable end
        end
    end
    return targets
end

local function isExpectedLayout(data, shape, variant)
    return data and data.Type == planetariumType and data.Shape == shape and data.Variant == variant
end

local function loadLayout(level, shape, variant)
    if RoomConfig and RoomConfig.GetRoomByStageTypeAndVariant and StbType and StbType.SPECIAL_ROOMS then
        local data = RoomConfig.GetRoomByStageTypeAndVariant(StbType.SPECIAL_ROOMS, planetariumType, variant)
        if isExpectedLayout(data, shape, variant) then return data, false end
    end

    -- The vanilla Lua API exposes room configs through descriptors. The goto
    -- command loads the template into the debug descriptor before its warp.
    Isaac.ExecuteCommand("goto s.planetarium." .. variant)
    local data = level:GetRoomByIdx(GridRooms.ROOM_DEBUG_IDX).Data
    if isExpectedLayout(data, shape, variant) then return data, true end
    Isaac.DebugString("[Just Win 2] Could not load planetarium layout " .. variant)
    return false, true
end

local function prepareLayouts(level)
    if next(layouts) ~= nil then return false end
    local mode = game:IsGreedMode() and "greed" or "normal"
    local cancelWarp = false
    for _, shape in ipairs(layoutShapes) do
        local data, queuedWarp = loadLayout(level, shape, layoutVariants[shape][mode])
        layouts[shape] = data
        cancelWarp = cancelWarp or queuedWarp
    end
    return cancelWarp
end

local function refreshDoors(level, room, roomType, dimension)
    for slot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
        local door = room:GetDoor(slot)
        if door and door.TargetRoomType == treasureType then
            local target = level:GetRoomByIdx(door.TargetRoomIndex, dimension)
            if target.Data and target.Data.Type == planetariumType then
                door:SetRoomTypes(roomType, planetariumType)
            end
        end
    end
end

local function convertRooms(duringLoad)
    if not active or converting then return end
    local level = game:GetLevel()
    local rooms = level:GetRooms()
    if not pending and roomCount == rooms.Size then return end

    local current = level:GetCurrentRoomDesc()
    local currentIndex = level:GetCurrentRoomIndex()
    local room = game:GetRoom()
    if not current.Data or currentIndex < 0 then return end
    if not duringLoad and room:GetFrameCount() < 1 then return end
    local _, dimension = findMapRoom(level, current)
    if dimension == nil then return end

    converting = true
    pending = false
    roomCount = rooms.Size
    local targets = findTargets(level, rooms, current)
    local needsLateRoom = #targets == 0 and starSet.isUnlocked()
        and latePlanetarium.needsRoom(game, level, rooms, dimension)
    -- On a floor transition, the engine loads the debug descriptor but blocks
    -- starting a room transition while the stage animation is in progress.
    local cancelWarp = (#targets > 0 or needsLateRoom) and prepareLayouts(level)
    local changed = false
    for _, target in ipairs(targets) do
        local original = target.Data
        local layout = layouts[original.Shape]
        if layout and (layout.Doors & original.Doors) == original.Doors then
            target.Data = layout
            changed = true
        end
    end

    local square = layouts[RoomShape.ROOMSHAPE_1x1]
    if needsLateRoom and square and latePlanetarium.addRoom(level, rooms, square, room) then
        roomCount = level:GetRooms().Size
        changed = true
    end
    if changed then
        refreshDoors(level, room, current.Data.Type, dimension)
        level:UpdateVisibility()
    end
    if cancelWarp then
        -- Needed when loading outside the game's stage animation (e.g. Continue).
        level.LeaveDoor = DoorSlot.NO_DOOR_SLOT
        game:StartRoomTransition(currentIndex, Direction.NO_DIRECTION, RoomTransitionAnim.FADE, nil, dimension)
    end
    converting = false
end

local function onPostUpdate()
    if not active or converting then return end
    if starSet.onUpdate() then pending = true end
    convertRooms(false)
end

local function requestRefresh()
    if not converting then pending = true end
end

local function onNewLevel()
    requestRefresh()
    convertRooms(true)
end

local function onGameStarted(_, isContinued)
    starSet.onGameStarted(isContinued)
    active = true
    requestRefresh()
    convertRooms(true)
end

local function onGameExit(_, shouldSave)
    starSet.onGameExit(shouldSave)
    active = false
    pending = false
    roomCount = nil
    layouts = {}
    converting = false
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onGameStarted)
mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onNewLevel)
mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, requestRefresh)
mod:AddCallback(ModCallbacks.MC_POST_UPDATE, onPostUpdate)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onGameExit)
mod:AddPriorityCallback(ModCallbacks.MC_POST_GET_COLLECTIBLE, CallbackPriority.EARLY, starSet.onGetCollectible)
mod:AddPriorityCallback(ModCallbacks.MC_EVALUATE_CACHE, CallbackPriority.LATE, starSet.onEvaluateCache)
