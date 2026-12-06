-- Run from the repository root with Lua 5.3+ or lupa's Lua 5.3 runtime.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local DEFAULT, PLANETARIUM = 1, 24
local TREASURE_POOL, GREED_TREASURE_POOL, PLANETARIUM_POOL = 0, 16, 26
local BREAKFAST, BIBLE, CHAOS, MAGIC_SKIN, KNIFE_PIECE = 25, 33, 402, 642, 626
local SOL, LUNA, MERCURIUS, PLUTO = 588, 589, 590, 598
local QUEST_TAG = 1 << 15

local function clone(value)
    if type(value) ~= "table" then return value end
    local copied = {}
    for key, entry in pairs(value) do copied[key] = clone(entry) end
    return copied
end

local function newPlayer(items)
    return {
        items = items or {},
        MoveSpeed = 1, MaxFireDelay = 10, Damage = 3.5, Luck = 0,
        GetCollectibleNum = function(self, id, trueItemsOnly)
            assert(trueItemsOnly, "only genuine item acquisitions should count")
            return self.items[id] or 0
        end,
        HasCollectible = function(self, id) return (self.items[id] or 0) > 0 end,
        AddCacheFlags = function() end,
        EvaluateItems = function() end,
    }
end

local function harness(players, storage, startSeed)
    local h = { players = players, storage = storage or {}, drops = {}, notices = {}, sounds = {} }
    local room = {
        GetType = function() return h.room.type end,
        GetFrameCount = function() return h.room.frame end,
        IsFirstVisit = function() return h.room.visits == 1 end,
        GetCenterPos = function() return {} end,
    }
    local level = {
        GetCurrentRoomDesc = function() return h.room.desc end,
        GetCurrentRoomIndex = function() return h.room.index end,
    }
    local game = {
        GetRoom = function() return room end,
        GetLevel = function() return level end,
        GetItemPool = function()
            return { GetLastPool = function() return h.lastPool end }
        end,
        GetNumPlayers = function() return #h.players end,
        GetSeeds = function() return { GetStartSeed = function() return startSeed or 3141 end } end,
        GetHUD = function()
            return {
                IsVisible = function() return not h.hideHud end,
                ShowItemText = function(_, title, subtitle, curse, stack)
                    table.insert(h.notices, { title = title, subtitle = subtitle, curse = curse, stack = stack })
                end,
            }
        end,
    }
    local mod = {
        HasData = function() return h.storage.data ~= nil end,
        LoadData = function() return h.storage.data end,
        SaveData = function(_, raw) h.storage.data = raw end,
    }
    local json = {
        encode = function(value)
            h.storage.values = h.storage.values or {}
            h.storage.values[#h.storage.values + 1] = clone(value)
            return tostring(#h.storage.values)
        end,
        decode = function(raw) return clone(assert(h.storage.values[tonumber(raw)])) end,
    }
    local env = setmetatable({
        CollectibleType = { COLLECTIBLE_NULL = 0, COLLECTIBLE_BREAKFAST = BREAKFAST, COLLECTIBLE_CHAOS = CHAOS,
            COLLECTIBLE_BIBLE = BIBLE, COLLECTIBLE_MAGIC_SKIN = MAGIC_SKIN,
            COLLECTIBLE_SOL = SOL, COLLECTIBLE_PLUTO = PLUTO },
        ItemPoolType = { POOL_TREASURE = TREASURE_POOL, POOL_GREED_TREASURE = GREED_TREASURE_POOL,
            POOL_PLANETARIUM = PLANETARIUM_POOL },
        ItemConfig = { TAG_QUEST = QUEST_TAG },
        CacheFlag = { CACHE_SPEED = 16, CACHE_FIREDELAY = 2, CACHE_DAMAGE = 1, CACHE_LUCK = 1024 },
        RoomType = { ROOM_PLANETARIUM = PLANETARIUM },
        Options = { Language = "zh" },
        SoundEffect = { SOUND_POWERUP1 = 128 },
        SFXManager = function()
            return { Play = function(_, sound) table.insert(h.sounds, sound) end }
        end,
        Isaac = {
            GetPlayer = function(index) return assert(h.players[index + 1]) end,
            GetItemConfig = function()
                return { GetCollectible = function(_, id)
                    return { HasTags = function(_, tag) return id == KNIFE_PIECE and tag == QUEST_TAG end }
                end }
            end,
            FindByType = function() error("the planetarium set should not access the native pedestals") end,
            Spawn = function() error("only the supplies module should spawn set rewards") end,
        },
        RNG = function()
            return {
                SetSeed = function(self, seed, shift) self.seed, self.shift = seed, shift end,
                RandomInt = function(self, count) return self.seed % count end,
                RandomFloat = function() return 0.5 end,
            }
        end,
        include = function(name)
            if name == "scripts/ultimate-rewards" then
                return { draw = function() return { 1, 2, 3, 4, 5 } end, spawn = function() return true end }
            end
            assert(name == "scripts/supplies")
            return { spawn = function(currentGame, player, rng)
                assert(currentGame == game)
                table.insert(h.drops, { player = player, seed = rng.seed, shift = rng.shift })
            end }
        end,
        require = function(name) assert(name == "json"); return json end,
    }, { __index = _G })
    local initialize = assert(loadfile("mods/just-win2/content/scripts/planetarium-set.lua", "t", env))()
    local callbacks = initialize(mod, game)
    h.start, h.update, h.exit = callbacks.onGameStarted, callbacks.onUpdate, callbacks.onGameExit
    h.isUnlocked = callbacks.isUnlocked

    function h.draw(selected, requestedPool, lastPool, decrease, seed)
        h.lastPool = lastPool
        return callbacks.onGetCollectible(nil, selected, requestedPool, decrease, seed)
    end

    function h.enter(seed, roomType, visits)
        h.room = { type = roomType, frame = 1, index = 82, visits = visits or 1,
            desc = { SpawnSeed = seed, ListIndex = 3 } }
        return h.room
    end
    return h
end

local teammate = newPlayer({ [MERCURIUS] = 1 })
local holder = newPlayer({ [SOL] = 2, [LUNA] = 1 })
local run = harness({ teammate, holder })
run.enter(100, PLANETARIUM)
run.start(false)
run.update()
equal(#run.drops, 0, "duplicates and items held by different players do not complete a set")
equal(#run.notices, 0, "the set is not announced before completion")
equal(run.isUnlocked(), false, "the floor generator sees the set as locked")

holder.items[MERCURIUS] = 1
run.hideHud = true
run.update()
equal(#run.drops, 0, "the planetarium where the set completes is not paid retroactively")
equal(#run.notices, 0, "the banner waits until the HUD is visible")
equal(run.isUnlocked(), true, "the floor generator sees activation before the banner displays")
run.hideHud = false
run.enter(101, DEFAULT)
run.update()
equal(#run.drops, 0, "the set only pays in planetariums")
equal(#run.notices, 1, "the first visible HUD shows the unlock")
equal(run.notices[1].title, "星象套", "the title follows the game language")
equal(run.notices[1].subtitle, "星象房补给强化", "the banner describes the active reward")
equal(run.notices[1].stack, true, "the banner queues behind the native item pickup banner")
equal(run.sounds[1], 128, "the transformation plays a native power-up sound")

local paidRoom = run.enter(102, PLANETARIUM)
paidRoom.frame = 0
run.update()
equal(#run.drops, 0, "the set waits for room initialization")
paidRoom.frame = 1
run.update()
run.update()
equal(#run.drops, 1, "the active set pays once in a fresh planetarium")
equal(run.drops[1].player, holder, "the player who completed the set determines supplies")
equal(run.drops[1].seed, (102 ~ 0x4f97) & 0x7fffffff, "the reward RNG uses the native room seed")
equal(run.drops[1].shift, 35, "the RNG receives the native shift index")
equal(#run.notices, 1, "the transformation banner does not repeat")
equal(#run.sounds, 1, "the transformation sound does not repeat")

run.enter(103, DEFAULT)
run.update()
run.room = paidRoom
paidRoom.visits = 2
run.update()
equal(#run.drops, 1, "returning to a paid room does not repeat the reward")
run.exit(true)

local continued = harness({ teammate, newPlayer() }, run.storage)
continued.enter(102, PLANETARIUM)
continued.start(true)
equal(continued.isUnlocked(), true, "a continued floor can see the saved transformation immediately")
continued.update()
equal(#continued.drops, 0, "the paid room is remembered through Continue")
equal(#continued.notices, 0, "the previous unlock announcement is remembered through Continue")
continued.enter(104, PLANETARIUM)
continued.update()
equal(#continued.drops, 1, "a different floor can reuse the same room index and still grant the set reward")
equal(continued.drops[1].player, continued.players[2], "a transformed player keeps the benefit after item loss")
continued.enter(105, PLANETARIUM, 2)
continued.update()
equal(#continued.drops, 1, "a revisited room cannot grant a retroactive set reward")
continued.enter(106, PLANETARIUM).index = -3
continued.update()
equal(#continued.drops, 1, "off-grid debug rooms cannot grant supplies")

local legacy = {
    seed = 3141, unlocked = true, notified = true, playerIndex = 0,
    offered = { ["594"] = true }, acquired = { ["588"] = true, ["589"] = true, ["590"] = true },
    visited = { ["252400424:3"] = true, ["252400425:3"] = "checked" },
}
local migrated = harness({ newPlayer() }, { data = "1", values = { legacy } })
for _, seed in ipairs({ 252400424, 252400425 }) do
    migrated.enter(seed, PLANETARIUM)
    migrated.start(true)
    migrated.update()
    equal(#migrated.drops, 0, "visited flags from either previous version block a duplicate payout")
end
migrated.enter(252400426, PLANETARIUM)
migrated.update()
equal(#migrated.drops, 1, "the old run retains its transformation and pays in the next new room")
local migratedSave = migrated.storage.values[tonumber(migrated.storage.data)]
equal(migratedSave.acquired[tostring(SOL)], true, "a prior version's acquired planet history remains useful")
equal(migratedSave.offered, nil, "saving drops obsolete offer state")

local newRun = harness({ newPlayer() }, run.storage, 3142)
newRun.enter(107, PLANETARIUM)
newRun.start(true)
newRun.update()
equal(#newRun.drops, 0, "a save for a different seed cannot activate the set")

local owner = newPlayer()
for id = SOL, PLUTO - 1 do owner.items[id] = 1 end
local exhaust = harness({ owner })
exhaust.enter(110, PLANETARIUM)
exhaust.start(false)
exhaust.update()

equal(exhaust.draw(SOL, PLANETARIUM_POOL, PLANETARIUM_POOL, true, 23), nil,
    "a native planetarium selection remains unchanged even if already owned")
equal(exhaust.draw(BREAKFAST, PLANETARIUM_POOL, PLANETARIUM_POOL, true, 23), nil,
    "an off-pool result alone does not prove the Planetarium pool is exhausted")
equal(exhaust.draw(1, TREASURE_POOL, TREASURE_POOL, true, 23), nil,
    "independent treasure draws are not affected by the fallback")
equal(exhaust.draw(BREAKFAST, PLANETARIUM_POOL, TREASURE_POOL, false, 23), nil,
    "a non-consuming query or scripted roll retains its original result")
for _, id in ipairs({ BIBLE, MAGIC_SKIN, KNIFE_PIECE }) do
    equal(exhaust.draw(id, PLANETARIUM_POOL, TREASURE_POOL, true, 23), nil,
        "a forced or quest collectible remains intact")
end
owner.items[CHAOS] = 1
equal(exhaust.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23), nil,
    "Chaos changing the native pool does not trigger recovery")
owner.items[CHAOS] = nil

equal(exhaust.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23), PLUTO,
    "a native treasure fallback is replaced by the eligible unacquired planet")
equal(exhaust.draw(BREAKFAST, PLANETARIUM_POOL, GREED_TREASURE_POOL, true, 23), PLUTO,
    "the Greed treasure fallback uses the same unacquired planet roster")
exhaust.exit(true)

local resumed = harness({ newPlayer() }, exhaust.storage)
resumed.enter(111, PLANETARIUM)
resumed.start(true)
equal(resumed.draw(BREAKFAST, PLANETARIUM_POOL, TREASURE_POOL, true, 23), PLUTO,
    "exiting and losing items preserve acquisition history but not untaken offers")
resumed.players[1].items[PLUTO] = 1
resumed.update()
equal(resumed.draw(BREAKFAST, PLANETARIUM_POOL, TREASURE_POOL, true, 23), nil,
    "after all eleven have been acquired the native fallback is left alone")

local seeded = harness({ newPlayer() })
seeded.enter(112, PLANETARIUM)
seeded.start(false)
local first = seeded.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23)
equal(type(first), "number", "pool recovery is available before the transformation")
equal(seeded.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23), first,
    "the same draw seed selects the same fallback if nothing was acquired")
seeded.enter(113, DEFAULT)
equal(seeded.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23), nil,
    "a requested planetarium pool outside a real planetarium room is left alone")
seeded.enter(113, PLANETARIUM).index = -3
equal(seeded.draw(1, PLANETARIUM_POOL, TREASURE_POOL, true, 23), nil,
    "temporary off-grid planetarium descriptors do not participate in recovery")

print("Just Win 2 planetarium set: " .. checks .. " checks passed")
