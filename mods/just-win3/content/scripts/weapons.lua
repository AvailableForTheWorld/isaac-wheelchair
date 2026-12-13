local C = CollectibleType
local T = TearFlags
local W = WeaponType
local E = EffectVariant
local fetusAttachments = {
    [C.COLLECTIBLE_MOMS_KNIFE] = T.TEAR_FETUS_KNIFE,
    [C.COLLECTIBLE_TECHNOLOGY] = T.TEAR_FETUS_TECH,
    [C.COLLECTIBLE_TECH_X] = T.TEAR_FETUS_TECHX,
    [C.COLLECTIBLE_DR_FETUS] = T.TEAR_FETUS_BOMBER,
    [C.COLLECTIBLE_SPIRIT_SWORD] = T.TEAR_FETUS_SWORD,
}

local function getPlayer(entity, remaining)
    if not entity or remaining == 0 then return nil end
    if entity.Type == EntityType.ENTITY_PLAYER then return entity:ToPlayer() end
    if entity.Type == EntityType.ENTITY_FAMILIAR then return entity:ToFamiliar().Player end
    return getPlayer(entity.SpawnerEntity, remaining - 1) or getPlayer(entity.Parent, remaining - 1)
end

local function isEnemy(entity)
    return entity:IsActiveEnemy(false) and entity:IsVulnerableEnemy()
        and not entity:HasEntityFlags(EntityFlag.FLAG_FRIENDLY)
end

local function nearestEnemy(position, radius)
    local nearest, best = nil, radius * radius
    for _, enemy in ipairs(Isaac.FindInRadius(position, radius, EntityPartition.ENEMY)) do
        local distance = enemy.Position:DistanceSquared(position)
        if distance < best and isEnemy(enemy) then nearest, best = enemy, distance end
    end
    return nearest
end

local function godheadAuraOwner(tear, victim)
    if not tear:HasTearFlags(T.TEAR_GLOW) then return end
    -- Native aura ticks occur outside the tear's contact hitbox, up to four tear radii.
    local distance = victim.Position:DistanceSquared(tear.Position)
    local contactRadius = victim.Size + tear.Size
    local auraRadius = victim.Size + 4 * tear.Size
    if distance <= contactRadius ^ 2 or distance >= auraRadius ^ 2 then return end
    local player = getPlayer(tear, 4)
    if player and player:HasCollectible(C.COLLECTIBLE_GODHEAD) then return player end
end

local function shotInterval(player)
    return math.max(0.1, 1 + player.MaxFireDelay)
end

local function revelationProgress(state, player, frame)
    local elapsed = frame - state.revelationStart
    return math.max(0, math.min(1, elapsed / math.ceil(shotInterval(player))))
end

local function markBlast(entity, player)
    local data = entity:GetData()
    data.JustWin3OwnBlast = true
    data.JustWin3BlastOwner = GetPtrHash(player)
end

local function usesDiamondFiring(player)
    return (player:HasWeaponType(W.WEAPON_TEARS) or player:HasWeaponType(W.WEAPON_FETUS))
        and not player:HasWeaponType(W.WEAPON_BRIMSTONE)
        and not player:HasWeaponType(W.WEAPON_LUDOVICO_TECHNIQUE)
        and not player:HasCollectible(C.COLLECTIBLE_MARKED)
        and not player:HasCollectible(C.COLLECTIBLE_ANTI_GRAVITY)
end

local function playerShot(tear)
    local source = tear.SpawnerEntity or tear.Parent
    return source and source.Type == EntityType.ENTITY_PLAYER
end

local function fetusShotCount(player)
    local triple = player:GetCollectibleNum(C.COLLECTIBLE_INNER_EYE)
    local quad = player:GetCollectibleNum(C.COLLECTIBLE_MUTANT_SPIDER)
    local double = player:GetCollectibleNum(C.COLLECTIBLE_20_20)
    if triple + quad > 0 then double = math.max(0, double - 1) end
    local keeper = player:GetPlayerType() == PlayerType.PLAYER_KEEPER
    local taintedKeeper = player:GetPlayerType() == PlayerType.PLAYER_KEEPER_B
    local count = 1 + double + (triple > 0 and triple + 1 or 0) + (quad > 0 and 2 * quad + 1 or 0)
    return math.min(16, math.max(count, keeper and 3 or taintedKeeper and 4 or 1))
end

return function(mod, game)
    local revelationBar
    local firingFetus, firingRevelation = false, false
    local replacingDamage = false

    local function configureTear(tear, fromWeapon)
        local data = tear:GetData()
        if data.JustWin3TearConfigured then return end
        local player = getPlayer(tear, 4)
        if not player then return end
        local fetus = tear:HasTearFlags(T.TEAR_FETUS)
        if fetus and player:HasCollectible(C.COLLECTIBLE_C_SECTION) then
            if not firingFetus and (fromWeapon or tear.FrameCount <= 1) and playerShot(tear) and usesDiamondFiring(player) then
                tear.CollisionDamage = 0
                data.JustWin3TearConfigured = true
                tear:Remove()
                return
            end
            -- Native fetus hit properties have already applied the 0.75 multiplier.
            if not firingFetus then tear.CollisionDamage = tear.CollisionDamage / 0.75 end
        end
        if player:HasCollectible(C.COLLECTIBLE_IPECAC) and tear:HasTearFlags(T.TEAR_EXPLOSIVE) then
            markBlast(tear, player)
            tear:ClearTearFlags(T.TEAR_KNOCKBACK)
            tear:SetKnockbackMultiplier(0)
            if not fetus then
                local travelFrames = math.max(1, player.TearRange / math.max(1, tear.Velocity:Length()))
                tear.FallingSpeed = math.max(0.05, -tear.Height / travelFrames)
                tear.FallingAcceleration = 0
            end
        end
        -- Some native weapon paths attach their variant and flags after the fire event.
        if not fromWeapon or fetus or data.JustWin3OwnBlast then
            data.JustWin3TearConfigured = true
        end
    end

    local function onBombUpdate(_, bomb)
        if not bomb.IsFetus then return end
        local player = getPlayer(bomb, 4)
        if not player or not player:HasCollectible(C.COLLECTIBLE_DR_FETUS) then return end
        markBlast(bomb, player)
        -- The native fuse and bomb variant are retained, including any other bomb modifiers.
        bomb:AddTearFlags(T.TEAR_HOMING)
        local target = nearestEnemy(bomb.Position, 115)
        if target then
            local offset = target.Position - bomb.Position
            local velocity = offset:Resized(math.min(offset:Length(), math.max(3, bomb.Velocity:Length())))
            bomb.Velocity = bomb.Velocity * 0.75 + velocity * 0.25
        end
    end

    local function onEpicUpdate(_, effect)
        local player = getPlayer(effect, 4)
        if not player or not player:HasCollectible(C.COLLECTIBLE_EPIC_FETUS) then return end
        markBlast(effect, player)
        if effect.Variant == E.TARGET then
            local target = nearestEnemy(effect.Position, 115)
            if target then effect.Position = effect.Position + (target.Position - effect.Position) * 0.28 end
        else
            local target = nearestEnemy(effect.Position, 125)
            if target then
                local targetPosition = effect.Variant == E.SMALL_ROCKET and effect.TargetPosition or effect.Position
                local position = targetPosition + (target.Position - targetPosition) * 0.45
                effect.TargetPosition = position
                effect.Position = position
            end
        end
    end

    local function onWeaponDamage(_, victim, amount, flags, source, cooldown, extra)
        if replacingDamage or not source or victim.Type == EntityType.ENTITY_PLAYER then return end
        local weapon = extra and extra.Entity or source.Entity
        if not weapon then return end

        local damage
        if weapon.Type == EntityType.ENTITY_KNIFE and weapon.Variant == 0 then
            local player = getPlayer(weapon, 4)
            if not player or not player:HasCollectible(C.COLLECTIBLE_MOMS_KNIFE) then return end
            damage = player.Damage * 6
            if math.abs(damage - amount) < 0.0001 then return end
            if REPENTOGON then return { Damage = damage } end
        elseif weapon.Type == EntityType.ENTITY_TEAR and flags == 0 and cooldown == 30 then
            local player = godheadAuraOwner(weapon:ToTear(), victim)
            if not player or math.abs(player.Damage - 2) < 0.0001 then return end
            damage = player.Damage
            -- A native tick starts at 2. An in-place replacement keeps any engine scaling already applied.
            if REPENTOGON then return { Damage = amount * damage / 2 } end
        else
            return
        end

        replacingDamage = true
        victim:TakeDamage(damage, flags, source, cooldown)
        replacingDamage = false
        return false
    end

    local function onLaserUpdate(_, beam)
        local data = beam:GetData()
        if data.JustWin3LaserConfigured or firingRevelation then return end
        if beam.Variant == LaserVariant.LIGHT_BEAM then
            local source = beam.SpawnerEntity or beam.Parent
            if source and source.Type == EntityType.ENTITY_PLAYER and source:ToPlayer():HasCollectible(C.COLLECTIBLE_REVELATION) then
                beam:Remove()
            end
        elseif beam.SubType == 2 then
            if beam.Radius <= 0 then return end
            local source = beam.SpawnerEntity or beam.Parent
            local owner = getPlayer(beam, 4)
            if owner and owner:HasCollectible(C.COLLECTIBLE_TECH_X) and source
                and (source.Type == EntityType.ENTITY_PLAYER or source.Type == EntityType.ENTITY_FAMILIAR) then
                -- Vanilla already permits release after one firing interval. Its charge
                -- ratio maps 15-60 units of radius to a 25%-100% damage multiplier.
                local charge = math.max(0, math.min(1, (beam.Radius - 15) / 45))
                beam.CollisionDamage = beam.CollisionDamage / (0.25 + 0.75 * charge)
                beam.Radius = math.max(60, beam.Radius)
            end
        end
        data.JustWin3LaserConfigured = true
    end

    local function fireFetuses(player, direction)
        local count = fetusShotCount(player)
        local params = player.GetMultiShotPositionVelocity and player:GetMultiShotParams(W.WEAPON_TEARS)
        local flags = T.TEAR_FETUS | T.TEAR_HOMING | T.TEAR_SPECTRAL | T.TEAR_PIERCING
        for item, effect in pairs(fetusAttachments) do
            if player:HasCollectible(item) then flags = flags | effect end
        end
        firingFetus = true
        for index = 0, count - 1 do
            local shot = params and player:GetMultiShotPositionVelocity(index, W.WEAPON_TEARS, direction, player.ShotSpeed, params)
            local velocity = shot and shot.Velocity or direction:Rotated((index - (count - 1) / 2) * 9) * (player.ShotSpeed * 10)
            local position = player.Position + (shot and shot.Position or direction * 4)
            local tear = player:FireTear(position, velocity + player:GetTearMovementInheritance(direction))
            if tear then
                if tear:HasTearFlags(T.TEAR_FETUS) then tear.CollisionDamage = tear.CollisionDamage / 0.75 end
                tear:ChangeVariant(TearVariant.FETUS)
                tear:AddTearFlags(flags)
                tear.FallingSpeed, tear.FallingAcceleration = 0, 0
                tear:GetData().JustWin3TearConfigured = true
            end
        end
        firingFetus = false
    end

    local function updateFiring(_, player)
        local data = player:GetData()
        local fetus = player:HasCollectible(C.COLLECTIBLE_C_SECTION) and usesDiamondFiring(player)
        local revelation = player:HasCollectible(C.COLLECTIBLE_REVELATION)
        local state = data.JustWin3Firing
        if not fetus and not revelation then data.JustWin3Firing = nil return end
        if not state then state = {}; data.JustWin3Firing = state end

        local frame = game:GetFrameCount()
        local canAim = player:AreControlsEnabled() and not player:IsDead() and not player:IsCoopGhost()
            and not data.JustWin3MegaBlast
        -- A blindfold disables the player's tears, but Revelation still charges from their aim.
        local canFireFetus = canAim and fetus and player:CanShoot()
        local aim = canAim and (revelation or canFireFetus) and player:GetShootingInput() or Vector.Zero
        local shooting = aim:LengthSquared() > 0.01
        local interval = shotInterval(player)
        if canFireFetus and shooting then
            if not state.fetusHeld then state.nextFetus = math.max(frame, state.nextFetus or frame) end
            while state.nextFetus <= frame do
                fireFetuses(player, aim:Normalized())
                state.nextFetus = state.nextFetus + interval
            end
        elseif not fetus then
            state.nextFetus = nil
        end
        state.fetusHeld = canFireFetus and shooting

        if not revelation or not canAim then
            state.revelationStart = nil
        elseif shooting then
            state.revelationStart = state.revelationStart or frame
            state.revelationAim = aim
        elseif state.revelationStart then
            if revelationProgress(state, player, frame) == 1 then
                firingRevelation = true
                local beam = EntityLaser.ShootAngle(LaserVariant.LIGHT_BEAM, player.Position,
                    state.revelationAim:GetAngleDegrees(), 30, Vector(0, -20), player)
                if beam then
                    beam.CollisionDamage = player.Damage
                    beam.TearFlags = player.TearFlags
                    beam:GetData().JustWin3LaserConfigured = true
                end
                firingRevelation = false
            end
            state.revelationStart = nil
        end
    end

    local function renderRevelation(_, player, offset)
        if not player.Visible or not Options.ChargeBars then return end
        local state = player:GetData().JustWin3Firing
        if not state or not state.revelationStart or not player:HasCollectible(C.COLLECTIBLE_REVELATION) then return end

        local room = game:GetRoom()
        local renderMode = room:GetRenderMode()
        if renderMode ~= RenderMode.RENDER_NORMAL and renderMode ~= RenderMode.RENDER_WATER_ABOVE then return end

        if not revelationBar then
            revelationBar = Sprite()
            revelationBar:Load("gfx/chargebar.anm2", true)
        end

        local frame = game:GetFrameCount()
        local progress = revelationProgress(state, player, frame)
        if progress == 1 then
            revelationBar:SetFrame("Charged", frame % 6)
        else
            revelationBar:SetFrame("Charging", math.floor(progress * 100))
        end

        -- Place this on the opposite side from the ordinary weapon charge bar.
        local position = Isaac.WorldToScreen(player.Position) + offset - room:GetRenderScrollOffset()
        revelationBar:Render(position + player.PositionOffset + Vector(-18, -22))
    end

    local function resetFiring()
        for index = 0, game:GetNumPlayers() - 1 do
            Isaac.GetPlayer(index):GetData().JustWin3Firing = nil
        end
    end

    mod:AddCallback(ModCallbacks.MC_POST_FIRE_TEAR, function(_, tear) configureTear(tear, true) end)
    mod:AddCallback(ModCallbacks.MC_POST_TEAR_UPDATE, function(_, tear) configureTear(tear, false) end)
    mod:AddCallback(ModCallbacks.MC_POST_BOMB_UPDATE, onBombUpdate)
    mod:AddCallback(ModCallbacks.MC_POST_EFFECT_UPDATE, onEpicUpdate, E.TARGET)
    mod:AddCallback(ModCallbacks.MC_POST_EFFECT_UPDATE, onEpicUpdate, E.ROCKET)
    mod:AddCallback(ModCallbacks.MC_POST_EFFECT_UPDATE, onEpicUpdate, E.SMALL_ROCKET)
    mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, onWeaponDamage)
    mod:AddCallback(ModCallbacks.MC_POST_LASER_UPDATE, onLaserUpdate)
    mod:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, updateFiring)
    mod:AddCallback(ModCallbacks.MC_POST_PLAYER_RENDER, renderRevelation)
    mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, resetFiring)
end
