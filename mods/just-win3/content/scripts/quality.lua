local badgeAsset = "gfx/ui/justwin3_diamond.anm2"
local pickupVariant = PickupVariant.PICKUP_COLLECTIBLE
local dataminer = CollectibleType.COLLECTIBLE_DATAMINER
local descriptions = include("scripts/diamond-descriptions")

return function(mod, game)
    local badge = Sprite()
    badge:Load(badgeAsset, true)
    badge:SetFrame("Badge", 0)
    local sparkle = Sprite()
    sparkle:Load(badgeAsset, true)

    local function diamond(id)
        local item = id and id > 0 and Isaac.GetItemConfig():GetCollectible(id)
        return item and (item.Quality == 4 or id == dataminer)
    end

    local function renderBadge(position, frame)
        badge:Render(position + Vector(12, 3))

        local phase = frame % 52
        if phase < 8 then
            sparkle:SetFrame("Sparkle", math.floor(phase / 2))
            sparkle:Render(position + Vector(-10, -6))
        end
    end

    mod:AddCallback(ModCallbacks.MC_POST_PICKUP_RENDER, function(_, pickup, offset)
        if not pickup.Visible then return end
        if pickup.IsBlind and pickup:IsBlind() then return end
        if not pickup.Touched and game:GetLevel():GetCurses() & LevelCurse.CURSE_OF_BLIND ~= 0 then return end
        if not diamond(pickup.SubType) then return end
        if pickup:GetSprite():IsPlaying("Collect") then return end
        local position = Isaac.WorldToScreen(pickup.Position) + offset
        position = position - game:GetRoom():GetRenderScrollOffset() + pickup.PositionOffset
        renderBadge(position + Vector(0, -31), game:GetFrameCount() + pickup.InitSeed % 52)
    end, pickupVariant)

    mod:AddCallback(ModCallbacks.MC_POST_PLAYER_RENDER, function(_, player, offset)
        local item = player.QueuedItem.Item
        if not player.Visible or not item or not item:IsCollectible()
            or (item.Quality ~= 4 and item.ID ~= dataminer) then return end
        local position = Isaac.WorldToScreen(player.Position) + offset - game:GetRoom():GetRenderScrollOffset()
        renderBadge(position + Vector(0, -45), game:GetFrameCount())
    end)

    local installedEID
    local function registerDescription()
        local eid = EID
        if not eid or installedEID == eid or not eid.addIcon or not eid.addDescriptionModifier then return end
        local icon = Sprite()
        icon:Load(badgeAsset, true)
        eid:addIcon("Quality5", "Badge", 0, 11, 11, 0, 0, icon)
        -- EID applies vanilla conditionals first. Replace their text before other modifiers add previews.
        eid:addDescriptionModifier("JustWin3Diamond", function(desc)
            return desc.ObjType == EntityType.ENTITY_PICKUP and desc.ObjVariant == pickupVariant
                and diamond(desc.ObjSubType)
        end, function(desc)
            desc.Quality = 5
            local text = descriptions[desc.ObjSubType]
            if text then
                local language = eid.getLanguage and eid:getLanguage()
                desc.Description = text[language] or text.en_us
            end
            return desc
        end, 1)
        installedEID = eid
    end

    mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, registerDescription)
end
