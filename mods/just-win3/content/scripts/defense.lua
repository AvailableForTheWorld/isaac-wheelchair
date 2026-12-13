local C = CollectibleType
local cb = ModCallbacks
local damage = DamageFlag
local payment = damage.DAMAGE_IV_BAG | damage.DAMAGE_DEVIL
local fleshDoorPayment = damage.DAMAGE_SPIKES | damage.DAMAGE_INVINCIBLE
    | damage.DAMAGE_NO_MODIFIERS | damage.DAMAGE_NO_PENALTIES
local explosion = damage.DAMAGE_EXPLOSION | damage.DAMAGE_TNT
local knockback = EntityFlag.FLAG_NO_KNOCKBACK
local holyMantle = C.COLLECTIBLE_HOLY_MANTLE

local function isOwnBlast(player, entity)
    if not entity then return false end
    local id = GetPtrHash(player)
    local marked = false
    for _ = 1, 6 do
        local data = entity:GetData()
        if data.JustWin3BlastOwner then return data.JustWin3BlastOwner == id end
        marked = marked or data.JustWin3OwnBlast == true
        if entity.Type == EntityType.ENTITY_PLAYER then
            return GetPtrHash(entity) == id and marked
        end
        local parent = entity.SpawnerEntity or entity.Parent
        if not parent or GetPtrHash(parent) == GetPtrHash(entity) then break end
        entity = parent
    end
    return marked
end

return function(mod, game, getRunState)
    local pendingExplosions = {}
    local mantleCopiesOnEntry = {}
    mod:AddCallback(cb.MC_POST_NEW_ROOM, function()
        getRunState().mantles = {}
        pendingExplosions, mantleCopiesOnEntry = {}, {}
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            mantleCopiesOnEntry[tostring(player.InitSeed)] = player:GetCollectibleNum(holyMantle)
        end
    end)

    local function stackMantles(_, player)
        local copies = player:GetCollectibleNum(holyMantle)
        local state = getRunState()
        state.mantles = state.mantles or {}
        local key = tostring(player.InitSeed)
        local counted = state.mantles[key]
        if counted == true then
            -- Old saves only record whether this visit's extra layer was already granted.
            state.mantles[key] = math.max(1, copies)
            return
        end

        local extra
        if type(counted) == "number" then
            if copies <= counted then return end
            extra = copies - counted
        else
            local entering = math.min(copies, mantleCopiesOnEntry[key] or copies)
            -- Vanilla grants one layer for the whole inventory on entry, then one per pickup.
            extra = copies + math.max(0, entering - 1)
        end
        state.mantles[key] = copies
        if extra > 0 then player:GetEffects():AddCollectibleEffect(holyMantle, true, extra) end
    end

    mod:AddCallback(cb.MC_POST_PEFFECT_UPDATE, stackMantles)

    local function preventBlastDamage(player, flags, source)
        if flags & explosion == 0 then return end
        if player:HasCollectible(C.COLLECTIBLE_PYROMANIAC) then
            player:GetData().JustWin3PyroDamageFrame = game:GetFrameCount()
            if player:GetHearts() < player:GetEffectiveMaxHearts() then
                player:AddHearts(2)
            else
                player:AddSoulHearts(2)
            end
            return false
        end
        if isOwnBlast(player, source.Entity) then
            if player:HasCollectible(C.COLLECTIBLE_IPECAC) and not player:HasEntityFlags(knockback) then
                player:AddEntityFlags(knockback)
                player:GetData().JustWin3ExplosionProtection = game:GetFrameCount()
            end
            return false
        end
    end

    local beforeMantle = REPENTOGON and cb.MC_PRE_PLAYER_TAKE_DMG
    if beforeMantle then
        mod:AddCallback(beforeMantle, function(_, player, amount, flags, source)
            if amount > 0 and flags & (damage.DAMAGE_FAKE | payment) == 0 then
                return preventBlastDamage(player, flags, source)
            end
        end)
    else
        -- The stock engine heals Pyromaniac before Lua's ordinary damage callback. Observe
        -- its standard explosion effects and top up the native half-heart on the same frame.
        mod:AddCallback(cb.MC_POST_EFFECT_INIT, function(_, effect)
            pendingExplosions[#pendingExplosions + 1] = EntityPtr(effect)
        end, EffectVariant.BOMB_EXPLOSION)
        mod:AddCallback(cb.MC_POST_UPDATE, function()
            local frame = game:GetFrameCount()
            for index = 0, game:GetNumPlayers() - 1 do
                local player = Isaac.GetPlayer(index)
                local data = player:GetData()
                if player:HasCollectible(C.COLLECTIBLE_PYROMANIAC) and not player:IsDead() then
                    local red, maxRed = player:GetHearts(), player:GetEffectiveMaxHearts()
                    local before = data.JustWin3PyroRed or red
                    local hits = 0
                    if data.JustWin3PyroDamageFrame ~= frame then
                        for _, pointer in ipairs(pendingExplosions) do
                            local ref = pointer.Ref
                            local effect = ref and ref:ToEffect()
                            if effect then
                                local radius = 75 * math.max(0.25, effect.Scale)
                                if player.Position:DistanceSquared(effect.Position) <= radius * radius then hits = hits + 1 end
                            end
                        end
                    end
                    if hits > 0 then
                        local redHits = math.min(hits, math.ceil(math.max(0, maxRed - before) / 2))
                        local topUp = math.min(maxRed, before + 2 * redHits) - red
                        if topUp > 0 then player:AddHearts(topUp) end
                        if hits > redHits then player:AddSoulHearts(2 * (hits - redHits)) end
                    end
                    data.JustWin3PyroRed = player:GetHearts()
                else
                    data.JustWin3PyroRed = nil
                end
            end
            pendingExplosions = {}
        end)
    end

    mod:AddCallback(cb.MC_ENTITY_TAKE_DMG, function(_, entity, amount, flags, source, countdown)
        if amount <= 0 or flags & (damage.DAMAGE_FAKE | payment) ~= 0 then return end
        local player = entity:ToPlayer()
        local data = player:GetData()
        if data.JustWin3ReplacingDamage then return end
        if not beforeMantle and preventBlastDamage(player, flags, source) == false then return false end
        -- The Mausoleum entrance advances only when its original damage payment succeeds.
        if flags & fleshDoorPayment == fleshDoorPayment or not player:HasCollectible(C.COLLECTIBLE_WAFER) then return end

        if player:GetCollectibleRNG(C.COLLECTIBLE_WAFER):RandomFloat() < 0.5 then
            player:SetMinDamageCooldown(30)
            return false
        end
        if amount <= 1 then return end
        data.JustWin3ReplacingDamage = true
        player:TakeDamage(1, flags | damage.DAMAGE_NO_MODIFIERS, source, countdown)
        data.JustWin3ReplacingDamage = nil
        return false
    end, EntityType.ENTITY_PLAYER)

    mod:AddCallback(cb.MC_POST_PEFFECT_UPDATE, function(_, player)
        local data = player:GetData()
        if data.JustWin3ExplosionProtection and game:GetFrameCount() > data.JustWin3ExplosionProtection then
            player:ClearEntityFlags(knockback)
            data.JustWin3ExplosionProtection = nil
        end
    end)

    -- Native Psy Fly can still block on contact during cooldown. Keep it pursuing hostile shots.
    mod:AddCallback(cb.MC_FAMILIAR_UPDATE, function(_, fly)
        local player = fly.Player
        if not player or not player:HasCollectible(C.COLLECTIBLE_PSY_FLY) then return end
        local closest, bestDistance
        for _, entity in ipairs(Isaac.FindInRadius(player.Position, 105, EntityPartition.BULLET)) do
            local projectile = entity:ToProjectile()
            if projectile and projectile.ProjectileFlags & ProjectileFlags.CANT_HIT_PLAYER == 0 then
                local offset = projectile.Position - fly.Position
                local distance = offset:LengthSquared()
                if not bestDistance or distance < bestDistance then
                    closest, bestDistance = offset, distance
                end
            end
        end
        if closest then fly.Velocity = closest:Resized(math.min(16, math.sqrt(bestDistance))) end
    end, FamiliarVariant.PSY_FLY)
end
