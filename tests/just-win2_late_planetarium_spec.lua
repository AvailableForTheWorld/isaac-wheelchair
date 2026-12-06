-- Run from the repository root with Lua 5.3+.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local normal, shop, planetarium = 1, 2, 24
local square, large, hollowTopLeft = 1, 8, 9
local womb, wombTwo, blueWomb, corpse = 7, 8, 9, 4
local chapterFive, chapterSix = 10, 11
local sheol, cathedral = 0, 1
local left, up, right, down, leftOne, rightOne = 0, 1, 2, 3, 4, 6
local red, preserved = 1 << 10, 1 << 8

local environment = setmetatable({
    RoomType = { ROOM_DEFAULT = normal, ROOM_PLANETARIUM = planetarium },
    RoomShape = {
        ROOMSHAPE_1x1 = square, ROOMSHAPE_1x2 = 4, ROOMSHAPE_IIV = 5,
        ROOMSHAPE_2x1 = 6, ROOMSHAPE_IIH = 7, ROOMSHAPE_2x2 = large,
        ROOMSHAPE_LTL = hollowTopLeft, ROOMSHAPE_LTR = 10, ROOMSHAPE_LBL = 11, ROOMSHAPE_LBR = 12,
    },
    LevelStage = { STAGE4_1 = womb, STAGE4_2 = wombTwo, STAGE5 = chapterFive, STAGE6 = chapterSix },
    StageType = { STAGETYPE_ORIGINAL = sheol, STAGETYPE_WOTL = cathedral, STAGETYPE_AFTERBIRTH = 2, STAGETYPE_REPENTANCE = corpse },
    DoorSlot = { LEFT0 = left, UP0 = up, RIGHT0 = right, DOWN0 = down, NUM_DOOR_SLOTS = 8 },
    RoomDescriptor = { FLAG_RED_ROOM = red, DISPLAY_ALL = 5 },
    LevelStateFlag = { STATE_FULL_MAP_EFFECT = 10, STATE_COMPASS_EFFECT = 7 },
    Isaac = { DebugString = function() end },
}, { __index = _G })
local late = assert(loadfile("mods/just-win2/content/scripts/late-planetarium.lua", "t", environment))()
local planetLayout = { Type = planetarium, Shape = square, Doors = 15 }

local function harness()
    local h = {
        stage = womb, stageType = 0, from = 84, current = 84, rooms = { Size = 0 },
        grids = { [0] = {}, [1] = {}, [2] = {} }, expected = {}, attempts = {}, doors = {},
    }
    function h.rooms:Get(index)
        return self[index + 1]
    end
    function h.insert(index, dimension, roomType, shape, doorMask, visited, cells)
        local descriptor = {
            Data = { Type = roomType, Shape = shape, Doors = doorMask },
            SafeGridIndex = index, ListIndex = h.rooms.Size,
            Flags = 0, DisplayFlags = 0, VisitedCount = visited or 0,
        }
        h.rooms.Size = h.rooms.Size + 1
        h.rooms[h.rooms.Size] = descriptor
        for _, cell in ipairs(cells or { index }) do h.grids[dimension][cell] = descriptor end
        return descriptor
    end
    local offsets = { [left] = -1, [up] = -13, [right] = 1, [down] = 13 }
    h.level = {
        GetStage = function() return h.stage end,
        GetStageType = function() return h.stageType end,
        GetStartingRoomIndex = function() return h.from end,
        GetCurrentRoomDesc = function() return h.grids[0][h.current] end,
        GetRoomByIdx = function(_, index, dimension)
            assert(dimension == 0 and index >= 0 and index <= 168, "only query in-grid room indexes in the main dimension")
            return h.grids[dimension][index] or {}
        end,
        GetStateFlag = function() return h.mapped or false end,
        MakeRedRoomDoor = function(_, index, slot)
            h.attempts[#h.attempts + 1] = { index, slot }
            local override = h.expected[index] and h.expected[index][slot]
            if override == false then return false end
            local target = override or index + assert(offsets[slot], "missing test target for secondary door")
            assert(not h.grids[0][target], "native room placement must never target an existing descriptor")
            local descriptor = h.insert(target, 0, normal, square, 15)
            descriptor.Flags = red | preserved
            if index == h.current then
                h.doors[slot] = { TargetRoomIndex = target, TargetRoomType = normal,
                    SetRoomTypes = function(self, from, to) self.CurrentRoomType, self.TargetRoomType = from, to end }
            end
            return true
        end,
    }
    h.game = { IsGreedMode = function() return h.greed or false end }
    h.room = { GetDoor = function(_, slot) return h.doors[slot] end }

    function h.needs(dimension)
        return late.needsRoom(h.game, h.level, h.rooms, dimension or 0)
    end
    function h.add(layout)
        return late.addRoom(h.level, h.rooms, layout or planetLayout, h.room)
    end
    return h
end

local starting = harness()
starting.insert(82, 0, normal, square, 15)
starting.insert(84, 0, normal, square, 15, 1)
starting.insert(85, 0, shop, square, 15)
starting.insert(84, 1, planetarium, square, 15)
equal(starting.needs(), true, "Womb is eligible while a mirror planetarium is ignored")
equal(starting.needs(1), false, "the secondary dimension cannot receive a new planetarium")
equal(starting.needs(2), false, "the Death Certificate dimension cannot receive a new planetarium")
local added = starting.add()
equal(starting.attempts[1][1], 84, "the starting room is preferred over list order")
equal(added.SafeGridIndex, 71, "the occupied right and shared left cells are skipped")
equal(added.Data, planetLayout, "native planetarium layout replaces randomly generated red room data")
equal(added.Flags, preserved, "remove the red-room flag while preserving other state")
equal(added.DisplayFlags, 5, "a room attached to a visited parent has a visible icon")
equal(starting.doors[up].TargetRoomType, planetarium, "the active door immediately displays its planetarium type")
equal(starting.doors[up].CurrentRoomType, normal, "the active door retains its source room type")
equal(starting.needs(), false, "rechecking the same floor detects the existing room")
equal(starting.add(), nil, "calling placement again never adds a second planetarium")
equal(#starting.attempts, 1, "already having a planetarium does not call the engine")

local floor = harness()
for _, kind in ipairs({ 0, 1, 2, corpse }) do
    floor.stageType, floor.stage = kind, womb
    equal(floor.needs(), true, "chapter four first floor variant is eligible")
    floor.stage = wombTwo
    equal(floor.needs(), true, "chapter four second floor variant is eligible")
end
floor.stage = blueWomb
equal(floor.needs(), false, "Blue Womb is a separate chapter")
floor.stage = womb
floor.greed = true
equal(floor.needs(), false, "Greed stages use a different stage table")
floor.greed, floor.stageType = false, 5
equal(floor.needs(), false, "unknown chapter four route is excluded")

for _, route in ipairs({ { sheol, "Sheol" }, { cathedral, "Cathedral" } }) do
    local branch = harness()
    branch.stage, branch.stageType = chapterFive, route[1]
    branch.insert(84, 0, normal, square, 15, 1)
    equal(branch.needs(), true, route[2] .. " is eligible for a planetarium")
    local generated = branch.add()
    equal(generated.Data, planetLayout, route[2] .. " receives the native planetarium layout")
    equal(branch.attempts[1][1], 84, route[2] .. " attaches the planetarium to the starting room")
    equal(branch.needs(), false, route[2] .. " recognizes the placed planetarium")
    equal(branch.add(), nil, route[2] .. " cannot receive a duplicate planetarium")
    equal(#branch.attempts, 1, route[2] .. " generates exactly one room")

    local nextChapter = harness()
    nextChapter.stage, nextChapter.stageType = chapterSix, route[1]
    equal(nextChapter.needs(), false, route[2] .. "'s chapter six route is excluded")
end
floor.stage, floor.stageType = chapterFive, corpse
equal(floor.needs(), false, "unsupported chapter five route is excluded")

local edge = harness()
edge.from, edge.current = 13, 13
edge.insert(13, 0, normal, square, 1 << left)
edge.insert(26, 0, shop, square, 15)
edge.insert(31, 0, normal, square, 1 << right)
edge.insert(32, 1, shop, square, 15)
edge.insert(32, 2, shop, square, 15)
equal(edge.add().SafeGridIndex, 32, "the helper avoids joining across a row boundary and uses a valid fallback")
equal(#edge.attempts, 1, "the engine is never asked about a wrapped edge or special-room host")
equal(edge.attempts[1][1], 31, "the fallback attaches to an ordinary room")

local failedDoor = harness()
failedDoor.insert(84, 0, normal, square, 15)
failedDoor.expected[84] = { [left] = false }
failedDoor.mapped = true
local retry = failedDoor.add()
equal(retry.SafeGridIndex, 71, "a rejected door lets the helper try another safe slot")
equal(#failedDoor.attempts, 2, "only two native calls are needed")
equal(retry.DisplayFlags, 5, "full map or compass shows the new room attached to an unvisited host")

local largeHost = harness()
largeHost.insert(84, 0, normal, large, 1 << rightOne, 1, { 84, 85, 97, 98 })
largeHost.expected[84] = { [rightOne] = 99 }
equal(largeHost.add().SafeGridIndex, 99, "a secondary door uses the correct neighboring quadrant of a 2x2 room")
equal(largeHost.attempts[1][2], rightOne, "the native call receives the original secondary slot")

local lRoom = harness()
lRoom.from, lRoom.current = 85, 85
lRoom.insert(85, 0, normal, hollowTopLeft, 1 << leftOne, 1, { 85, 97, 98 })
lRoom.expected[85] = { [leftOne] = 96 }
equal(lRoom.add().SafeGridIndex, 96, "the top-left gap uses the safe anchor offset for a bottom-side door")

local noRoom = harness()
noRoom.insert(84, 0, normal, square, 1 << left)
noRoom.insert(82, 0, shop, square, 15)
equal(noRoom.add(), nil, "a candidate touching two existing rooms is never used")
equal(noRoom.add({ Type = planetarium, Shape = square, Doors = 1 << up }), nil,
    "a planetarium template without the reciprocal door is not used")
equal(#noRoom.attempts, 0, "no engine mutation when there are no safe positions")

print("Just Win 2 late planetariums: " .. checks .. " checks passed")
