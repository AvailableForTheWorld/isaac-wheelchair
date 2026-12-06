-- Run from the repository root with Lua 5.3+ or lupa's Lua 5.3 runtime.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local SOL, PLUTO = 588, 598
local DEFAULT, PLANETARIUM = 1, 24
local SPEED, FIRE_DELAY, DAMAGE, LUCK = 1 << 4, 1 << 1, 1, 1 << 10

local function clone(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, entry in pairs(value) do copy[key] = clone(entry) end
    return copy
end

local function newPlayer(controllerIndex)
    return {
        ControllerIndex = controllerIndex,
        InitSeed = 8801 + controllerIndex,
        MoveSpeed = 1.2, MaxFireDelay = 9, Damage = 5, Luck = 3,
        items = {}, cacheFlags = 0, evaluations = 0,
        GetCollectibleNum = function(self, id, trueItemsOnly)
            assert(trueItemsOnly, "only genuine pickups should count")
            return self.items[id] or 0
        end,
        HasCollectible = function(self, id) return (self.items[id] or 0) > 0 end,
        AddCacheFlags = function(self, flags) self.cacheFlags = self.cacheFlags | flags end,
    }
end

local function harness(storage, startSeed, jitter)
    local h = {
        storage = storage or {}, jitter = jitter or {}, jitterSeeds = {},
        players = { newPlayer(0), newPlayer(2) },
        draws = {}, spawns = {}, paid = {}, notices = {}, sounds = {},
    }
    local room = {
        GetType = function() return h.room.type end,
        GetFrameCount = function() return h.room.frame end,
        IsFirstVisit = function() return h.room.firstVisit ~= false end,
        GetCenterPos = function() return h.room.center end,
    }
    local level = {
        GetCurrentRoomDesc = function() return h.room.desc end,
        GetCurrentRoomIndex = function() return h.room.index end,
    }
    local game = {
        GetRoom = function() return room end,
        GetLevel = function() return level end,
        GetNumPlayers = function() return #h.players end,
        GetSeeds = function() return { GetStartSeed = function() return startSeed or 10101 end } end,
        GetHUD = function()
            return {
                IsVisible = function() return not h.hideHud end,
                ShowItemText = function(_, title, subtitle, curse, stack)
                    h.notices[#h.notices + 1] = { title = title, subtitle = subtitle, stack = stack }
                end,
            }
        end,
    }
    local mod = {
        HasData = function() return h.storage.data ~= nil end,
        LoadData = function() return h.storage.data end,
        SaveData = function(_, raw) h.storage.data = raw end,
    }
    local env = setmetatable({
        CollectibleType = { COLLECTIBLE_SOL = SOL, COLLECTIBLE_PLUTO = PLUTO },
        ItemPoolType = { POOL_PLANETARIUM = 26 },
        RoomType = { ROOM_DEFAULT = DEFAULT, ROOM_PLANETARIUM = PLANETARIUM },
        CacheFlag = { CACHE_SPEED = SPEED, CACHE_FIREDELAY = FIRE_DELAY, CACHE_DAMAGE = DAMAGE, CACHE_LUCK = LUCK },
        Options = { Language = "zh" },
        SoundEffect = { SOUND_POWERUP1 = 128 },
        SFXManager = function()
            return { Play = function(_, sound) h.sounds[#h.sounds + 1] = sound end }
        end,
        Isaac = { GetPlayer = function(index) return h.players[(index or 0) + 1] end },
        GetPtrHash = function(entity) return entity.InitSeed end,
        RNG = function()
            return {
                SetSeed = function(self, seed, shift) self.seed, self.shift = seed, shift end,
                RandomInt = function(self, count) return self.seed % count end,
                RandomFloat = function(self)
                    h.jitterSeeds[#h.jitterSeeds + 1] = self.seed
                    return h.jitter[#h.jitterSeeds] or 0.5
                end,
            }
        end,
        require = function(name)
            assert(name == "json")
            return {
                encode = function(value)
                    h.storage.values = h.storage.values or {}
                    h.storage.values[#h.storage.values + 1] = clone(value)
                    return tostring(#h.storage.values)
                end,
                decode = function(raw) return clone(assert(h.storage.values[tonumber(raw)])) end,
            }
        end,
        include = function(name)
            if name == "scripts/supplies" then
                return { spawn = function(_, player) h.paid[#h.paid + 1] = player end }
            end
            if name == "scripts/ultimate-rewards" then
                return {
                    draw = function(currentGame, rng)
                        assert(currentGame == game)
                        h.draws[#h.draws + 1] = rng.seed
                        return { 2, 3, 4, 5, 6 }
                    end,
                    spawn = function(currentGame, ids, center)
                        assert(currentGame == game and #ids == 5)
                        h.spawns[#h.spawns + 1] = { ids = clone(ids), center = center, room = h.room.index }
                        return not h.blockPlacement
                    end,
                }
            end
            error("unexpected module " .. name)
        end,
    }, { __index = _G })

    local initialize = assert(loadfile("mods/just-win2/content/scripts/planetarium-set.lua", "t", env))()
    local callbacks = initialize(mod, game)
    h.start, h.update, h.exit = callbacks.onGameStarted, callbacks.onUpdate, callbacks.onGameExit

    function h.evaluate(player, flag)
        callbacks.onEvaluateCache(mod, player, flag)
    end

    for _, player in ipairs(h.players) do
        player.EvaluateItems = function(self)
            local flags = self.cacheFlags
            self.cacheFlags = 0
            self.evaluations = self.evaluations + 1
            for _, flag in ipairs({ SPEED, FIRE_DELAY, DAMAGE, LUCK }) do
                if flags & flag ~= 0 then h.evaluate(self, flag) end
            end
        end
    end

    function h.enter(index, seed, roomType)
        h.room = { index = index, type = roomType, frame = 1, center = { X = 320, Y = 280 },
            desc = { SpawnSeed = seed, ListIndex = index, SafeGridIndex = index } }
    end

    return h
end

local function complete(h, holder)
    for id = SOL, PLUTO do holder.items[id] = 1 end
    h.update()
    h.update()
end

local function saved(h)
    return h.storage.values[tonumber(h.storage.data)]
end

local history = harness()
local holder = history.players[2]
local teammate = history.players[1]
holder.MoveSpeed, holder.MaxFireDelay = 1.9, 6
history.enter(82, 1000, DEFAULT)
history.start(false)
for id = SOL, SOL + 2 do holder.items[id] = 1 end
history.update()
equal(#history.notices, 1, "the ordinary three-item transformation is announced")
equal(#history.spawns, 0, "three items cannot trigger ultimate rewards")
history.enter(84, 1001, PLANETARIUM)
history.update()
equal(#history.paid, 1, "three different planets still produce normal planetarium supplies")
equal(history.paid[1], holder, "the original set holder still receives the supplies")

holder.items = {}
for id = SOL + 3, PLUTO - 1 do
    holder.items[id] = 1
    history.update()
    holder.items[id] = nil
end
holder.items[SOL] = 4
history.update()
equal(#history.draws, 0, "ten distinct planets and a duplicate cannot unlock the ultimate reward")
equal(holder.evaluations, 0, "partial collection never reevaluates a bonus")

holder.items[SOL] = nil
holder.items[PLUTO] = 1
history.update()
history.update()
equal(#history.draws, 1, "eleven historical planets draw the final rewards once")
equal(#history.spawns, 1, "five choices are delivered in one transaction")
equal(history.spawns[1].center, history.room.center, "the reward is placed in the current room")
equal(history.spawns[1].room, 84, "the player need not leave the completion room for the reward")
equal(#history.spawns[1].ids, 5, "the offer contains five options")
equal(holder.Damage, 8, "normalized damage can be weakest even with a higher displayed number")
equal(holder.evaluations, 1, "the stat is applied immediately once")
equal(teammate.Damage, 5, "the unrelated co-op player has no ultimate stat change")
history.evaluate(teammate, DAMAGE)
history.evaluate(holder, LUCK)
equal(teammate.Damage, 5, "cache recalculation cannot spread the bonus to a teammate")
equal(holder.Luck, 3, "the damage bonus does not change a different cache flag")
holder.Damage = 10
history.evaluate(holder, DAMAGE)
equal(holder.Damage, 16, "later item cache evaluations retain the multiplier")
equal(#history.notices, 2, "the ultimate notification is delivered exactly once")
equal(history.notices[2].stack, true, "the ultimate banner queues behind the pickup text")
equal(#history.paid, 1, "the ultimate award does not repeat ordinary supplies")
equal(saved(history).ultimate.delivered, true, "the save marks the successfully placed reward")

history.exit(true)
local continued = harness(history.storage)
continued.players[2].MoveSpeed = 0.2
continued.enter(84, 1001, PLANETARIUM)
continued.start(true)
continued.update()
equal(continued.players[2].Damage, 8, "the persisted buff is restored after Continue and inventory loss")
equal(continued.players[2].MoveSpeed, 0.2, "Continue does not switch a saved buff to a newly weaker stat")
equal(#continued.notices, 0, "the persisted notification is not repeated after Continue")
equal(#continued.draws, 0, "Continue does not roll a new reward")
equal(#continued.spawns, 0, "a placed reward is not duplicated on Continue")

for _, branch in ipairs({
    { "MoveSpeed", 0.85, 2, 2.2, SPEED },
    { "MaxFireDelay", 19, 5, 3.25, FIRE_DELAY },
    { "Luck", -2, 30, 41, LUCK },
}) do
    local run = harness()
    local stat, low, target, higher, flag = table.unpack(branch)
    local player = run.players[1]
    player[stat] = low
    run.enter(80, 1100, DEFAULT)
    run.start(false)
    complete(run, player)
    equal(player[stat], target, "weakest normalized " .. stat .. " reaches the requested value")
    player[stat] = higher
    run.evaluate(player, flag)
    equal(player[stat], higher, "the buff preserves an already superior " .. stat .. " value")
    equal(#run.spawns, 1, "any stat bonus yields the same one-time reward")
end

for _, tie in ipairs({ { { 0, 0.5, 0.5, 0.99 }, 1 }, { { 0.99, 0.5, 0.5, 0 }, 4 } }) do
    local run = harness(nil, 10101, tie[1])
    local player = run.players[1]
    player.MoveSpeed, player.Luck = 1, 0
    run.enter(80, 1101, DEFAULT)
    run.start(false)
    complete(run, player)
    equal(saved(run).ultimate.buff, tie[2], "native-style jitter can resolve an exact speed/luck tie either way")
    equal(run.jitterSeeds[1], (10101 ~ 0x62a5) & 0x7fffffff, "tie jitter uses a dedicated run-seeded RNG")
end

local capped = harness()
local cappedPlayer = capped.players[1]
cappedPlayer.MoveSpeed, cappedPlayer.MaxFireDelay, cappedPlayer.Luck, cappedPlayer.Damage = 2, 5, 30, 20
capped.enter(80, 1102, DEFAULT)
capped.start(false)
complete(capped, cappedPlayer)
equal(saved(capped).ultimate.buff, 3, "capped candidates cannot win if their bonus would change nothing")
equal(cappedPlayer.Damage, 32, "damage remains an effective bonus when the other three are capped")

local pending = harness()
pending.players[1].Luck = -2
pending.enter(83, 1200, PLANETARIUM)
pending.start(false)
pending.blockPlacement = true
complete(pending, pending.players[1])
equal(#pending.draws, 1, "failed placement retains its original reward choice")
equal(#pending.spawns, 1, "a blocked placement is attempted once on this entry")
equal(saved(pending).ultimate.delivered, false, "failed placement is saved as pending")
equal(pending.players[1].Luck, 30, "the buff does not wait for a free reward position")
pending.exit(true)

local retry = harness(pending.storage)
retry.enter(-3, 1201, DEFAULT)
retry.start(true)
retry.update()
equal(#retry.spawns, 0, "pending picks never spawn in a debug room")
retry.enter(84, 1202, DEFAULT)
retry.room.frame = 0
retry.update()
equal(#retry.spawns, 0, "pending picks wait until the new room is initialized")
retry.room.frame = 1
retry.update()
retry.update()
equal(#retry.spawns, 1, "a safe room delivers the pending picks once")
equal(#retry.draws, 0, "recovery reuses the saved five IDs")
equal(retry.spawns[1].ids[5], pending.spawns[1].ids[5], "recovery preserves the original reward choices")
equal(retry.players[1].Luck, 30, "pending reward recovery recognizes the original buff")

local priorHistory = {}
for id = SOL, PLUTO do priorHistory[tostring(id)] = true end
local legacy = harness({ data = "1", values = { {
    seed = 10101, unlocked = true, playerIndex = 0, notified = true,
    visited = {}, acquired = priorHistory,
} } })
legacy.players[1].MaxFireDelay = 19
legacy.enter(87, 1220, DEFAULT)
legacy.start(true)
legacy.update()
equal(legacy.players[1].MaxFireDelay, 5, "a complete old collection unlocks its new buff immediately")
equal(#legacy.spawns, 1, "a complete pre-update collection receives the one-time reward")

local otherSeed = harness(history.storage, 10401)
otherSeed.enter(88, 1250, DEFAULT)
otherSeed.start(true)
otherSeed.update()
equal(otherSeed.players[2].Damage, 5, "another run seed cannot inherit an ultimate buff")
equal(#otherSeed.spawns, 0, "another run seed cannot inherit unclaimed choices")

print("Just Win 2 ultimate: " .. checks .. " checks passed")
