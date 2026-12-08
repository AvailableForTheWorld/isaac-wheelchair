local mod = RegisterMod("假如我直接赢 3", 1)
local game = Game()
local json = require("json")
local state = {}
local started = false

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    started = true
    state = { seed = game:GetSeeds():GetStartSeed() }
    if not continued or not mod:HasData() then return end

    local ok, saved = pcall(json.decode, mod:LoadData())
    if ok and type(saved) == "table" and saved.seed == state.seed then
        state = saved
    end
end)

local function register(name)
    include("scripts/" .. name)(mod, game, function()
        if type(state[name]) ~= "table" then state[name] = {} end
        return state[name]
    end)
end

register("quality")
register("actives")
register("defense")
register("dataminer")
register("stats")
register("weapons")
register("shovel-stomp")
register("rooms")
register("golden-dataminer")

local function save()
    if not started then return end
    state.seed = game:GetSeeds():GetStartSeed()
    mod:SaveData(json.encode(state))
end

mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, save)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, function(_, shouldSave)
    if shouldSave then save() end
    started = false
end)
mod:AddCallback(ModCallbacks.MC_POST_GAME_END, function() started = false end)
