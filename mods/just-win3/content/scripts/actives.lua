local C = CollectibleType
local cb = ModCallbacks
local charges = {
    [C.COLLECTIBLE_D6] = 2,
    [C.COLLECTIBLE_SPINDOWN_DICE] = 2,
    [C.COLLECTIBLE_D_INFINITY] = 2,
    [C.COLLECTIBLE_FLIP] = 2,
    [C.COLLECTIBLE_MEGA_MUSH] = 4,
    [C.COLLECTIBLE_MEGA_BLAST] = 4,
}

local slots = { ActiveSlot.SLOT_PRIMARY, ActiveSlot.SLOT_SECONDARY, ActiveSlot.SLOT_POCKET }
local sharpPlugDamage = DamageFlag.DAMAGE_NOKILL | DamageFlag.DAMAGE_RED_HEARTS
    | DamageFlag.DAMAGE_ISSAC_HEART | DamageFlag.DAMAGE_INVINCIBLE
    | DamageFlag.DAMAGE_IV_BAG | DamageFlag.DAMAGE_NO_MODIFIERS
local framesPerSecond = 30

return function(mod, game, getRunState)
    include("scripts/r-key")(mod, game, getRunState, slots)
    local sounds = SFXManager()
    local hasChargeHooks = REPENTOGON and cb.MC_PLAYER_GET_ACTIVE_MAX_CHARGE and cb.MC_PLAYER_GET_ACTIVE_MIN_USABLE_CHARGE

    if hasChargeHooks then
        mod:AddCallback(cb.MC_PLAYER_GET_ACTIVE_MAX_CHARGE, function(_, item)
            return charges[item]
        end)
        mod:AddCallback(cb.MC_PLAYER_GET_ACTIVE_MIN_USABLE_CHARGE, function(_, slot, player)
            return charges[player:GetActiveItem(slot)]
        end)
    else
        include("scripts/active-hud")(mod, game, charges)
    end

    local function accelerateCharge(player, slot)
        local item = player:GetActiveItem(slot)
        local target = charges[item]
        local data = player:GetData()
        local infinityMax = data.JustWin3InfinityMax
        if item ~= C.COLLECTIBLE_D_INFINITY and infinityMax then infinityMax[slot] = nil end
        if not target then return end

        local charge = player:GetActiveCharge(slot)
        if charge < target then return end

        local spare = player:GetBatteryCharge(slot)
        local nativeMax
        if item == C.COLLECTIBLE_D_INFINITY then
            if not infinityMax then
                infinityMax = {}
                data.JustWin3InfinityMax = infinityMax
            end
            nativeMax = infinityMax[slot]
            if not nativeMax then
                -- D Infinity retains the last die's original maximum in its active slot.
                -- Ask the engine to fill it once, then restore unused spare battery charges.
                local needsCharge = player:NeedsCharge(slot)
                if needsCharge then player:FullCharge(slot, true) end
                nativeMax = player:GetActiveCharge(slot)
                infinityMax[slot] = nativeMax
                if needsCharge then player:SetActiveCharge(nativeMax + (spare >= target and nativeMax or spare), slot) end
            end
        else
            nativeMax = Isaac.GetItemConfig():GetCollectible(item).MaxCharges
            if item == C.COLLECTIBLE_FLIP then
                local kind = player:GetPlayerType()
                if kind == PlayerType.PLAYER_LAZARUS_B or kind == PlayerType.PLAYER_LAZARUS2_B then
                    -- Repentance+ uses four native charges for both of his forms.
                    nativeMax = 4
                end
            end
        end

        -- Set the two halves independently so reaching the usage threshold never grants free overcharge.
        if nativeMax > 0 and (charge < nativeMax or spare >= target and spare < nativeMax) then
            player:SetActiveCharge(nativeMax + (spare >= target and nativeMax or spare), slot)
        end
    end

    if not hasChargeHooks then
        mod:AddCallback(cb.MC_INPUT_ACTION, function(_, entity, hook, action)
            if not entity or hook ~= InputHook.IS_ACTION_TRIGGERED
                or (action ~= ButtonAction.ACTION_ITEM and action ~= ButtonAction.ACTION_PILLCARD) then return end
            local player = entity:ToPlayer()
            if player and player:HasCollectible(C.COLLECTIBLE_SHARP_PLUG) then
                player:GetData().JustWin3SharpPlugPocket = action == ButtonAction.ACTION_PILLCARD
            end
        end)

        mod:AddCallback(cb.MC_ENTITY_TAKE_DMG, function(_, entity, _, flags, source)
            if flags ~= sharpPlugDamage or not source.Entity
                or GetPtrHash(source.Entity) ~= GetPtrHash(entity) then return end
            local player = entity:ToPlayer()
            if not player:HasCollectible(C.COLLECTIBLE_SHARP_PLUG) then return end

            local slot = ActiveSlot.SLOT_PRIMARY
            -- Esau can use the same button for his held active. A single-use pocket item
            -- cannot trigger the plug, so check for a rechargeable pocket item first.
            if player:GetData().JustWin3SharpPlugPocket and player:GetActiveItem(ActiveSlot.SLOT_POCKET) > 0 then
                slot = ActiveSlot.SLOT_POCKET
            end
            local target = charges[player:GetActiveItem(slot)]
            -- The plug awards each charge before attempting the next hit. Declining that next
            -- hit stops its payment loop, and the usual update marks the charged item as ready.
            if target and player:GetActiveCharge(slot) >= target then return false end
        end, EntityType.ENTITY_PLAYER)

        mod:AddCallback(cb.MC_USE_ITEM, function(_, _, _, player, _, slot)
            local infinityMax = player:GetData().JustWin3InfinityMax
            if infinityMax and slot then infinityMax[slot] = nil end
        end, C.COLLECTIBLE_D_INFINITY)
    end

    local registeredEID
    local function registerEID()
        if not EID or registeredEID == EID or not EID.addDescriptionModifier then return end
        registeredEID = EID
        EID:addDescriptionModifier("JustWin3ActiveCharges", function(desc)
            return desc.ObjType == EntityType.ENTITY_PICKUP and desc.ObjVariant == PickupVariant.PICKUP_COLLECTIBLE
                and charges[desc.ObjSubType] ~= nil
        end, function(desc)
            desc.Charges = charges[desc.ObjSubType]
            desc.ChargeType = ItemConfig.CHARGE_NORMAL or 0
            return desc
        end)
    end

    mod:AddCallback(cb.MC_POST_GAME_STARTED, registerEID)

    local function useBlast(_, item, _, player, flags)
        if flags & UseFlag.USE_CARBATTERY ~= 0 then return true end
        local data = player:GetData()
        local previous = data.JustWin3MegaBlast
        local oldLaser = previous and previous.laser and previous.laser.Ref
        if oldLaser then oldLaser:Remove() end
        local direction = player:GetAimDirection()
        if direction:LengthSquared() == 0 then direction = player:GetLastDirection() end
        local duration = (game:IsGreedMode() and 5 or 15) * framesPerSecond
        data.JustWin3MegaBlast = {
            expires = game:GetFrameCount() + duration,
            angle = direction:GetAngleDegrees(),
        }
        if flags & UseFlag.USE_NOANIM == 0 then player:AnimateCollectible(item, "UseItem", "PlayerPickup") end
        sounds:Play(SoundEffect.SOUND_MEGA_BLAST_START)
        -- The engine still discharges it. Replace the recoil-producing effect with a controlled laser.
        return true
    end

    mod:AddCallback(cb.MC_PRE_USE_ITEM, useBlast, C.COLLECTIBLE_MEGA_BLAST)

    local function updateBlast(player, blast, frame)
        local ref = blast.laser and blast.laser.Ref
        local laser = ref and ref:ToLaser()
        if frame >= blast.expires or player:IsDead() then
            if laser then laser:Remove() end
            player:GetData().JustWin3MegaBlast = nil
            sounds:Play(SoundEffect.SOUND_MEGA_BLAST_END)
            return
        end

        local direction = player:GetAimDirection()
        if direction:LengthSquared() > 0 then blast.angle = direction:GetAngleDegrees() end
        if not laser then
            laser = EntityLaser.ShootAngle(LaserVariant.GIANT_RED, player.Position, blast.angle,
                blast.expires - frame, Vector(0, -16), player)
            laser.Parent = player
            blast.laser = EntityPtr(laser)
        end
        laser.AngleDegrees = blast.angle
        laser.CollisionDamage = 5 * player.Damage
        player.FireDelay = math.max(player.FireDelay, 2)
    end

    mod:AddCallback(cb.MC_POST_PEFFECT_UPDATE, function(_, player)
        local data = player:GetData()
        if not hasChargeHooks then
            for _, slot in ipairs(slots) do accelerateCharge(player, slot) end
            data.JustWin3SharpPlugPocket = nil
        end
        local blast = data.JustWin3MegaBlast
        if blast then updateBlast(player, blast, game:GetFrameCount()) end
    end)
end
