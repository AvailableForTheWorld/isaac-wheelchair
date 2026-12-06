local square, normal, planetarium = RoomShape.ROOMSHAPE_1x1, RoomType.ROOM_DEFAULT, RoomType.ROOM_PLANETARIUM
local gridWidth = 13
local directions = {
    [DoorSlot.LEFT0] = { -1, 0, DoorSlot.RIGHT0 },
    [DoorSlot.UP0] = { 0, -1, DoorSlot.DOWN0 },
    [DoorSlot.RIGHT0] = { 1, 0, DoorSlot.LEFT0 },
    [DoorSlot.DOWN0] = { 0, 1, DoorSlot.UP0 },
}

-- Width, height, and optional missing quadrant (relative to the top-left tile).
local largeRooms = {
    [RoomShape.ROOMSHAPE_1x2] = { 1, 2 },
    [RoomShape.ROOMSHAPE_IIV] = { 1, 2 },
    [RoomShape.ROOMSHAPE_2x1] = { 2, 1 },
    [RoomShape.ROOMSHAPE_IIH] = { 2, 1 },
    [RoomShape.ROOMSHAPE_2x2] = { 2, 2 },
    [RoomShape.ROOMSHAPE_LTL] = { 2, 2, 0, 0 },
    [RoomShape.ROOMSHAPE_LTR] = { 2, 2, 1, 0 },
    [RoomShape.ROOMSHAPE_LBL] = { 2, 2, 0, 1 },
    [RoomShape.ROOMSHAPE_LBR] = { 2, 2, 1, 1 },
}

local function indexAt(x, y)
    if x >= 0 and x < gridWidth and y >= 0 and y < gridWidth then return y * gridWidth + x end
end

local function mapRoom(level, index)
    if index and index >= 0 and index < gridWidth * gridWidth then
        local descriptor = level:GetRoomByIdx(index, 0)
        if descriptor and descriptor.Data then return descriptor end
    end
end

local function getMapDescriptor(level, descriptor)
    local mapped = descriptor and descriptor.Data and mapRoom(level, descriptor.SafeGridIndex)
    if mapped and mapped.ListIndex == descriptor.ListIndex then return mapped end
end

local function hasPlanetarium(level, rooms)
    for index = 0, rooms.Size - 1 do
        local descriptor = rooms:Get(index)
        if descriptor and descriptor.Data and descriptor.Data.Type == planetarium
            and getMapDescriptor(level, descriptor) then return true end
    end
    return false
end

local function needsRoom(game, level, rooms, dimension)
    if dimension ~= 0 or game:IsGreedMode() then return false end
    local stage = level:GetStage()
    local kind = level:GetStageType()
    if stage == LevelStage.STAGE5 then
        if kind ~= StageType.STAGETYPE_ORIGINAL and kind ~= StageType.STAGETYPE_WOTL then return false end
    elseif stage == LevelStage.STAGE4_1 or stage == LevelStage.STAGE4_2 then
        if kind ~= StageType.STAGETYPE_ORIGINAL and kind ~= StageType.STAGETYPE_WOTL
            and kind ~= StageType.STAGETYPE_AFTERBIRTH and kind ~= StageType.STAGETYPE_REPENTANCE then return false end
    else
        return false
    end
    return not hasPlanetarium(level, rooms)
end

local function doorCells(host, slot, dx, dy)
    local shape = host.Data.Shape
    local size = largeRooms[shape]
    if not size and shape ~= square and shape ~= RoomShape.ROOMSHAPE_IH and shape ~= RoomShape.ROOMSHAPE_IV then return end
    local width, height = 1, 1
    if size then width, height = size[1], size[2] end
    local second = slot // 4
    if (dx ~= 0 and second >= height) or (dy ~= 0 and second >= width) then return end

    local index = host.SafeGridIndex
    local x, y = index % gridWidth, index // gridWidth
    if shape == RoomShape.ROOMSHAPE_LTL then x = x - 1 end
    local row, column
    if dx ~= 0 then
        row, column = second, dx > 0 and width - 1 or 0
    else
        row, column = dy > 0 and height - 1 or 0, second
    end
    if size and column == size[3] and row == size[4] then
        column, row = column - dx, row - dy
    end
    return indexAt(x + column, y + row), indexAt(x + column + dx, y + row + dy)
end

local function isDeadEnd(level, source, target)
    if not source or not target or mapRoom(level, target) then return false end
    local x, y = target % gridWidth, target // gridWidth
    for _, direction in pairs(directions) do
        local neighbor = indexAt(x + direction[1], y + direction[2])
        if neighbor ~= source and mapRoom(level, neighbor) then return false end
    end
    return true
end

local function tryHost(level, host, layout, currentRoom)
    if not host or host.Data.Type ~= normal then return end
    for slot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
        local direction = directions[slot % 4]
        if host.Data.Doors & (1 << slot) ~= 0 and layout.Doors & (1 << direction[3]) ~= 0 then
            local source, target = doorCells(host, slot, direction[1], direction[2])
            local occupied = mapRoom(level, source)
            if occupied and occupied.ListIndex == host.ListIndex and isDeadEnd(level, source, target)
                and level:MakeRedRoomDoor(host.SafeGridIndex, slot) then
                local added = mapRoom(level, target)
                if not added or added.SafeGridIndex ~= target or added.Data.Shape ~= square then
                    Isaac.DebugString("[Just Win 2] The new planetarium did not get a square room descriptor.")
                    return false
                end

                added.Flags = added.Flags & ~RoomDescriptor.FLAG_RED_ROOM
                added.Data = layout
                if host.VisitedCount > 0 or level:GetStateFlag(LevelStateFlag.STATE_FULL_MAP_EFFECT)
                    or level:GetStateFlag(LevelStateFlag.STATE_COMPASS_EFFECT) then
                    added.DisplayFlags = added.DisplayFlags | RoomDescriptor.DISPLAY_ALL
                end
                if currentRoom and level:GetCurrentRoomDesc().ListIndex == host.ListIndex then
                    local door = currentRoom:GetDoor(slot)
                    if door and door.TargetRoomIndex == target then door:SetRoomTypes(normal, planetarium) end
                end
                Isaac.DebugString("[Just Win 2] Added a planetarium at grid index " .. target)
                return added
            end
        end
    end
end

local function addRoom(level, rooms, layout, currentRoom)
    if not layout or layout.Type ~= planetarium or layout.Shape ~= square or hasPlanetarium(level, rooms) then return end

    local startIndex = level:GetStartingRoomIndex()
    local added = tryHost(level, mapRoom(level, startIndex), layout, currentRoom)
    if added ~= nil then return added or nil end

    for index = 0, rooms.Size - 1 do
        local host = getMapDescriptor(level, rooms:Get(index))
        if host and host.SafeGridIndex ~= startIndex then
            added = tryHost(level, host, layout, currentRoom)
            if added ~= nil then return added or nil end
        end
    end
end

return { needsRoom = needsRoom, addRoom = addRoom }
