-- Run from the repository root with Lua 5.3+ (or lupa's Lua 5.3 runtime).
-- These mocks check descriptor conversion and transitions. Native room assets and
-- doors require an in-game check.
local checks = 0
local function equal(actual, expected, message)
    checks = checks + 1
    assert(actual == expected, message .. ": expected " .. tostring(expected)
        .. ", got " .. tostring(actual))
end

local STARTED, NEW_LEVEL, NEW_ROOM, EXIT, UPDATE, GET_COLLECTIBLE, EVALUATE_CACHE = 15, 18, 19, 17, 1, 63, 8
local NORMAL, SHOP, TREASURE, PLANETARIUM = 1, 2, 4, 24
local SQUARE, HORIZONTAL, VERTICAL = 1, 2, 3
local NO_DIRECTION, NO_DOOR, FADE, DEBUG_ROOM = -1, -1, 1, -3
local PICKUP, PEDESTAL, KNIFE_PIECE = 5, 100, 626

local function layout(roomType, shape, doors, name, subtype)
    return { Type = roomType, Shape = shape, Doors = doors, Name = name or "Room",
        Subtype = subtype or 0, SpawnCount = 0 }
end

local function doorTo(index)
    return {
        TargetRoomIndex = index, TargetRoomType = TREASURE, locked = true,
        SetRoomTypes = function(self, current, target)
            self.CurrentRoomType, self.TargetRoomType = current, target
        end,
    }
end

local function harness(useRoomConfig)
    local h = {
        callbacks = {}, commands = {}, transitions = {}, configLookups = {}, visibilityUpdates = 0,
        currentIndex = 80, currentDimension = 0, players = 1, rooms = {}, doors = {},
        dimensions = { [0] = {}, [1] = {}, [2] = {} },
    }
    local templates = {
        ["goto s.planetarium.0"] = layout(PLANETARIUM, SQUARE, 15, "Planetarium"),
        ["goto s.planetarium.4"] = layout(PLANETARIUM, HORIZONTAL, 5, "Narrow Planetarium"),
        ["goto s.planetarium.3"] = layout(PLANETARIUM, VERTICAL, 10, "Tall Planetarium"),
        ["goto s.planetarium.59100"] = layout(PLANETARIUM, SQUARE, 15, "Greed Planetarium"),
        ["goto s.planetarium.59101"] = layout(PLANETARIUM, HORIZONTAL, 5, "Greed Narrow Planetarium"),
        ["goto s.planetarium.59102"] = layout(PLANETARIUM, VERTICAL, 10, "Greed Tall Planetarium"),
    }
    for command, data in pairs(templates) do data.Variant = tonumber(command:match("%d+$")) end
    h.templates = templates
    function h.add(gridIndex, dimension, data, visited, allowedDoors)
        local descriptor = {
            Data = data, GridIndex = gridIndex, SafeGridIndex = gridIndex, ListIndex = #h.rooms,
            VisitedCount = visited or 0, AllowedDoors = allowedDoors or data.Doors,
            SpawnSeed = (#h.rooms + 1) * 997, DecorationSeed = (#h.rooms + 1) * 37, Dimension = dimension,
        }
        h.rooms[#h.rooms + 1] = setmetatable({}, {
            __index = descriptor,
            __newindex = function() error("GetRooms() entries are read-only") end,
        })
        h.dimensions[dimension][gridIndex] = descriptor
        return descriptor
    end

    local debugRoom, invalid = { SafeGridIndex = DEBUG_ROOM, GridIndex = DEBUG_ROOM }, {}
    local level = {
        LeaveDoor = 0,
        GetRooms = function()
            return { Size = #h.rooms, Get = function(_, index) return h.rooms[index + 1] end }
        end,
        GetCurrentRoomIndex = function() return h.currentIndex end,
        GetStartingRoomIndex = function() return 80 end,
        GetStage = function() return h.stage or 1 end,
        GetStageType = function() return h.stageType or 0 end,
        GetDimension = function() return h.currentDimension end,
        GetCurrentRoomDesc = function()
            if h.currentIndex == DEBUG_ROOM then return debugRoom end
            return h.dimensions[h.currentDimension][h.currentIndex] or invalid
        end,
        GetRoomByIdx = function(_, index, dimension)
            if index == DEBUG_ROOM then return debugRoom end
            if dimension == -1 or dimension == nil then dimension = h.currentDimension end
            return (h.dimensions[dimension] and h.dimensions[dimension][index]) or invalid
        end,
        UpdateVisibility = function() h.visibilityUpdates = h.visibilityUpdates + 1 end,
    }
    h.level = level

    local mod = {}
    function mod:AddCallback(callback, fn)
        assert(h.callbacks[callback] == nil, "callback registered twice")
        h.callbacks[callback] = fn
    end
    function mod:AddPriorityCallback(callback, _, fn)
        self:AddCallback(callback, fn)
    end
    function h.run(callback, ...)
        return assert(h.callbacks[callback], "missing callback " .. callback)(mod, ...)
    end
    local env = setmetatable({
        include = function(path)
            if path == "scripts/late-planetarium" then
                return {
                    needsRoom = function(_, _, _, dimension)
                        return dimension == 0 and h.lateStage and not h.lateRoom
                    end,
                    addRoom = function(_, _, data)
                        h.lateRoom = h.add(81, 0, data)
                        return h.lateRoom
                    end,
                }
            elseif path == "scripts/planetarium-set" then
                return function()
                    return {
                        onGameStarted = function() end, onGameExit = function() end,
                        onUpdate = function()
                            if h.unlockNextUpdate then
                                h.unlockNextUpdate, h.setUnlocked = false, true
                                return true
                            end
                        end,
                        isUnlocked = function() return h.setUnlocked == true end,
                        onGetCollectible = function() return h.poolFallback end,
                        onEvaluateCache = function(_, player, flag) h.cacheCheck = { player, flag } end,
                    }
                end
            end
            error("unexpected script " .. path)
        end,
        RoomType = { ROOM_DEFAULT = NORMAL, ROOM_SHOP = SHOP, ROOM_TREASURE = TREASURE, ROOM_PLANETARIUM = PLANETARIUM },
        RoomShape = { ROOMSHAPE_1x1 = SQUARE, ROOMSHAPE_IH = HORIZONTAL, ROOMSHAPE_IV = VERTICAL },
        Direction = { NO_DIRECTION = NO_DIRECTION },
        DoorSlot = { NO_DOOR_SLOT = NO_DOOR, NUM_DOOR_SLOTS = 8 },
        RoomTransitionAnim = { FADE = FADE }, GridRooms = { ROOM_DEBUG_IDX = DEBUG_ROOM },
        EntityType = { ENTITY_PICKUP = PICKUP }, PickupVariant = { PICKUP_COLLECTIBLE = PEDESTAL },
        CollectibleType = { COLLECTIBLE_KNIFE_PIECE_1 = KNIFE_PIECE, COLLECTIBLE_KNIFE_PIECE_2 = 627 },
        ItemConfig = { TAG_QUEST = 1 << 15 },
        LevelStage = { STAGE1_1 = 1, STAGE1_2 = 2 },
        StageType = { STAGETYPE_REPENTANCE = 4, STAGETYPE_REPENTANCE_B = 5 },
        ModCallbacks = {
            MC_POST_GAME_STARTED = STARTED, MC_POST_NEW_LEVEL = NEW_LEVEL,
            MC_POST_NEW_ROOM = NEW_ROOM, MC_PRE_GAME_EXIT = EXIT, MC_POST_UPDATE = UPDATE,
            MC_POST_GET_COLLECTIBLE = GET_COLLECTIBLE,
            MC_EVALUATE_CACHE = EVALUATE_CACHE,
        },
        StbType = useRoomConfig and { SPECIAL_ROOMS = 0 } or nil,
        RoomConfig = useRoomConfig and { GetRoomByStageTypeAndVariant = function(stage, roomType, variant)
            assert(stage == 0 and roomType == PLANETARIUM)
            h.configLookups[#h.configLookups + 1] = variant
            return templates["goto s.planetarium." .. variant]
        end } or nil,
        CallbackPriority = { EARLY = -100, LATE = 100 },
        RegisterMod = function(name, api)
            assert(type(name) == "string" and name ~= "", "mod must have a display name")
            equal(api, 1, "mod API")
            return mod
        end,
        GetPtrHash = function(object) return object.ListIndex or object end,
        Game = function()
            return {
                GetLevel = function() return level end,
                GetNumPlayers = function() return h.players end,
                GetRoom = function()
                    return {
                        GetType = function() return level:GetCurrentRoomDesc().Data.Type end,
                        GetFrameCount = function() return h.roomFrame or 1 end,
                        GetDoor = function(_, slot) return h.doors[slot] end,
                    }
                end,
                IsGreedMode = function() return h.greed == true end,
                StartRoomTransition = function(_, index, direction, animation, _, dimension)
                    if h.stageCinematic then return end
                    h.transitions[#h.transitions + 1] = { index, direction, animation, dimension }
                    h.currentIndex = index
                    if dimension and dimension >= 0 then h.currentDimension = dimension end
                    h.pendingDebugWarp = false
                end,
            }
        end,
        Isaac = {
            DebugString = function(message) h.lastWarning = message end,
            GetItemConfig = function()
                return { GetCollectible = function(_, id)
                    return { HasTags = function() return id == KNIFE_PIECE end }
                end }
            end,
            ExecuteCommand = function(command)
                assert(#h.commands < 12, "the room return callback cannot initiate endless warps")
                h.commands[#h.commands + 1] = command
                debugRoom.Data = templates[command]
                if debugRoom.Data then
                    h.pendingDebugWarp = not h.stageCinematic
                    if h.nestedRoomCallback then h.run(NEW_ROOM) end
                end
            end,
        },
    }, { __index = _G })
    assert(loadfile("mods/just-win2/content/main.lua", "t", env))()
    return h
end

local xl = harness()
xl.nestedRoomCallback = true
xl.roomFrame = 0
xl.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local treasureA = xl.add(81, 0, layout(TREASURE, SQUARE, 15), 0, 1)
local treasureB = xl.add(82, 0, layout(TREASURE, SQUARE, 15), 0, 4)
local natural = xl.add(83, 0, layout(PLANETARIUM, SQUARE, 15, "Native"))
local shop = xl.add(84, 0, layout(SHOP, SQUARE, 15))
local visited = xl.add(85, 0, layout(TREASURE, SQUARE, 15), 1)
local mirrorTreasure = xl.add(81, 1, layout(TREASURE, SQUARE, 15), 0, 8)
local deathExhibit = xl.add(81, 2, layout(TREASURE, SQUARE, 15))
xl.doors[0] = doorTo(81)
xl.run(STARTED, false)
xl.run(NEW_LEVEL)
equal(#xl.commands, 3, "templates are ready before the first gameplay update")
xl.roomFrame = 1
xl.run(UPDATE)
equal(treasureA.Data.Type, PLANETARIUM, "the first XL treasure room gets the native planetarium type")
equal(treasureB.Data.Type, PLANETARIUM, "the second XL treasure room gets the native planetarium type")
equal(mirrorTreasure.Data.Type, PLANETARIUM, "a non-quest mirror-room descriptor is reached through its dimension")
equal(treasureA.AllowedDoors, 1, "replacement preserves actual entrance slots")
equal(treasureA.SpawnSeed, 1994, "replacement preserves the descriptor seed")
equal(visited.Data.Type, TREASURE, "visited treasure rooms retain their existing contents")
equal(natural.Data.Name, "Native", "an existing native planetarium is untouched")
equal(shop.Data.Type, SHOP, "a shop is untouched")
equal(deathExhibit.Data.Type, TREASURE, "the Death Certificate dimension is untouched even at the same grid index")
equal(xl.doors[0].CurrentRoomType, NORMAL, "door refresh keeps the current room type")
equal(xl.doors[0].TargetRoomType, PLANETARIUM, "door refresh updates the converted neighboring room type")
equal(xl.doors[0].locked, true, "door refresh preserves its lock")
equal(#xl.commands, 3, "all three templates are loaded in one batch")
equal(xl.commands[1], "goto s.planetarium.0", "the normal template comes from the native room database")
equal(#xl.transitions, 1, "template acquisition returns to the original room once")
equal(xl.transitions[1][1], 80, "template acquisition returns to the original grid index")
equal(xl.transitions[1][2], NO_DIRECTION, "the return does not enter through an unrelated door")
equal(xl.transitions[1][3], FADE, "the one startup transition uses the established native cancellation")
equal(xl.transitions[1][4], 0, "the return preserves the original dimension")
equal(xl.pendingDebugWarp, false, "the pending console warp is canceled")
equal(xl.level.LeaveDoor, NO_DOOR, "return does not carry a stale exit door")
equal(xl.visibilityUpdates > 0, true, "conversion refreshes the map")
xl.run(NEW_ROOM)
xl.run(UPDATE)
equal(#xl.commands, 3, "the return room callback does not fetch the same template again")
local addedLater = xl.add(90, 0, layout(TREASURE, VERTICAL, 10), 0, 2)
xl.roomFrame = 0
xl.run(NEW_LEVEL)
equal(addedLater.Data.Type, PLANETARIUM, "a later floor converts in the load callback before the room updates")
equal(#xl.commands, 3, "later floors do not request more templates")
equal(#xl.transitions, 1, "later floors do not schedule extra transitions")
xl.run(EXIT, true)
local nextRun = xl.add(91, 0, layout(TREASURE, SQUARE, 15), 0, 2)
xl.run(STARTED, false)
xl.run(UPDATE)
equal(nextRun.Data.Type, PLANETARIUM, "starting a run also converts the available treasure rooms")
equal(#xl.commands, 6, "exiting clears the native template cache")

local continuedPlanetarium = harness()
continuedPlanetarium.currentIndex, continuedPlanetarium.roomFrame = 83, 0
local visitedPlanetarium = continuedPlanetarium.add(83, 0, layout(PLANETARIUM, SQUARE, 15), 1)
continuedPlanetarium.run(NEW_LEVEL)
equal(#continuedPlanetarium.commands, 0, "a pre-start floor callback never preloads prematurely")
continuedPlanetarium.run(STARTED, true)
equal(#continuedPlanetarium.commands, 0, "no unvisited target means no template warp while continuing")
equal(visitedPlanetarium.VisitedCount, 1, "continued initialization preserves the visited room descriptor")
continuedPlanetarium.currentIndex = 80
continuedPlanetarium.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local nextFloorTreasure = continuedPlanetarium.add(81, 0, layout(TREASURE, HORIZONTAL, 5))
continuedPlanetarium.stageCinematic = true
continuedPlanetarium.run(NEW_LEVEL)
equal(nextFloorTreasure.Data.Type, PLANETARIUM, "the floor after the continued planetarium converts immediately")
equal(#continuedPlanetarium.commands, 3, "the stage animation can load layouts for the first time")
equal(continuedPlanetarium.pendingDebugWarp, false, "the native stage animation blocks the debug warp")
equal(#continuedPlanetarium.transitions, 0, "loading the templates during the stage animation needs no extra fade")

local alt = harness()
alt.stage, alt.stageType = 2, 4
local current = alt.add(80, 0, layout(TREASURE, SQUARE, 15))
local normalAltTreasure = alt.add(81, 0, layout(TREASURE, SQUARE, 15))
local mirrorKnife = alt.add(81, 1, layout(TREASURE, SQUARE, 15, "Knife Piece Room", 1))
local questLayout = layout(TREASURE, SQUARE, 15, "Unnamed quest room")
questLayout.SpawnCount = 1
questLayout.Spawns = { Get = function()
    return { EntryCount = 1, Entries = { Get = function()
        return { Type = PICKUP, Variant = PEDESTAL, Subtype = KNIFE_PIECE }
    end } }
end }
local scriptedQuest = alt.add(82, 1, questLayout)
alt.run(STARTED, true)
alt.run(UPDATE)
equal(current.Data.Type, TREASURE, "continuing in an already active item room does not reinitialize the current reward")
equal(normalAltTreasure.Data.Type, PLANETARIUM, "an unopened ordinary alt-path treasure room converts")
equal(mirrorKnife.Data.Type, TREASURE, "the mirror Knife Piece room is protected")
equal(scriptedQuest.Data.Type, TREASURE, "a quest pedestal in an otherwise unrecognized layout is also protected")

local mirror = harness()
mirror.currentDimension = 1
mirror.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
mirror.add(80, 1, layout(NORMAL, SQUARE, 15), 1)
local ordinaryShop = mirror.add(81, 0, layout(SHOP, SQUARE, 15))
local mirrorTarget = mirror.add(81, 1, layout(TREASURE, SQUARE, 15))
mirror.doors[0] = doorTo(81)
mirror.run(STARTED, true)
mirror.run(UPDATE)
equal(mirrorTarget.Data.Type, PLANETARIUM, "the opened map can gain a planetarium in the active mirror dimension")
equal(ordinaryShop.Data.Type, SHOP, "the normal room at the same index stays a shop")
equal(mirror.doors[0].TargetRoomType, PLANETARIUM, "door refresh looks up its target in the original mirror dimension")
equal(mirror.transitions[1][1], 80, "the mirror template load returns to the original grid index")
equal(mirror.transitions[1][4], 1, "the mirror template load explicitly returns to dimension one")
equal(mirror.currentDimension, 1, "the debug warp does not move the player out of Mirror World")

local narrow = harness()
narrow.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local horizontal = narrow.add(81, 0, layout(TREASURE, HORIZONTAL, 5), 0, 4)
local vertical = narrow.add(82, 0, layout(TREASURE, VERTICAL, 10), 0, 2)
local incompatible = narrow.add(83, 0, layout(TREASURE, HORIZONTAL, 15), 0, 8)
narrow.run(STARTED, false)
narrow.run(NEW_LEVEL)
narrow.run(UPDATE)
equal(horizontal.Data.Type, PLANETARIUM, "a horizontal treasure room receives a matching native shape")
equal(horizontal.Data.Shape, HORIZONTAL, "horizontal room keeps its footprint")
equal(vertical.Data.Type, PLANETARIUM, "a vertical treasure room receives a matching native shape")
equal(vertical.Data.Shape, VERTICAL, "vertical room keeps its footprint")
equal(incompatible.Data.Type, TREASURE, "a template without the needed entrance is not installed")
equal(#narrow.commands, 3, "the first scan preloads all shapes even when only two are required")
equal(#narrow.transitions, 1, "multi-shape template acquisition returns only once")

local invalid = harness()
invalid.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local unopened = invalid.add(81, 0, layout(TREASURE, SQUARE, 15))
local unknownShape = invalid.add(82, 0, layout(TREASURE, 4, 15))
invalid.templates["goto s.planetarium.0"].Variant = 999
invalid.run(STARTED, false)
invalid.run(UPDATE)
equal(unopened.Data.Type, TREASURE, "an unexpected debug template is never installed")
equal(unknownShape.Data.Type, TREASURE, "an unsupported footprint is kept intact")
equal(invalid.lastWarning ~= nil, true, "template validation failure is reported to the log")
equal(invalid.transitions[1][1], 80, "the failed template load still returns to the original room")
invalid.run(NEW_ROOM)
invalid.run(UPDATE)
equal(#invalid.commands, 3, "an unavailable template does not cause repeated debug warps")

local greed = harness()
greed.greed = true
greed.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local gold = greed.add(81, 0, layout(TREASURE, SQUARE, 15, "Gold Treasure", 0))
local silver = greed.add(82, 0, layout(TREASURE, SQUARE, 15, "Silver Treasure", 1))
local greedShop = greed.add(83, 0, layout(SHOP, SQUARE, 15))
greed.run(STARTED, false)
greed.run(UPDATE)
equal(gold.Data.Type, PLANETARIUM, "the gold Greed Treasure Room converts")
equal(silver.Data.Type, PLANETARIUM, "the silver Greed Treasure Room also converts")
equal(greedShop.Data.Type, SHOP, "the Greed shop is untouched")
equal(greed.commands[1], "goto s.planetarium.59100", "Greed loads its packaged native-room template")
equal(#greed.commands, 3, "all Greed shapes are preloaded without fetching normal mode rooms")

local direct = harness(true)
direct.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
local directTreasure = direct.add(81, 0, layout(TREASURE, HORIZONTAL, 5))
direct.run(STARTED, false)
equal(#direct.configLookups, 3, "a direct template API is used when available")
equal(directTreasure.Data.Type, PLANETARIUM, "the direct lookup preserves native room conversion")
equal(#direct.commands, 0, "direct lookup does not schedule debug gotos")
equal(#direct.transitions, 0, "direct lookup needs no startup fade")

local late = harness()
late.setUnlocked, late.lateStage, late.stageCinematic, late.roomFrame = true, true, true, 0
late.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
late.run(STARTED, true)
equal(late.lateRoom.Data.Type, PLANETARIUM, "a continued eligible floor gets a planetarium while loading")
equal(#late.transitions, 0, "the stage cinematic blocks the late room's template warp")
late.run(NEW_LEVEL)
equal(#late.rooms, 2, "the level callback does not duplicate an existing late room")
late.poolFallback = 598
equal(late.run(GET_COLLECTIBLE, 25, 26, true, 377), 598, "the native pool callback delegates to the set module")
local cachePlayer = {}
late.run(EVALUATE_CACHE, cachePlayer, 1)
equal(late.cacheCheck[1], cachePlayer, "the native cache callback delegates the player")
equal(late.cacheCheck[2], 1, "the native cache callback delegates the flag")

local unlockLate = harness(true)
unlockLate.lateStage = true
unlockLate.add(80, 0, layout(NORMAL, SQUARE, 15), 1)
unlockLate.run(STARTED, false)
equal(unlockLate.lateRoom, nil, "an eligible floor has no additional room before the set is unlocked")
unlockLate.unlockNextUpdate = true
unlockLate.run(UPDATE)
equal(unlockLate.lateRoom.Data.Type, PLANETARIUM, "unlocking on the current late floor also runs room placement")

print("Just Win 2: " .. checks .. " checks passed")
