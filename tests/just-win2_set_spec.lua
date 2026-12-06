-- Run from the repository root with Lua 5.3+ or lupa's Lua 5.3 runtime.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local DEFAULT, PLANETARIUM = 1, 24
local SOL, LUNA, MERCURIUS, PLUTO = 588, 589, 590, 598

local function clone(value)
    if type(value) ~= "table" then return value end
    local copied = {}
    for key, entry in pairs(value) do copied[key] = clone(entry) end
    return copied
end

local function newPlayer(items)
    return {
        items = items or {},
        GetCollectibleNum = function(self, id, trueItemsOnly)
            assert(trueItemsOnly, "only genuine item acquisitions should count")
            return self.items[id] or 0
        end,
    }
end

local function harness(players, storage, startSeed)
    local h = { players = players, storage = storage or {}, drops = {}, notices = {}, sounds = {} }
    local room = {
        GetType = function() return h.room.type end,
        GetFrameCount = function() return h.room.frame end,
        IsFirstVisit = function() return h.room.visits == 1 end,
    }
    local level = {
        GetCurrentRoomDesc = function() return h.room.desc end,
        GetCurrentRoomIndex = function() return h.room.index end,
    }
    local game = {
        GetRoom = function() return room end,
        GetLevel = function() return level end,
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
        CollectibleType = { COLLECTIBLE_SOL = SOL, COLLECTIBLE_PLUTO = PLUTO },
        RoomType = { ROOM_PLANETARIUM = PLANETARIUM },
        Options = { Language = "zh" },
        SoundEffect = { SOUND_POWERUP1 = 128 },
        SFXManager = function()
            return { Play = function(_, sound) table.insert(h.sounds, sound) end }
        end,
        Isaac = {
            GetPlayer = function(index) return assert(h.players[index + 1]) end,
            FindByType = function() error("the planetarium set should not access the native pedestals") end,
            Spawn = function() error("only the supplies module should spawn set rewards") end,
        },
        RNG = function()
            return { SetSeed = function(self, seed, shift) self.seed, self.shift = seed, shift end }
        end,
        include = function(name)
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

holder.items[MERCURIUS] = 1
run.hideHud = true
run.update()
equal(#run.drops, 0, "the planetarium where the set completes is not paid retroactively")
equal(#run.notices, 0, "the banner waits until the HUD is visible")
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
equal(migratedSave.acquired, nil, "saving drops obsolete choice state")
equal(migratedSave.offered, nil, "saving drops obsolete offer state")

local newRun = harness({ newPlayer() }, run.storage, 3142)
newRun.enter(107, PLANETARIUM)
newRun.start(true)
newRun.update()
equal(#newRun.drops, 0, "a save for a different seed cannot activate the set")

print("Just Win 2 planetarium set: " .. checks .. " checks passed")
