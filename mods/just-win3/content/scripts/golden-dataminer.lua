local recipes = {
    { "棱镜", damage = 1.5, tears = 0.65 },
    { "脉冲", damage = 1, range = 80 },
    { "回声", tears = 0.85, luck = 1.25 },
    { "疾行", speed = 0.25, tears = 0.5 },
    { "透镜", range = 100, tears = 0.6 },
    { "偏移", damage = 1.25, speed = 0.15 },
    { "缓存", damage = 1, luck = 1.5 },
    { "溢出", range = 60, luck = 2 },
    { "光谱", damage = 1.25, range = 100 },
    { "时钟", tears = 0.85, speed = 0.17 },
    { "密钥", tears = 0.6, luck = 1.5 },
    { "分流", damage = 0.8, tears = 0.4, speed = 0.1 },
}

local statLabels = {
    { "damage", "Damage", "伤害", "Damage" },
    { "tears", "Tears", "射速", "Tears" },
    { "range", "Range", "射程", "Range" },
    { "speed", "Speed", "移速", "Speed" },
    { "luck", "Luck", "幸运", "Luck" },
}
local resourceLabels = {
    { "AddCoins", "Coin", "金币", "Coins" },
    { "AddBombs", "Bomb", "炸弹", "Bombs" },
    { "AddKeys", "Key", "钥匙", "Keys" },
}

local function describeRecipe(recipe, config)
    local chinese, english = {}, {}
    local function addLine(amount, icon, zh, en)
        if not amount or amount <= 0 then return end
        chinese[#chinese + 1] = ("{{%s}} %s +%g"):format(icon, zh, amount)
        english[#english + 1] = ("{{%s}} %s +%g"):format(icon, en, amount)
    end
    for _, labels in ipairs(statLabels) do
        local key, icon, zh, en = table.unpack(labels)
        local amount = recipe[key]
        if amount and key == "range" then amount = amount / 40 end
        addLine(amount, icon, zh, en)
    end
    -- The game awards these consumables through XML when the item is acquired.
    for _, labels in ipairs(resourceLabels) do
        local property, icon, zh, en = table.unpack(labels)
        addLine(config[property], icon, zh, en)
    end
    return table.concat(chinese, "#"), table.concat(english, "#")
end

return function(mod)
    local dataminer = Isaac.GetItemIdByName("金稿子")

    if dataminer > 0 then
        mod:AddCallback(ModCallbacks.MC_USE_ITEM, function(_, _, _, player, flags)
            if flags & UseFlag.USE_CARBATTERY ~= 0 then return false end
            player:UseActiveItem(CollectibleType.COLLECTIBLE_DATAMINER, UseFlag.USE_NOANIM | UseFlag.USE_ALLOWNONMAIN)
            return flags & UseFlag.USE_NOANIM == 0
        end, dataminer)
    end

    local ids, variants = {}, {}
    for _, recipe in ipairs(recipes) do
        local id = Isaac.GetItemIdByName("错误数据·" .. recipe[1])
        if id > 0 then
            ids[#ids + 1] = id
            variants[id] = recipe
        end
    end

    local registeredEID
    local function registerDescriptions()
        if not EID or EID == registeredEID or not EID.addCollectible then return end
        if dataminer > 0 then
            local names = EID.ItemNames
            -- EID Online+ requires an existing name table for explicit names.
            local englishName = (not names or names.en_us) and "Golden Dataminer" or nil
            local chineseName = (not names or names.zh_cn) and "金稿子" or nil
            EID:addCollectible(dataminer, "Activates {{Collectible481}} Dataminer", englishName, "en_us")
            EID:addCollectible(dataminer, "使用 {{Collectible481}} 数据破解", chineseName, "zh_cn")
        end
        local config = Isaac.GetItemConfig()
        for _, id in ipairs(ids) do
            local zh, en = describeRecipe(variants[id], config:GetCollectible(id))
            EID:addCollectible(id, en, nil, "en_us")
            EID:addCollectible(id, zh, nil, "zh_cn")
        end
        registeredEID = EID
    end
    mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, registerDescriptions)

    local stats = {
        [CacheFlag.CACHE_DAMAGE] = { "damage", "Damage" },
        [CacheFlag.CACHE_FIREDELAY] = { "tears", "MaxFireDelay" },
        [CacheFlag.CACHE_RANGE] = { "range", "TearRange" },
        [CacheFlag.CACHE_SPEED] = { "speed", "MoveSpeed" },
        [CacheFlag.CACHE_LUCK] = { "luck", "Luck" },
    }

    mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, function(_, player, flag)
        local stat = stats[flag]
        if not stat then return end
        local kind, property = table.unpack(stat)
        local bonus = 0
        for _, id in ipairs(ids) do
            local amount = variants[id][kind]
            if amount then bonus = bonus + amount * player:GetCollectibleNum(id) end
        end
        if bonus == 0 then return end

        if kind == "tears" then
            local interval = player.MaxFireDelay + 1
            if interval > 0 then player.MaxFireDelay = 30 / (30 / interval + bonus) - 1 end
        elseif kind == "speed" then
            if player.MoveSpeed < 2 then player.MoveSpeed = math.min(2, player.MoveSpeed + bonus) end
        else
            player[property] = player[property] + bonus
        end
    end)
end
