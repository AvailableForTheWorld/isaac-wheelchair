local primary = ActiveSlot.SLOT_PRIMARY
local secondary = ActiveSlot.SLOT_SECONDARY
local pocket = ActiveSlot.SLOT_POCKET
local singleUsePocket = ActiveSlot.SLOT_POCKET2
local hudPass = "JustWin3PostHud"
local fillHeight, fillPadding = 23, 3

local function hudAnchor(index, width, height, inset)
    if index == 1 then return 68 - 20 * inset, 30 - 12 * inset end
    if index == 2 then return width - 151 + 24 * inset, 30 - 12 * inset end
    if index == 3 then return 80 - 22 * inset, height - 33 + 6 * inset end
    return width - 151 + 16 * inset, height - 33 + 6 * inset
end

local function renderFill(sprite, position, charge, capacity, color)
    if charge <= 0 then return end
    sprite.Color = color
    sprite:Render(position, Vector(0, fillPadding + fillHeight * (1 - charge / capacity)))
end

return function(mod, game, costs, getPartialCharge)
    local chargeBar
    local noClip = Vector(0, 0)
    local shadowClip = Vector(6, 5)
    local normal = Color(1, 1, 1, 1)
    local overcharge = Color(1, 1, 1, 1, 1, 0, 0)
    local partial = Color(1, 1, 1, 0.5)
    local partialOvercharge = Color(1, 1, 1, 0.5, 1, 0, 0)

    local function bar(player, slot, x, y, scale)
        local capacity = costs[player:GetActiveItem(slot)]
        if not capacity then return end

        if not chargeBar then
            chargeBar = Sprite()
            chargeBar:Load("gfx/ui/ui_chargebar.anm2", true)
        end

        local charge = math.min(capacity, player:GetActiveCharge(slot))
        local stored = math.min(capacity, player:GetBatteryCharge(slot))
        local fraction = getPartialCharge(player, slot)
        local position = Vector(x, y)

        -- The opaque part of BarEmpty covers all of the old fill and dividers.
        -- Clip its translucent shadow so the shadow already drawn by the HUD stays intact.
        chargeBar.Scale = Vector(scale, scale)
        chargeBar.Color = normal
        chargeBar:SetFrame("BarEmpty", 0)
        chargeBar:Render(position, noClip, shadowClip)

        chargeBar:SetFrame("BarFull", 0)
        if fraction > 0 and charge < capacity then
            renderFill(chargeBar, position, charge + fraction, capacity, partial)
        end
        renderFill(chargeBar, position, charge, capacity, normal)
        if fraction > 0 and charge == capacity and stored < capacity then
            renderFill(chargeBar, position, stored + fraction, capacity, partialOvercharge)
        end
        renderFill(chargeBar, position, stored, capacity, overcharge)

        chargeBar.Color = normal
        chargeBar:SetFrame("BarOverlay" .. capacity, 0)
        chargeBar:Render(position)
    end

    local function renderPlayer(player, index, count, width, height, inset)
        if player:IsCoopGhost() then return end
        local x, y = hudAnchor(index, width, height, inset)
        local kind = player:GetPlayerType()
        local isEsau = kind == PlayerType.PLAYER_ESAU
        local isTwin = isEsau or kind == PlayerType.PLAYER_JACOB
        local hasBook = player:HasCollectible(CollectibleType.COLLECTIBLE_BOOK_OF_VIRTUES)
            or (kind == PlayerType.PLAYER_JUDAS or kind == PlayerType.PLAYER_BLACKJUDAS)
                and player:HasCollectible(CollectibleType.COLLECTIBLE_BIRTHRIGHT)
        local lift = hasBook and 3 or 0

        local compactTwins = isTwin and (index > 1 or count > 2)
        if compactTwins then
            if index >= 3 then y = y - 16 - 6 * inset end
            if isEsau then y = y + 32 end
            bar(player, primary, x + 9, y + 17 + lift, 1)
            bar(player, secondary, x - 35, y + 0.5 + lift, 0.5)
        elseif isEsau then
            bar(player, primary, width - 52 + 16 * inset, height - 28 + 6 * inset + lift, 1)
            bar(player, secondary, width - 17 + 16 * inset, height - 40.5 + 6 * inset + lift, 0.5)
        else
            bar(player, primary, x - 10, y + 5 + lift, 1)
            local secondX = x - (index == 1 and count <= 2 and not isTwin and 54 or 46)
            local secondY = y - (index == 1 and count <= 2 and not isTwin and 3.5 or 7.5)
            bar(player, secondary, secondX, secondY + lift, 0.5)
        end

        if index == 1 and count <= 2 and not isTwin and costs[player:GetActiveItem(pocket)]
            and player:GetActiveItem(singleUsePocket) == 0 then
            for slot = 0, player:GetMaxPocketItems() - 1 do
                if player:GetCard(slot) == 0 and player:GetPill(slot) == 0 then
                    if slot == 0 then
                        bar(player, pocket, width - 18 + 16 * inset, height - 19 + 6 * inset, 1)
                    else
                        bar(player, pocket, width - 19 + 16 * inset, height - 23.5 + 6 * inset - 10 * slot, 0.5)
                    end
                    break
                end
            end
        end
    end

    -- Vanilla draws its active item HUD after MC_POST_RENDER. Named screen shader
    -- parameters are requested in a later pass. Draw there without enabling the shader.
    mod:AddCallback(ModCallbacks.MC_GET_SHADER_PARAMS, function(_, name)
        if name ~= hudPass then return end
        local playerCount = game:GetNumPlayers()
        if playerCount == 0 or not game:GetHUD():IsVisible() then return end
        if game:GetSeeds():HasSeedEffect(SeedEffect.SEED_NO_HUD) then return end

        local players, mainPlayers, count = {}, {}, 0
        for index = 0, playerCount - 1 do
            local player = Isaac.GetPlayer(index)
            if not player:IsSubPlayer() then
                local twin = player:GetMainTwin()
                local key = GetPtrHash(twin or player)
                if not mainPlayers[key] then
                    count = count + 1
                    mainPlayers[key] = count
                end
                players[#players + 1] = { player = player, index = mainPlayers[key] }
            end
        end

        local width, height = Isaac.GetScreenWidth(), Isaac.GetScreenHeight()
        local inset = 1 - Options.HUDOffset
        for _, entry in ipairs(players) do
            if entry.index <= 4 then renderPlayer(entry.player, entry.index, count, width, height, inset) end
        end
    end)
end
