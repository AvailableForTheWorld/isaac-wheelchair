-- Run from the repository root with Lua 5.3+.
local checks = 0
local function equal(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, label .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local heart, coin, key, bomb, chest, pill, card, trinket = 10, 20, 30, 40, 60, 70, 300, 350
local lost, taintedLost, keeper, taintedKeeper, bethany, taintedBethany, taintedBlueBaby = 10, 31, 14, 33, 18, 36, 25
local holyCard, firstStone, availableStone, lastStone = 51, 81, 91, 97

local vector = {}
vector.__index = vector
local function vec(x, y) return setmetatable({ X = x, Y = y }, vector) end
function vector.__add(a, b) return vec(a.X + b.X, a.Y + b.Y) end
function vector.__sub(a, b) return vec(a.X - b.X, a.Y - b.Y) end
function vector.__mul(a, n) return vec(a.X * n, a.Y * n) end
function vector:LengthSquared() return self.X ^ 2 + self.Y ^ 2 end

local function rng(floats, choice)
    local call = 0
    return {
        RandomFloat = function()
            call = call + 1
            return floats[call] or 0.9
        end,
        RandomInt = function(_, n) return (choice or 0) % n end,
        Next = function() return 11 end,
    }
end

local function player(settings)
    local p = { Luck = -5, kind = 0, red = 6, maxRed = 6, soul = 6, coins = 16, bombs = 6, keys = 6 }
    for name, value in pairs(settings or {}) do p[name] = value end
    for method, keyName in pairs({
        GetPlayerType = "kind", GetHearts = "red", GetEffectiveMaxHearts = "maxRed", GetSoulHearts = "soul",
        GetNumKeys = "keys", GetNumBombs = "bombs", GetNumCoins = "coins", GetPoopMana = "poops",
    }) do
        p[method] = function(self) return self[keyName] or 0 end
    end
    function p:CanPickRedHearts() return true end
    function p:CanPickSoulHearts() return true end
    function p:CanPickGoldenHearts() return true end
    function p:GetHeartLimit() return 24 end
    function p:HasGoldenKey() return self.goldenKey or false end
    function p:HasGoldenBomb() return self.goldenBomb or false end
    function p:GetMaxPoopMana() return 9 end
    function p:GetMaxTrinkets() return 1 end
    function p:GetTrinket() return self.trinket or 0 end
    function p:GetMaxPocketItems() return 1 end
    function p:GetCard() return self.card or 0 end
    function p:GetPill() return 0 end
    function p:GetSoulCharge() return self.soulCharge or 4 end
    function p:GetBloodCharge() return self.bloodCharge or 4 end
    function p:GetActiveItem(slot) return (slot == 0 and self.active) or 0 end
    function p:GetActiveCharge() return self.charge or 0 end
    function p:NeedsCharge() return true end
    return p
end

local spawned, existing, noStones, snapToPedestal = {}, {}, false, false
local center = vec(0, 0)
local env = setmetatable({
    PickupVariant = {
        PICKUP_HEART = heart, PICKUP_COIN = coin, PICKUP_KEY = key, PICKUP_BOMB = bomb,
        PICKUP_POOP = 42, PICKUP_LOCKEDCHEST = chest, PICKUP_PILL = pill,
        PICKUP_LIL_BATTERY = 90, PICKUP_TAROTCARD = card, PICKUP_TRINKET = trinket,
    },
    HeartSubType = { HEART_FULL = 1, HEART_HALF = 2, HEART_SOUL = 3, HEART_GOLDEN = 7, HEART_HALF_SOUL = 8 },
    CoinSubType = { COIN_PENNY = 1, COIN_NICKEL = 2, COIN_GOLDEN = 7 },
    KeySubType = { KEY_NORMAL = 1, KEY_GOLDEN = 2 },
    BombSubType = { BOMB_NORMAL = 1, BOMB_GOLDEN = 4 },
    BatterySubType = { BATTERY_NORMAL = 1 },
    PoopPickupSubType = { POOP_SMALL = 0 },
    ChestSubType = { CHEST_CLOSED = 1 },
    PillColor = { PILL_GOLD = 14 },
    Card = { CARD_HOLY = holyCard, CARD_SOUL_ISAAC = firstStone, CARD_SOUL_JACOB = lastStone },
    TrinketType = { TRINKET_GOLDEN_FLAG = 0x8000 },
    EntityType = { ENTITY_PICKUP = 5 },
    GridCollisionClass = { COLLISION_NONE = 0 },
    ItemConfig = { CHARGE_TIMED = 1 },
    PlayerType = {
        PLAYER_THELOST = lost, PLAYER_THELOST_B = taintedLost, PLAYER_JACOB2_B = 39,
        PLAYER_KEEPER = keeper, PLAYER_KEEPER_B = taintedKeeper, PLAYER_BETHANY = bethany,
        PLAYER_BETHANY_B = taintedBethany, PLAYER_BLUEBABY_B = taintedBlueBaby,
    },
    ActiveSlot = { SLOT_PRIMARY = 0, SLOT_POCKET = 2, SLOT_POCKET2 = 3 },
    Vector = {
        Zero = center,
        FromAngle = function(angle) return vec(math.cos(math.rad(angle)), math.sin(math.rad(angle))) end,
    },
    Isaac = {
        GetItemConfig = function() return {
            GetCard = function(_, id) return { IsAvailable = function() return not noStones and id == availableStone end } end,
            GetCollectible = function() return { MaxCharges = 6, ChargeType = 0 } end,
        } end,
        FindByType = function(_, variant, subtype)
            local result = {}
            for _, entity in ipairs(existing) do
                if (variant == -1 or entity.Variant == variant) and (not subtype or entity.SubType == subtype) then
                    result[#result + 1] = entity
                end
            end
            return result
        end,
        Spawn = function(_, variant, subtype, position)
            spawned[#spawned + 1] = { Variant = variant, SubType = subtype, Position = position }
        end,
    },
}, { __index = _G })

local game = {
    GetRoom = function() return {
        GetCenterPos = function() return center end,
        IsPositionInRoom = function(_, position) return math.abs(position.Y) <= 401 end,
        GetGridCollisionAtPos = function() return 0 end,
        FindFreePickupSpawnPosition = function(_, target) return snapToPedestal and center or target end,
    } end,
    GetItemPool = function() return {
        GetCard = function(_, seed, playing, rune, onlyRune)
            assert(seed == 11 and playing ~= rune and rune == onlyRune)
            return rune and 34 or 11
        end,
        GetTrinket = function() return 26 end,
        GetPill = function() return 5 end,
    } end,
}

local supplies = assert(loadfile("mods/just-win2/content/scripts/supplies.lua", "t", env))()
local function spawn(settings, rolls, choice)
    spawned = {}
    local count = supplies.spawn(game, player(settings), rng(rolls or {}, choice))
    equal(#spawned, count, "reported and actual pickup counts agree")
    return spawned
end

equal(supplies.rewardCount(-100, rng({0, 0, 0})), 2, "minimum drops")
equal(supplies.rewardCount(100, rng({0.99, 0.99, 0.99})), 5, "maximum drops")
equal(supplies.rewardCount(0, rng({0.1, 0.7, 0.2})), 4, "independent bonus rolls")
equal(supplies.goldChance(0), 0.08, "base gold chance")
equal(supplies.goldChance(5) > supplies.goldChance(0), true, "luck improves gold chance")
equal(supplies.goldChance(100), 0.5, "gold chance cap")

local rich = spawn({}, {}, 5)
equal(rich[1].Variant, heart, "rich full-red player gets health first")
equal(rich[1].SubType, 3, "health is a soul heart")
equal(rich[2].SubType, availableStone, "premium bonus can use an unlocked Soul Stone")
noStones = true
equal(spawn({}, {}, 5)[2].SubType, 34, "unavailable Soul Stones use native rune pool")
noStones = false

local healing = spawn({ red = 5 })
equal(healing[1].SubType, 2, "missing half a red heart is healed precisely")
equal(healing[2].SubType, 3, "planned red health is followed by soul health")

local threshold = spawn({ coins = 15, keys = 5, bombs = 5, Luck = 11 })
for index, variant in ipairs({ coin, key, bomb, heart }) do
    equal(threshold[index].Variant, variant, "resource threshold advances using projected pickups")
end
equal(threshold[5].Variant, card, "fifth pickup is drawn from the premium choices")

local scarce = spawn({ keys = 0, bombs = 0, Luck = 0 }, {0.9, 0.9, 0.9, 0.01, 0.01})
equal(scarce[1].Variant, key, "urgent key")
equal(scarce[1].SubType, 2, "genuine golden key")
equal(scarce[2].Variant, bomb, "golden key satisfies the later key checks")
equal(scarce[2].SubType, 4, "genuine golden bomb")

local golden = spawn({ soul = 18, Luck = 0 }, {0.9, 0.9, 0.9, 0.01})
equal(golden[1].Variant, trinket, "gold bonus uses a native trinket")
equal(golden[1].SubType, 0x8000 | 26, "native golden trinket flag")

local shield = spawn({ kind = taintedLost, red = 0, maxRed = 0, soul = 0 })
equal(shield[1].Variant, card, "Tainted Lost uses a card in place of health")
equal(shield[1].SubType, holyCard, "Tainted Lost receives Holy Card")
local carried = spawn({ kind = taintedLost, red = 0, maxRed = 0, soul = 0, card = holyCard })
equal(carried[1].SubType == holyCard, false, "carried Holy Card satisfies the targeted reward")
existing = { { Variant = card, SubType = holyCard, Position = center } }
local nearby = spawn({ kind = taintedLost, red = 0, maxRed = 0, soul = 0 })
equal(nearby[1].SubType == holyCard, false, "ground Holy Card satisfies the targeted reward")
existing = {}
local lostRich = spawn({ kind = lost, red = 0, maxRed = 0, soul = 0, Luck = 12 })
for _, drop in ipairs(lostRich) do equal(drop.Variant ~= heart, true, "ordinary Lost skips all hearts") end

local keeperDrops = spawn({ kind = keeper, red = 2, maxRed = 6, soul = 0 })
for _, drop in ipairs(keeperDrops) do equal(drop.Variant, coin, "each missing coin heart is replaced by a coin") end
equal(spawn({ kind = taintedBlueBaby, poops = 0 })[1].Variant, 42, "Tainted Blue Baby receives poop ammo")
equal(spawn({ kind = bethany, soulCharge = 0 }, {}, 15)[1].SubType, 3, "Bethany receives usable soul charge")
equal(spawn({ kind = taintedBethany, red = 0, maxRed = 0, soul = 24, bloodCharge = 0 }, {}, 15)[1].SubType,
    1, "Tainted Bethany receives usable blood charge")

existing = { { Variant = 100, SubType = 588, Position = center } }
snapToPedestal = true
local spread = spawn({ Luck = 12 }, {})
for index, drop in ipairs(spread) do
    equal(drop.Position:LengthSquared() >= 26 ^ 2, true, "reward avoids the existing pedestal")
    for other = 1, index - 1 do
        equal((drop.Position - spread[other].Position):LengthSquared() >= 26 ^ 2, true,
            "five pickups have separate spawn positions")
    end
end

print("Just Win 2 supplies: " .. checks .. " checks passed")
