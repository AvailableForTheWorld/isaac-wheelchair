-- Run from the repository root with Lua 5.3+.
-- Isaac's native rendering is outside this callback and inventory test.
local checks = 0
local function equal(actual, expected, message)
    checks = checks + 1
    assert(actual == expected, message .. ": expected " .. tostring(expected)
        .. ", got " .. tostring(actual))
end

local SEED = 42
local SPIDER_MOD = 403
local SPIDER_FAMILIAR = 85
local PRIMARY_SLOT = 0
local FAMILIAR_CACHE = 8

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, entry in pairs(value) do
        result[key] = copy(entry)
    end
    return result
end

local function loadMod(options)
    options = options or {}
    local state = {
        items = options.items or 0,
        grants = 0,
        removals = 0,
        familiarRefreshes = 0,
        callbacks = {},
        save = copy(options.save),
    }
    local player = {
        ControllerIndex = 0,
        GetCollectibleNum = function(_, item, onlyTrueItems)
            equal(item, SPIDER_MOD, "read only Spider Mod inventory")
            equal(onlyTrueItems, true, "read true collectible ownership")
            return state.items
        end,
        AddCollectible = function(_, item, charge, firstTime)
            equal(item, SPIDER_MOD, "grant only Spider Mod")
            equal(charge, 0, "grant with no charge")
            equal(firstTime, false, "do not award transformation progress")
            state.items = state.items + 1
            state.grants = state.grants + 1
        end,
        RemoveCollectible = function(_, item, ignoreModifiers, slot, removeFromHistory)
            equal(item, SPIDER_MOD, "remove only Spider Mod")
            equal(ignoreModifiers, true, "remove the supplied collectible")
            equal(slot, PRIMARY_SLOT, "use the primary slot argument")
            equal(removeFromHistory, false, "preserve collectible history")
            assert(state.items > 0, "do not remove a missing collectible")
            state.items = state.items - 1
            state.removals = state.removals + 1
        end,
        AddCacheFlags = function(_, cache)
            equal(cache, FAMILIAR_CACHE, "refresh the native familiar")
        end,
        EvaluateItems = function() state.familiarRefreshes = state.familiarRefreshes + 1 end,
    }
    local level = {
        GetDungeonPlacementSeed = function() return 1 end,
        GetName = function() return "Basement" end,
        GetStage = function() return 1 end,
        GetStageType = function() return 0 end,
        GetRooms = function() return { Size = 0 } end,
        GetCurrentRoomDesc = function() return nil end,
    }
    local mod = {
        HasData = function() return state.save ~= nil end,
        LoadData = function() return state.save end,
        SaveData = function(_, data) state.save = data end,
        AddCallback = function(_, event, callback, filter)
            state.callbacks[event] = callback
            if event == "MC_FAMILIAR_UPDATE" then
                equal(filter, SPIDER_FAMILIAR, "register only the Spider Mod familiar")
            end
        end,
    }
    local function noop() end
    local mcm = {
        Config = { Sharingan = copy(options.config) or {} },
        SetCategoryInfo = noop,
        AddTitle = noop,
        AddSpace = noop,
        AddText = noop,
    }
    local function addSetting(category, _, key, default)
        if mcm.Config[category][key] == nil then mcm.Config[category][key] = default end
    end
    mcm.AddKeyboardSetting = addSetting
    mcm.AddControllerSetting = addSetting
    mcm.AddBooleanSetting = function(category, subcategory, key, default, label)
        state.setting = { category = category, subcategory = subcategory, key = key,
            default = default, label = label }
        addSetting(category, subcategory, key, default)
    end

    local function enum()
        return setmetatable({}, { __index = function(_, key) return key end })
    end
    local env = setmetatable({
        RegisterMod = function() return mod end,
        Game = function()
            return {
                GetNumPlayers = function() return 1 end,
                GetLevel = function() return level end,
                GetSeeds = function() return { GetStartSeed = function() return SEED end } end,
            }
        end,
        require = function(name)
            if name == "json" then return { encode = copy, decode = copy } end
            assert(name == "scripts.modconfig", "unexpected module: " .. name)
            if not options.mcm then error("Mod Config Menu is not installed") end
            return mcm
        end,
        include = function(name)
            assert(name == "i18n", "unexpected inclusion: " .. name)
            return {}
        end,
        Font = function() return { Load = noop } end,
        Sprite = function() return { Load = noop, SetFrame = noop } end,
        Vector = noop,
        Color = noop,
        Keyboard = { KEY_F6 = 295 },
        Options = { Language = options.language or "en" },
        RoomType = enum(),
        RoomShape = enum(),
        ModCallbacks = enum(),
        CollectibleType = { COLLECTIBLE_SPIDER_MOD = SPIDER_MOD },
        FamiliarVariant = { SPIDER_MOD = SPIDER_FAMILIAR },
        ActiveSlot = { SLOT_PRIMARY = PRIMARY_SLOT },
        CacheFlag = { CACHE_FAMILIARS = FAMILIAR_CACHE },
        Isaac = { GetPlayer = function() return player end },
        Input = { IsButtonPressed = function() return false end },
        GetPtrHash = function(entity) return entity end,
    }, { __index = _G })
    assert(loadfile("mods/sharingan/content/main.lua", "t", env))()

    state.config = mcm.Config.Sharingan
    function state:start(continued)
        self.callbacks.MC_POST_GAME_STARTED(mod, continued == true)
    end
    function state:tick()
        self.callbacks.MC_POST_UPDATE(mod)
    end
    function state:shouldSuppressFamiliar()
        local removed = false
        local familiar = { Player = player, Visible = true, Remove = function() removed = true end }
        self.callbacks.MC_FAMILIAR_UPDATE(mod, familiar)
        equal(familiar.Visible, not removed, "a suppressed familiar is also hidden")
        return removed
    end
    return state
end

local default = loadMod()
default:start()
default:tick()
equal(default.items, 1, "default grants native display without MCM")
equal(default.grants, 1, "updates do not add duplicate copies")
equal(default:shouldSuppressFamiliar(), true, "the supplied robot is hidden")

local toggle = loadMod({ mcm = true })
equal(toggle.setting.category, "Sharingan", "register under Sharingan")
equal(toggle.setting.subcategory, "Display", "use the Display subcategory")
equal(toggle.setting.key, "EnemyHealthBars", "register the enemy health bar setting")
equal(toggle.setting.default, true, "the menu setting defaults to enabled")
equal(toggle.setting.label, "Enemy health bars", "show English setting label")
toggle:start()
toggle.config.EnemyHealthBars = false
toggle:tick()
toggle:tick()
equal(toggle.items, 0, "disable the supplied native display during the run")
equal(toggle.removals, 1, "only remove the supplied copy once")
equal(toggle.save.activeRun.spiderModGranted, false, "save relinquished ownership")
toggle.config.EnemyHealthBars = true
toggle:tick()
equal(toggle.items, 1, "re-enable during the same run")
equal(toggle.save.activeRun.spiderModGranted, true, "save re-enabled ownership")

toggle.items = 2
toggle:tick()
equal(toggle.items, 1, "a real pickup replaces the supplied copy")
equal(toggle.familiarRefreshes, 1, "re-evaluate the player's genuine robot")
equal(toggle:shouldSuppressFamiliar(), false, "preserve genuine robot behavior")
toggle.config.EnemyHealthBars = false
toggle:tick()
equal(toggle.items, 1, "disabling preserves a genuinely obtained Spider Mod")
equal(toggle.removals, 2, "the genuine copy is never removed")

local config = { EnemyHealthBars = false }
local disabled = loadMod({ mcm = true, config = config, language = "zh" })
equal(disabled.setting.subcategory, "显示", "use the Chinese Display subcategory")
equal(disabled.setting.label, "小怪血条", "show Chinese setting label")
disabled:start()
equal(disabled.items, 0, "saved false prevents the initial grant")

local savedGrant = { activeRun = { seed = SEED, spiderModGranted = true, spiderModGrantVersion = 1 } }
local continued = loadMod({ mcm = true, config = config, items = 2, save = savedGrant })
continued:start(true)
equal(continued.items, 1, "a disabled continuation removes only its previously supplied copy")
equal(continued:shouldSuppressFamiliar(), false, "the real robot survives a disabled continuation")

local stale = loadMod({ mcm = true, config = config, save = savedGrant })
stale:start(true)
equal(stale.save.activeRun.spiderModGranted, false, "clear the grant marker if its item is absent")
stale.items = 1
stale:tick()
equal(stale.items, 1, "a later genuine pickup survives the stale grant")
equal(stale:shouldSuppressFamiliar(), false, "the later genuine robot remains visible")

print("sharingan_spec.lua: " .. checks .. " checks passed")
