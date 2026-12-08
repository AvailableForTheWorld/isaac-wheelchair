local env = setmetatable({}, { __index = _ENV })
env.CollectibleType = { COLLECTIBLE_DATAMINER = 481 }
env.ModCallbacks = { MC_USE_ITEM = 1, MC_EVALUATE_CACHE = 2, MC_POST_GAME_STARTED = 3 }
env.UseFlag = { USE_OWNED = 1 << 2, USE_NOANIM = 1 << 4, USE_CARBATTERY = 1 << 5, USE_ALLOWNONMAIN = 1 << 6 }
env.CacheFlag = {
    CACHE_DAMAGE = 1, CACHE_FIREDELAY = 2, CACHE_SHOTSPEED = 4, CACHE_RANGE = 8,
    CACHE_SPEED = 16, CACHE_LUCK = 32,
}

local Callbacks, Cache, Flags = env.ModCallbacks, env.CacheFlag, env.UseFlag
local goldenItem, vanillaItem = 1411, env.CollectibleType.COLLECTIBLE_DATAMINER
local names = { ["金稿子"] = goldenItem }
local recipes = {}
local recipeNames = {
    "棱镜", "脉冲", "回声", "疾行", "透镜", "偏移", "缓存", "溢出", "光谱", "时钟", "密钥", "分流",
}
for i, name in ipairs(recipeNames) do
    local id = goldenItem + i
    names["错误数据·" .. name] = id
    recipes[id] = true
end

local config = {}
for id in pairs(recipes) do config[id] = {} end
config[names["错误数据·脉冲"]].AddBombs = 3
config[names["错误数据·缓存"]].AddCoins = 8
config[names["错误数据·密钥"]].AddKeys = 4

local callbacks, nativeUses = {}, {}
local mod = {}
function mod:AddCallback(event, callback, filter)
    callbacks[event] = { callback = callback, filter = filter }
end

local player = { inventory = {} }
function player:GetCollectibleNum(id) return self.inventory[id] or 0 end
function player:UseActiveItem(id, flags)
    nativeUses[#nativeUses + 1] = { id = id, flags = flags }
end

env.Isaac = {
    GetItemIdByName = function(name) return names[name] or -1 end,
    GetItemConfig = function()
        return { GetCollectible = function(_, id) return config[id] end }
    end,
    FindByType = function()
        error("legacy support must not generate its own pedestal replacements")
    end,
}

local loadModule = assert(loadfile("mods/just-win3/content/scripts/golden-dataminer.lua", "t", env))
loadModule()(mod)

local function use(id, flags)
    local callback = assert(callbacks[Callbacks.MC_USE_ITEM], "register an active item use callback")
    if callback.filter == id then return callback.callback(mod, id, nil, player, flags or Flags.USE_OWNED) end
end

local checks = 0
local function close(observed, expected, label)
    assert(math.abs(observed - expected) < 0.001, label .. ": expected " .. expected .. ", got " .. observed)
    checks = checks + 1
end

assert(use(vanillaItem) == nil and #nativeUses == 0, "legacy handler only listens for the old active")
assert(use(goldenItem) == true and #nativeUses == 1, "the old active plays its own animation and triggers Dataminer once")
assert(nativeUses[1].id == vanillaItem and nativeUses[1].flags == Flags.USE_NOANIM | Flags.USE_ALLOWNONMAIN,
    "forward the native effect without a second animation or a charge cost for Dataminer")
assert(use(goldenItem, Flags.USE_OWNED | Flags.USE_CARBATTERY) == false and #nativeUses == 1,
    "legacy Car Battery replay does not duplicate Dataminer")
assert(use(goldenItem, Flags.USE_NOANIM) == false and #nativeUses == 2,
    "silent legacy use still triggers Dataminer")

local function evaluate(flag)
    local callback = assert(callbacks[Callbacks.MC_EVALUATE_CACHE], "register a stat cache callback")
    callback.callback(mod, player, flag)
end

local function resetStats()
    player.Damage, player.MaxFireDelay, player.MoveSpeed = 3.5, 10, 1
    player.TearRange, player.Luck, player.ShotSpeed = 260, 0, 1
end

local function fireRate()
    return 30 / (player.MaxFireDelay + 1)
end

resetStats()
player.inventory = { [goldenItem] = 1, [vanillaItem] = 1 }
evaluate(Cache.CACHE_DAMAGE)
evaluate(Cache.CACHE_SPEED)
close(player.Damage, 3.5, "holding a Dataminer does not grant a recipe's damage")
close(player.MoveSpeed, 1, "holding a Dataminer does not grant a recipe's speed")

player.inventory = { [names["错误数据·棱镜"]] = 2, [names["错误数据·疾行"]] = 1 }
evaluate(Cache.CACHE_DAMAGE)
close(player.Damage, 3.5 + 2 * 1.5, "duplicate prism copies stack their damage")
close(fireRate(), 30 / 11, "a damage cache pass leaves the unrequested fire rate alone")
evaluate(Cache.CACHE_FIREDELAY)
close(fireRate(), 30 / 11 + 2 * 0.65 + 0.5, "prism and swiftness combine their fire-rate gains")
evaluate(Cache.CACHE_SPEED)
close(player.MoveSpeed, 1.25, "swiftness grants movement speed")
evaluate(Cache.CACHE_SHOTSPEED)
close(player.ShotSpeed, 1, "unrelated cache flags receive no changes")

player.MoveSpeed = 1.9
evaluate(Cache.CACHE_SPEED)
close(player.MoveSpeed, 2, "the movement bonus respects the native 2.0 cap")
player.MoveSpeed = 2.2
evaluate(Cache.CACHE_SPEED)
close(player.MoveSpeed, 2.2, "the movement bonus does not reduce a higher speed already in effect")

for _, name in ipairs(recipeNames) do
    resetStats()
    player.inventory = { [names["错误数据·" .. name]] = 1 }
    for _, flag in ipairs({ Cache.CACHE_DAMAGE, Cache.CACHE_FIREDELAY, Cache.CACHE_SPEED, Cache.CACHE_RANGE, Cache.CACHE_LUCK }) do
        evaluate(flag)
    end
    assert(player.Damage >= 3.5 and fireRate() >= 30 / 11 and player.MoveSpeed >= 1
        and player.TearRange >= 260 and player.Luck >= 0, "recipe preserves or raises every stat: " .. name)
    assert(player.Damage > 3.5 or fireRate() > 30 / 11 or player.MoveSpeed > 1
        or player.TearRange > 260 or player.Luck > 0, "recipe improves a stat: " .. name)
end

local function startGame(continued)
    local callback = assert(callbacks[Callbacks.MC_POST_GAME_STARTED], "register optional EID integration")
    callback.callback(mod, continued)
end

startGame(false)
local registrations, descriptions = 0, { en_us = {}, zh_cn = {} }
env.EID = { ItemNames = { en_us = {}, zh_cn = {} } }
function env.EID:addCollectible(id, description, name, language)
    if name and self.ItemNames then self.ItemNames[language][id] = name end
    local localization = assert(descriptions[language], "register a supported EID localization")
    assert((id == goldenItem or recipes[id]) and type(description) == "string" and #description > 0,
        "register an explanation for every custom item")
    assert(not localization[id], "each item is registered only once per language")
    localization[id] = { name = name, description = description }
    registrations = registrations + 1
end

startGame(false)
startGame(true)
assert(registrations == 26, "register the active and all 12 recipes in both English and Chinese")
assert(descriptions.en_us[goldenItem].name == "Golden Dataminer" and descriptions.zh_cn[goldenItem].name == "金稿子",
    "the active name is localized")
assert(descriptions.en_us[goldenItem].description ~= descriptions.zh_cn[goldenItem].description,
    "the active effect description is localized")
for _, language in ipairs({ "en_us", "zh_cn" }) do
    local localized = descriptions[language]
    assert(localized[goldenItem].description:find("{{Collectible481}}", 1, true),
        "the old active description references the Dataminer it triggers")
    local prism = localized[names["错误数据·棱镜"]].description
    assert(prism:find("1.5", 1, true) and prism:find("0.65", 1, true),
        "the prism shows the exact damage and tears gains in " .. language)
    local pulse = localized[names["错误数据·脉冲"]].description
    assert(pulse:match("{{Range}} [^#]+ %+2") and pulse:match("{{Bomb}} [^#]+ %+3"),
        "pulse shows 2 HUD range and 3 bombs in " .. language)
    assert(localized[names["错误数据·缓存"]].description:match("{{Coin}} [^#]+ %+8"),
        "cache shows the eight coins in " .. language)
    assert(localized[names["错误数据·密钥"]].description:match("{{Key}} [^#]+ %+4"),
        "key shows the four keys in " .. language)
end

local function restartWithNameBuckets(itemNames)
    registrations, descriptions = 0, { en_us = {}, zh_cn = {} }
    env.EID = { ItemNames = itemNames, addCollectible = env.EID.addCollectible }
    startGame(false)
    assert(registrations == 26, "optional EID name storage does not block any localized description")
end

restartWithNameBuckets({ en_us = {} })
assert(descriptions.en_us[goldenItem].name == "Golden Dataminer" and descriptions.zh_cn[goldenItem].name == nil,
    "only a missing EID name bucket uses the original item name")
restartWithNameBuckets(nil)
assert(descriptions.en_us[goldenItem].name == "Golden Dataminer" and descriptions.zh_cn[goldenItem].name == "金稿子",
    "older EID APIs can still receive the optional localized names")

print("just-win3 golden Dataminer spec passed (" .. checks .. " numerical checks)")
