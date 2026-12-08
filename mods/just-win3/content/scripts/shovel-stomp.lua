local shovel = CollectibleType.COLLECTIBLE_BROKEN_SHOVEL_1
local reverseHighPriestess = NullItemID.ID_REVERSE_HIGH_PRIESTESS
local stompVariant = EffectVariant.MOM_FOOT_STOMP

local function findShovelHolder(game, position)
    local holder
    -- The foot spawns within 40 units of its player. Allow for movement before the effect update.
    local searchDistance = 64 ^ 2
    local closestDistance = math.huge
    for index = 0, game:GetNumPlayers() - 1 do
        local player = Isaac.GetPlayer(index)
        local distance = position:DistanceSquared(player.Position)
        if distance <= searchDistance then
            local effects = player:GetEffects()
            -- The reversed card uses the same ownerless effect and damage as the shovel.
            if effects:HasNullEffect(reverseHighPriestess) then return nil end
            if distance < closestDistance and player:HasCollectible(shovel)
                and not effects:HasCollectibleEffect(shovel) then
                holder, closestDistance = player, distance
            end
        end
    end
    return holder
end

local function findNearestEnemy(position)
    local vulnerable, invulnerable
    local vulnerableDistance, invulnerableDistance = math.huge, math.huge
    for _, entity in ipairs(Isaac.GetRoomEntities()) do
        if entity:IsActiveEnemy(false) and not entity:IsDead()
            and not entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            local distance = entity.Position:DistanceSquared(position)
            if entity:IsVulnerableEnemy() then
                if distance < vulnerableDistance then vulnerable, vulnerableDistance = entity, distance end
            elseif distance < invulnerableDistance then
                invulnerable, invulnerableDistance = entity, distance
            end
        end
    end
    return vulnerable or invulnerable
end

return function(mod, game)
    mod:AddCallback(ModCallbacks.MC_POST_EFFECT_UPDATE, function(_, effect)
        -- The game fills in the passive stomp's damage after the effect init callback.
        if effect.FrameCount > 1 or effect.SubType ~= 0 or effect.CollisionDamage ~= 100
            or effect.SpawnerEntity or effect.Parent or effect.Target then return end
        local data = effect:GetData()
        if data.JustWin3ShovelStompChecked then return end
        data.JustWin3ShovelStompChecked = true

        local holder = findShovelHolder(game, effect.Position)
        if not holder then return end
        local target = findNearestEnemy(holder.Position)
        if not target then return end

        data.JustWin3ShovelStompRedirected = true
        effect.Position = target.Position
        effect.TargetPosition = target.Position
        effect.Target = target
    end, stompVariant)

    mod:AddPriorityCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, CallbackPriority.EARLY, function(_, _, _, flags, source)
        if flags & DamageFlag.DAMAGE_CRUSH == 0 then return end
        local foot = source and source.Entity
        if foot and foot.Type == EntityType.ENTITY_EFFECT and foot.Variant == stompVariant
            and foot:GetData().JustWin3ShovelStompRedirected then return false end
    end, EntityType.ENTITY_PLAYER)
end
