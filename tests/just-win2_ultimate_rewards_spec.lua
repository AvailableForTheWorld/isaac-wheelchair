-- Run from the repository root with Lua 5.3+.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local itemPoolType = { POOL_TREASURE = 0, POOL_DEVIL = 3, POOL_ANGEL = 4, POOL_SECRET = 5, POOL_ULTRA_SECRET = 24 }
local pools = { 0, 3, 4, 5, 24 }
local entityPickup, collectible, breakfast = 5, 100, 25
local vector = {}
vector.__index = vector
local function vec(x, y) return setmetatable({ X = x, Y = y }, vector) end
function vector.__add(a, b) return vec(a.X + b.X, a.Y + b.Y) end
function vector.__sub(a, b) return vec(a.X - b.X, a.Y - b.Y) end
function vector.__mul(a, n) return vec(a.X * n, a.Y * n) end
function vector:LengthSquared() return self.X ^ 2 + self.Y ^ 2 end

local function newRng(seed)
    local rng = {}
    function rng:Next()
        seed = (1103515245 * seed + 12345) & 0x7fffffff
        return seed
    end
    function rng:RandomInt(maximum) return self:Next() % maximum end
    return rng
end

local function pickup(id, position, group)
    local p = { SubType = id, Variant = collectible, Position = position, OptionsPickupIndex = group or 0 }
    function p:ToPickup() return self end
    function p:Remove() self.removed = true end
    function p:Morph(entityType, variant, subtype, keepPrice, keepSeed, ignoreModifiers)
        assert(entityType == entityPickup and variant == collectible and not keepPrice and keepSeed and ignoreModifiers)
        self.Variant, self.SubType, self.morphed = variant, subtype, true
    end
    return p
end

local function harness()
    local h = { drawn = {}, spawned = {}, existing = {}, native = {}, tiles = {}, blocked = {} }
    local env = setmetatable({
        ItemPoolType = itemPoolType,
        CollectibleType = { COLLECTIBLE_BREAKFAST = breakfast },
        EntityType = { ENTITY_PICKUP = entityPickup },
        PickupVariant = { PICKUP_COLLECTIBLE = collectible },
        GridCollisionClass = { COLLISION_NONE = 0 },
        Vector = {
            Zero = vec(0, 0),
            FromAngle = function(angle) return vec(math.cos(math.rad(angle)), math.sin(math.rad(angle))) end,
        },
        Isaac = {
            GetItemConfig = function()
                return {
                    GetCollectible = function(_, id)
                        if not h.qualities[id] then return end
                        return { Quality = h.qualities[id], IsAvailable = function() return not h.locked or not h.locked[id] end }
                    end,
                }
            end,
            FindByType = function(kind, variant)
                assert(kind == entityPickup and variant == -1)
                return h.existing
            end,
            GetPlayer = function(index) assert(index == 0) return { Position = vec(160, 0) } end,
            Spawn = function(kind, variant, subtype, position)
                assert(kind == entityPickup and variant == collectible)
                local index = #h.spawned + 1
                local p = pickup(h.substitute and breakfast or subtype, position)
                h.spawned[index] = p
                if index == h.failSpawn then p.ToPickup = function() return nil end end
                return p
            end,
        },
    }, { __index = _G })
    local function loadModule(name)
        return assert(loadfile("mods/just-win2/content/" .. name .. ".lua", "t", env))()
    end
    env.include = loadModule
    h.poolItems = loadModule("scripts/ultimate-pools")
    h.qualities = { [breakfast] = 1 }
    for _, ids in pairs(h.poolItems) do
        for _, id in ipairs(ids) do h.qualities[id] = 4 end
    end

    local room = {
        GetGridSize = function() return #h.tiles end,
        GetGridPosition = function(_, index) return h.tiles[index + 1] end,
        IsPositionInRoom = function(_, position)
            return math.abs(position.Y) < 0.001 and position.X >= 0 and position.X <= (h.maxX or 320)
        end,
        GetGridCollisionAtPos = function(_, position) return h.blocked[position.X] and 3 or 0 end,
        GetCenterPos = function() return vec(160, 0) end,
    }
    h.game = {
        GetRoom = function() return room end,
        GetNumPlayers = function() return 1 end,
        GetItemPool = function()
            return {
                GetCollectible = function(_, pool, decrease, seed, default)
                    assert(decrease == false and seed > 0 and default == breakfast, "hold all native pool weights unchanged")
                    table.insert(h.drawn, pool)
                    return h.native[pool] or default
                end,
            }
        end,
    }
    h.rewards = loadModule("scripts/ultimate-rewards")
    return h
end

local function checkDraw(h, ids)
    equal(#ids, 5, "exactly five rewards")
    local used = {}
    for index, id in ipairs(ids) do
        local member = false
        for _, expected in ipairs(h.poolItems[pools[index]]) do
            if expected == id then member = true break end
        end
        equal(member, true, "reward belongs to the corresponding source pool")
        equal(h.qualities[id], 4, "reward has native quality four")
        equal(used[id], nil, "reward IDs are distinct")
        used[id] = true
    end
end

local normal = harness()
normal.native = { [0] = 4, [3] = 360, [4] = 331, [5] = 689, [24] = 678 }
local ids = normal.rewards.draw(normal.game, newRng(33))
checkDraw(normal, ids)
for index, id in ipairs(ids) do equal(id, normal.native[pools[index]], "eligible live draw is preferred") end
equal(#normal.drawn, 5, "no extra probes after each valid live draw")

local exhausted = harness()
exhausted.native[0] = 689 -- Native or other mods can return a Q4 from the wrong pool.
local exhaustedIds = exhausted.rewards.draw(exhausted.game, newRng(127))
checkDraw(exhausted, exhaustedIds)
equal(exhaustedIds[1] ~= 689, true, "unrelated live Q4 does not replace the pool source")
local probes = {}
for _, pool in ipairs(exhausted.drawn) do probes[pool] = (probes[pool] or 0) + 1 end
equal(probes[0], 24, "unrelated native results have a bounded retry count")
for index = 2, #pools do
    equal(probes[pools[index]], 1, "a native exhaustion sentinel ends probing immediately")
end

local locked = harness()
locked.locked = {}
for id in pairs(locked.qualities) do locked.locked[id] = true end
locked.locked[114], locked.locked[182], locked.locked[689] = nil, nil, nil
local lockedIds = locked.rewards.draw(locked.game, newRng(293))
checkDraw(locked, lockedIds)
equal(lockedIds[4], 689, "an available reward survives fallback from a depleted pool")

local oneRow = harness()
for x = 0, 320, 40 do table.insert(oneRow.tiles, vec(x, 0)) end
oneRow.existing = { pickup(2, vec(80, 0), 1), pickup(3, vec(280, 0), 2) }
oneRow.blocked[240], oneRow.substitute = true, true
equal(oneRow.rewards.spawn(oneRow.game, ids, vec(160, 0)), true, "all five fit in the safe part of a narrow room")
equal(#oneRow.spawned, 5, "five native collectible entities are created")
for index, option in ipairs(oneRow.spawned) do
    equal(option.SubType, ids[index], "initial native subtype substitution still yields the intended reward")
    equal(option.morphed, true, "a substituted reward is corrected before the option group is committed")
    equal(option.OptionsPickupIndex, 3, "all five share one unused native option group")
    equal(option.Price, 0, "all five are free")
    equal(option.Position.Y, 0, "option stays in the narrow room")
    equal(option.Position.X ~= 80 and option.Position.X ~= 280 and option.Position.X ~= 160 and option.Position.X ~= 240,
        true, "option avoids pickups, the player, and blocked tiles")
    for previous = 1, index - 1 do
        equal((option.Position - oneRow.spawned[previous].Position):LengthSquared() >= 40 ^ 2, true,
            "options use different cells")
    end
end
equal(oneRow.existing[1].OptionsPickupIndex, 1, "keep the first unrelated option group")
equal(oneRow.existing[2].OptionsPickupIndex, 2, "keep the second unrelated option group")

local offsets = harness()
offsets.tiles = { vec(0, 0), vec(320, 0) }
equal(offsets.rewards.spawn(offsets.game, ids), true, "explicit offsets fill in when the native grid returns too few tiles")
equal(#offsets.spawned, 5, "the offset fallback still makes a complete group")
for index, option in ipairs(offsets.spawned) do
    for previous = 1, index - 1 do
        equal((option.Position - offsets.spawned[previous].Position):LengthSquared() >= 32 ^ 2, true,
            "offset positions do not overlap grid or other offset positions")
    end
end

local insufficient = harness()
for x = 0, 120, 40 do table.insert(insufficient.tiles, vec(x, 0)) end
insufficient.maxX = 120
equal(insufficient.rewards.spawn(insufficient.game, ids), false, "do not partially spawn when the layout cannot fit five")
equal(#insufficient.spawned, 0, "placement failure leaves the room unchanged")

local interrupted = harness()
for x = 0, 320, 40 do table.insert(interrupted.tiles, vec(x, 0)) end
interrupted.existing = { pickup(3, vec(280, 0), 1) }
interrupted.failSpawn = 3
equal(interrupted.rewards.spawn(interrupted.game, ids), false, "a failed native spawn aborts the reward")
equal(#interrupted.spawned, 3, "stop once native placement fails")
for _, option in ipairs(interrupted.spawned) do equal(option.removed, true, "roll back each attempted native pickup") end
equal(interrupted.existing[1].removed, nil, "rollback leaves an unrelated native pedestal in place")

print("Just Win 2 ultimate rewards: " .. checks .. " checks passed")
