local function enum()
    local nextValue = 0
    return setmetatable({}, { __index = function(table, key)
        nextValue = nextValue + 1
        rawset(table, key, nextValue)
        return nextValue
    end })
end

CollectibleType, WeaponType, EffectVariant, PlayerType = enum(), enum(), enum(), enum()
EntityType, EntityFlag, EntityPartition, LaserVariant, TearVariant, ModCallbacks = enum(), enum(), enum(), enum(), enum(), enum()
TearFlags = { TEAR_GLOW = 1, TEAR_FETUS = 2, TEAR_EXPLOSIVE = 4, TEAR_KNOCKBACK = 8,
    TEAR_HOMING = 16, TEAR_SPECTRAL = 32, TEAR_PIERCING = 64, TEAR_FETUS_KNIFE = 128,
    TEAR_FETUS_TECH = 256, TEAR_FETUS_TECHX = 512, TEAR_FETUS_BOMBER = 1024, TEAR_FETUS_SWORD = 2048 }

local vector = {}
vector.__index = vector
local function makeVector(x, y) return setmetatable({ X = x, Y = y }, vector) end
function vector.__add(a, b) return makeVector(a.X + b.X, a.Y + b.Y) end
function vector.__sub(a, b) return makeVector(a.X - b.X, a.Y - b.Y) end
function vector.__mul(a, b) return makeVector(a.X * b, a.Y * b) end
function vector:LengthSquared() return self.X ^ 2 + self.Y ^ 2 end
function vector:Length() return math.sqrt(self:LengthSquared()) end
function vector:DistanceSquared(other) return (self - other):LengthSquared() end
function vector:Normalized() return self * (1 / self:Length()) end
function vector:Resized(length) return self:LengthSquared() > 0 and self:Normalized() * length or self end
function vector:GetAngleDegrees() return math.deg(math.atan(self.Y, self.X)) end
function vector:Rotated(angle)
    local radius = math.rad(angle)
    return makeVector(self.X * math.cos(radius) - self.Y * math.sin(radius), self.X * math.sin(radius) + self.Y * math.cos(radius))
end
Vector = setmetatable({ Zero = makeVector(0, 0) }, { __call = function(_, x, y) return makeVector(x, y) end })
Options = { ChargeBars = true }
RenderMode = enum()

local checks = 0
local function eq(actual, expected, description)
    checks = checks + 1
    assert(actual == expected, ('%s: expected %s, got %s'):format(description, tostring(expected), tostring(actual)))
end

local function entity(fields)
    fields.data = {}
    fields.GetData = function(self) return self.data end
    fields.Remove = function(self) self.removed = true end
    fields.AddTearFlags = function(self, flags) self.TearFlags = self.TearFlags | flags end
    fields.ClearTearFlags = function(self, flags) self.TearFlags = self.TearFlags & ~flags end
    fields.HasTearFlags = function(self, flags) return self.TearFlags & flags == flags end
    return fields
end

local items, callbacks, tears, beams, enemies, bars = {}, {}, {}, {}, {}, {}
local C, T, E, M = CollectibleType, TearFlags, EffectVariant, ModCallbacks
local aim = Vector.Zero
local controllerAim = {}
local primaryWeapon = WeaponType.WEAPON_TEARS
local frame = 0
local renderMode = RenderMode.RENDER_NORMAL
local room = {
    GetRenderMode = function() return renderMode end,
    GetRenderScrollOffset = function() return Vector.Zero end,
}
local game = { GetFrameCount = function() return frame end, GetNumPlayers = function() return 1 end,
    GetRoom = function() return room end }
local mod = { AddCallback = function(_, callback, handler, param)
    callbacks[callback] = callbacks[callback] or {}
    table.insert(callbacks[callback], { handler, param })
end }
local function emit(callback, first, ...)
    local result
    for _, entry in ipairs(callbacks[callback] or {}) do
        if not entry[2] or entry[2] == first.Variant then result = entry[1](mod, first, ...) end
    end
    return result
end

local player = entity({ Type = EntityType.ENTITY_PLAYER, Position = Vector.Zero, PositionOffset = Vector.Zero,
    Visible = true, Damage = 8, ControllerIndex = 0,
    MaxFireDelay = 2, TearRange = 200, ShotSpeed = 1, TearFlags = 0, hash = 4757 })
function player:ToPlayer() return self end
function player:GetCollectibleNum(id) return items[id] or 0 end
function player:HasCollectible(id) return self:GetCollectibleNum(id) > 0 end
function player:HasWeaponType(kind) return kind == primaryWeapon end
function player:GetPlayerType() return self.kind or PlayerType.PLAYER_ISAAC end
function player:GetShootingInput() return controllerAim[self.ControllerIndex] or aim end
function player:CanShoot() return not self.blindfolded end
function player:AreControlsEnabled() return not self.controlsDisabled end
function player:IsDead() return self.dead == true end
function player:IsCoopGhost() return self.coopGhost == true end
function player:GetTearMovementInheritance() return Vector.Zero end

local function newTear(flags, damage)
    local tear = entity({ Type = EntityType.ENTITY_TEAR, SpawnerEntity = player, TearFlags = flags,
        CollisionDamage = damage, Position = Vector.Zero, Velocity = Vector(10, 0), Height = -20, Scale = 1, Size = 8 })
    tear.ToTear = function(self) return self end
    tear.SetKnockbackMultiplier = function(self, value) self.knockback = value end
    tear.ChangeVariant = function(self, value) self.Variant = value end
    return tear
end

function player:FireTear(position, velocity)
    local tear = newTear(self.TearFlags, self.Damage)
    tear.Position, tear.Velocity = position, velocity
    emit(M.MC_POST_FIRE_TEAR, tear)
    table.insert(tears, tear)
    return tear
end

function GetPtrHash(object) return object.hash end
function EntityRef(object) return { Entity = object } end
Isaac = { GetPlayer = function() return player end,
    FindInRadius = function() return enemies end, WorldToScreen = function(position) return position end }
function Sprite()
    return {
        Load = function(self, path) self.path = path end,
        SetFrame = function(self, animation, index) self.animation, self.index = animation, index end,
        Render = function(self, position)
            bars[#bars + 1] = { path = self.path, animation = self.animation, index = self.index, position = position }
        end,
    }
end
EntityLaser = { ShootAngle = function(variant, position, angle, timeout, offset, owner)
    local beam = entity({ Type = EntityType.ENTITY_LASER, Variant = variant, SubType = 0,
        Position = position, Angle = angle, Timeout = timeout, Offset = offset, SpawnerEntity = owner })
    table.insert(beams, beam)
    return beam
end }

dofile('mods/just-win3/content/scripts/weapons.lua')(mod, game)

local enemy = { Type = EntityType.ENTITY_GAPER, Position = Vector(36, 0), Size = 10, HitPoints = 100, damage = {} }
function enemy:IsActiveEnemy() return true end
function enemy:IsVulnerableEnemy() return true end
function enemy:HasEntityFlags() return false end
function enemy:TakeDamage(amount, flags, source, counter, extra)
    local result = emit(M.MC_ENTITY_TAKE_DMG, self, amount, flags, source, counter, extra)
    if result == false then return end
    if type(result) == 'table' then amount = result.Damage end
    self.HitPoints = self.HitPoints - amount
    self.lastSource, self.lastCounter = source, counter
    table.insert(self.damage, amount)
end
enemies[1] = enemy

items[C.COLLECTIBLE_GODHEAD] = 1
items[C.COLLECTIBLE_IPECAC] = 1
local tear = newTear(T.TEAR_GLOW | T.TEAR_HOMING | T.TEAR_EXPLOSIVE | T.TEAR_KNOCKBACK, player.Damage)
emit(M.MC_POST_FIRE_TEAR, tear)
eq(tear:HasTearFlags(T.TEAR_GLOW), true, 'native aura remains enabled')
eq(tear:HasTearFlags(T.TEAR_HOMING | T.TEAR_EXPLOSIVE), true, 'homing and explosive tear effects retained')
eq(tear.knockback, 0, 'Ipecac has no knockback')
eq(tear.FallingSpeed, 1, 'Ipecac travels its configured range')
eq(tear.FallingAcceleration, 0, 'Ipecac no longer arcs')
eq(tear.data.JustWin3BlastOwner, player.hash, 'Ipecac source identifies blast owner')
emit(M.MC_POST_TEAR_UPDATE, tear)
eq(enemy.HitPoints, 100, 'the tear update does not add a second aura damage source')
enemy:TakeDamage(2, 0, EntityRef(tear), 30)
eq(enemy.HitPoints, 92, 'the native aura tick deals 100% damage at the outer part of the halo')
eq(#enemy.damage, 1, 'the flat damage is replaced exactly once')
eq(enemy.lastSource.Entity, tear, 'the aura remains attributed to the Godhead tear')
eq(enemy.lastCounter, 30, 'the aura preserves its native damage countdown')
player.Damage = 5
enemy:TakeDamage(2, 0, EntityRef(tear), 30)
eq(enemy.damage[2], 5, 'aura uses the current player damage')
enemy.Position = Vector(12, 0)
enemy:TakeDamage(2, 0, EntityRef(tear), 30)
eq(enemy.damage[3], 2, 'a direct hit for exactly two damage keeps its own damage')
enemy.Position = Vector(43, 0)
enemy:TakeDamage(2, 0, EntityRef(tear), 30)
eq(enemy.damage[4], 2, 'tear damage beyond the native aura remains unchanged')
enemy.Position = Vector(36, 0)
local unlitTear = newTear(0, 2)
enemy:TakeDamage(2, 0, EntityRef(unlitTear), 30)
eq(enemy.damage[5], 2, 'damage from a nonglowing tear remains unchanged')
REPENTOGON = true
enemy:TakeDamage(2, 0, EntityRef(player), 30, EntityRef(tear))
enemy:TakeDamage(1.6, 0, EntityRef(tear), 30)
REPENTOGON = nil
eq(enemy.damage[6], 5, 'the extended callback can replace damage from its extra source')
eq(enemy.damage[7], 4, 'an in-place aura update preserves native co-op damage scaling')

items[C.COLLECTIBLE_MOMS_KNIFE] = 1
local knife = entity({ Type = EntityType.ENTITY_KNIFE, Variant = 0, SpawnerEntity = player })
enemy:TakeDamage(9, 0, EntityRef(knife), 30)
eq(enemy.damage[8], 30, 'knife damage is always six times player damage')
eq(#enemy.damage, 8, 'knife replaces the original native hit')

items[C.COLLECTIBLE_DR_FETUS] = 1
local bomb = entity({ Type = EntityType.ENTITY_BOMB, IsFetus = true, SpawnerEntity = player, TearFlags = 0,
    Position = Vector.Zero, Velocity = Vector(0, 4) })
emit(M.MC_POST_BOMB_UPDATE, bomb)
eq(bomb:HasTearFlags(T.TEAR_HOMING), true, 'Dr. Fetus bomb homes')
eq(bomb.Velocity.X > 0, true, 'Dr. Fetus bomb steers toward nearby enemies')
eq(bomb.data.JustWin3OwnBlast, true, 'Dr. Fetus bomb is marked for immunity')
items[C.COLLECTIBLE_EPIC_FETUS] = 1
local rocket = entity({ Type = EntityType.ENTITY_EFFECT, Variant = E.ROCKET, SpawnerEntity = player, Position = Vector.Zero })
emit(M.MC_POST_EFFECT_UPDATE, rocket)
eq(rocket.Position.X > 0, true, 'Epic Fetus homes toward an enemy')
eq(rocket.data.JustWin3BlastOwner, player.hash, 'Epic Fetus rocket identifies blast owner')

items[C.COLLECTIBLE_TECH_X] = 1
local ring = entity({ SubType = 2, Radius = 15, CollisionDamage = 1.25, SpawnerEntity = player })
emit(M.MC_POST_LASER_UPDATE, ring)
eq(ring.Radius, 60, 'an early Tech X release uses the maximum radius')
eq(ring.CollisionDamage, 5, 'an early Tech X release hits at full power')
emit(M.MC_POST_LASER_UPDATE, ring)
eq(ring.CollisionDamage, 5, 'a ring is upgraded once')

items[C.COLLECTIBLE_REVELATION] = 1
player.MaxFireDelay = 2
aim = Vector(1, 0)
for tick = 0, 2 do frame = tick; emit(M.MC_POST_PEFFECT_UPDATE, player) end
eq(#beams, 0, 'Revelation waits for release')
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(bars[1].path, 'gfx/chargebar.anm2', 'Revelation draws a separate charge bar')
eq(bars[1].animation, 'Charging', 'Revelation shows charging before the beam can fire')
eq(bars[1].index, 66, 'two frames of a three-frame charge show 66 percent')
player.MaxFireDelay = 5
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(bars[2].index, 33, 'Revelation bar follows the current fire delay')
player.MaxFireDelay = 2
renderMode = RenderMode.RENDER_WATER_REFLECT
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(#bars, 2, 'Revelation bar does not show in water reflections')
renderMode = RenderMode.RENDER_NORMAL
Options.ChargeBars = false
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(#bars, 2, 'Revelation bar respects the Charge Bars setting')
Options.ChargeBars = true
frame = 3
emit(M.MC_POST_PEFFECT_UPDATE, player)
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(bars[3].animation, 'Charged', 'Revelation bar shows ready at the firing threshold')
frame, aim = 4, Vector.Zero
emit(M.MC_POST_PEFFECT_UPDATE, player)
eq(#beams, 1, 'Revelation charges for one shot interval')
eq(beams[1].CollisionDamage, 5, 'holy beam uses current damage')
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(#bars, 3, 'Revelation bar is gone after releasing the beam')
emit(M.MC_POST_LASER_UPDATE, beams[1])
eq(beams[1].removed, nil, 'new Revelation beam survives the native beam filter')

frame, aim = 5, Vector(1, 0)
emit(M.MC_POST_PEFFECT_UPDATE, player)
frame, aim = 6, Vector.Zero
emit(M.MC_POST_PEFFECT_UPDATE, player)
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(#beams, 1, 'releasing Revelation before the bar is ready does not fire')
eq(#bars, 3, 'releasing an incomplete Revelation charge clears the bar')

items[C.COLLECTIBLE_C_SECTION] = 1
player.MaxFireDelay = 0.5
aim = Vector(1, 0)
for tick = 7, 36 do frame = tick; emit(M.MC_POST_PEFFECT_UPDATE, player) end
eq(#tears, 20, 'C Section rises above 15 shots per second')
eq(tears[1].Variant, TearVariant.FETUS, 'C Section fires immediately on press')
eq(tears[1].CollisionDamage, 5, 'fetus uses 100% player damage')
eq(tears[1]:HasTearFlags(T.TEAR_FETUS_KNIFE | T.TEAR_FETUS_TECHX), true, 'fetus retains matching weapon attachments')
local native = newTear(T.TEAR_FETUS, 3.75)
emit(M.MC_POST_FIRE_TEAR, native)
eq(native.removed, true, 'native main-weapon fetus does not duplicate the upgraded shot')

primaryWeapon = WeaponType.WEAPON_BRIMSTONE
local synergy = newTear(T.TEAR_FETUS, 3.75)
emit(M.MC_POST_FIRE_TEAR, synergy)
eq(synergy.removed, nil, 'native alternate weapon synergy survives')
eq(synergy.CollisionDamage, 5, 'native synergy fetus damage is upgraded')

emit(M.MC_POST_NEW_ROOM)
primaryWeapon, aim = WeaponType.WEAPON_TEARS, Vector(-1, 0)
player.kind, player.blindfolded, player.ControllerIndex = PlayerType.PLAYER_LILITH, true, 2
player.MaxFireDelay = 2
controllerAim[2] = Vector(0, 0.8)
local beamCount, tearCount, barCount = #beams, #tears, #bars
local function advancePlayerFrames(count)
    for _ = 1, count do
        frame = frame + 1
        emit(M.MC_POST_PEFFECT_UPDATE, player)
    end
end

advancePlayerFrames(4)
eq(#beams, beamCount, 'blindfolded Revelation waits for release')
emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
eq(#bars, barCount + 1, 'blindfolded Lilith shows the Revelation charge bar')
eq(bars[#bars].animation, 'Charged', 'shooting input charges Revelation on the blindfolded player')
controllerAim[2] = Vector.Zero
advancePlayerFrames(1)
eq(#beams, beamCount + 1, 'blindfolded Lilith fires Revelation on release')
local lilithBeam = beams[#beams]
eq(lilithBeam.Variant, LaserVariant.LIGHT_BEAM, 'the blindfolded release fires a light beam')
eq(lilithBeam.Angle, 90, "the beam follows Lilith's controller direction")
eq(lilithBeam.CollisionDamage, player.Damage, "the light beam uses Lilith's current damage")
eq(#tears, tearCount, 'Revelation input does not let blindfolded Lilith fire C Section tears')

for _, inactiveState in ipairs({ 'controlsDisabled', 'dead', 'coopGhost' }) do
    controllerAim[2] = Vector(0, 0.8)
    advancePlayerFrames(4)
    player[inactiveState] = true
    advancePlayerFrames(1)
    barCount = #bars
    emit(M.MC_POST_PLAYER_RENDER, player, Vector.Zero)
    eq(#bars, barCount, 'Revelation clears its charge when ' .. inactiveState)
    controllerAim[2] = Vector.Zero
    advancePlayerFrames(1)
    eq(#beams, beamCount + 1, 'Revelation does not fire on release when ' .. inactiveState)
    player[inactiveState] = nil
    advancePlayerFrames(1)
    eq(#beams, beamCount + 1, 'Revelation does not fire a stale charge after ' .. inactiveState)
end
eq(#tears, tearCount, 'inactive Lilith never fires C Section tears')

print(('Just Win 3 weapons: %d checks passed'):format(checks))
