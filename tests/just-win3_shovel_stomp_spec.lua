CollectibleType = { COLLECTIBLE_BROKEN_SHOVEL_1 = 550 }
EffectVariant = { MOM_FOOT_STOMP = 29 }
NullItemID = { ID_REVERSE_HIGH_PRIESTESS = 61 }
ModCallbacks = { MC_POST_EFFECT_UPDATE = 55, MC_ENTITY_TAKE_DMG = 11 }
CallbackPriority = { EARLY = -100 }
EntityFlag = { FLAG_FRIENDLY = 1 }
EntityType = { ENTITY_EFFECT = 1000, ENTITY_PLAYER = 1 }
DamageFlag = { DAMAGE_CRUSH = 1 << 24 }

local function position(x, y)
    return { X = x, Y = y, DistanceSquared = function(self, other)
        return (self.X - other.X) ^ 2 + (self.Y - other.Y) ^ 2
    end }
end

local function player(x, y, hasShovel, suppressed, reverseCard)
    return {
        Position = position(x, y),
        HasCollectible = function(_, id) return hasShovel and id == CollectibleType.COLLECTIBLE_BROKEN_SHOVEL_1 end,
        GetEffects = function() return {
            HasCollectibleEffect = function(_, id) return suppressed and id == CollectibleType.COLLECTIBLE_BROKEN_SHOVEL_1 end,
            HasNullEffect = function(_, id) return reverseCard and id == NullItemID.ID_REVERSE_HIGH_PRIESTESS end,
        } end,
    }
end

local function enemy(x, flags)
    flags = flags or {}
    return {
        Position = position(x, 0),
        IsActiveEnemy = function() return not flags.inactive end,
        IsVulnerableEnemy = function() return not flags.invulnerable end,
        IsDead = function() return flags.dead end,
        HasEntityFlags = function(_, flag) return flags.friendly and flag == EntityFlag.FLAG_FRIENDLY end,
    }
end

local stompPosition = position(20, 0)
local function stomp(fields)
    local effect = {
        Type = EntityType.ENTITY_EFFECT,
        Variant = EffectVariant.MOM_FOOT_STOMP,
        SubType = 0,
        FrameCount = 1,
        CollisionDamage = 100,
        Position = stompPosition,
        TargetPosition = stompPosition,
        GetData = function(self) return self.data end,
        data = {},
    }
    for key, value in pairs(fields or {}) do effect[key] = value end
    return effect
end

local holder = player(0, 0, true)
local players = { holder }
local monsters = {}
Isaac = {
    GetPlayer = function(index) return players[index + 1] end,
    GetRoomEntities = function() return monsters end,
}
local game = { GetNumPlayers = function() return #players end }
local update, playerDamage
local mod = {
    AddCallback = function(_, callback, handler, variant)
        assert(callback == ModCallbacks.MC_POST_EFFECT_UPDATE)
        assert(variant == EffectVariant.MOM_FOOT_STOMP)
        update = handler
    end,
    AddPriorityCallback = function(_, callback, priority, handler, entityType)
        assert(callback == ModCallbacks.MC_ENTITY_TAKE_DMG)
        assert(priority == CallbackPriority.EARLY)
        assert(entityType == EntityType.ENTITY_PLAYER, 'enemies should still take native stomp damage')
        playerDamage = handler
    end,
}
dofile('mods/just-win3/content/scripts/shovel-stomp.lua')(mod, game)

local near, far = enemy(35), enemy(58)
monsters = { far, enemy(4, { friendly = true }), enemy(8, { invulnerable = true }),
    enemy(12, { inactive = true }), enemy(16, { dead = true }), near }
local targeted = stomp()
update(mod, targeted)
assert(targeted.Target == near, 'the closest eligible enemy to the shovel holder should receive the stomp')
assert(targeted.TargetPosition == near.Position and targeted.Position == near.Position, 'stomp should begin over the enemy')
assert(targeted.CollisionDamage == 100, 'stomp damage should remain native')
assert(playerDamage(mod, holder, 1, DamageFlag.DAMAGE_CRUSH, { Entity = targeted }) == false,
    'a redirected foot should not hurt nearby players')
assert(playerDamage(mod, holder, 1, 2, { Entity = targeted }) == nil, 'other damage should remain native')
assert(playerDamage(mod, holder, 1, DamageFlag.DAMAGE_CRUSH, {}) == nil, 'other crush sources should remain native')

local function assertUnchanged(effect, message)
    local target = effect.Target
    update(mod, effect)
    assert(effect.Target == target and effect.Position == stompPosition and effect.TargetPosition == stompPosition, message)
end

assertUnchanged(stomp({ CollisionDamage = 300, Target = near }), 'a regular High Priestess stomp should remain native')
assertUnchanged(stomp({ SpawnerEntity = holder }), 'a stomp with a different source should remain native')
assertUnchanged(stomp({ Parent = holder }), 'a stomp with a parent should remain native')
assertUnchanged(stomp({ SubType = 1 }), 'other foot subtypes should remain native')
assertUnchanged(stomp({ FrameCount = 2 }), 'feet already in progress should remain native')

players = { player(0, 0, false) }
assertUnchanged(stomp(), 'a player without the shovel cannot own a shovel stomp')
players = { player(0, 0, true, true) }
assertUnchanged(stomp(), 'the active shovel suppression should remain native')
players = { player(0, 0, true, false, true) }
assertUnchanged(stomp(), 'reversed High Priestess on a shovel holder shares the native marker')
players = { holder, player(25, 0, false, false, true) }
assertUnchanged(stomp(), 'a nearby reversed High Priestess user could be the native source')
players = { holder, player(120, 0, false, false, true) }
local withDistantCardUser = stomp()
update(mod, withDistantCardUser)
assert(withDistantCardUser.Target == near, 'a distant reversed High Priestess user cannot own this foot')

players = { player(-30, 0, true), player(35, 0, true) }
monsters = { enemy(-30), near }
local cooperativeStomp = stomp()
update(mod, cooperativeStomp)
assert(cooperativeStomp.Target == near, 'use the closest plausible shovel holder in co-op')

players = { holder }
local invulnerable = enemy(18, { invulnerable = true })
monsters = { enemy(22, { invulnerable = true }), enemy(8, { friendly = true }), invulnerable }
local temporarilyInvulnerableTarget = stomp()
update(mod, temporarilyInvulnerableTarget)
assert(temporarilyInvulnerableTarget.Target == invulnerable,
    'if all hostiles are invulnerable, the closest active hostile should receive the stomp')

monsters = { enemy(5, { friendly = true }) }
local noTarget = stomp({ FrameCount = 0 })
assertUnchanged(noTarget, 'with no eligible enemy, the initial stomp stays where the game placed it')
assert(playerDamage(mod, holder, 1, DamageFlag.DAMAGE_CRUSH, { Entity = noTarget }) == nil,
    'without a target, the native stomp may hurt the player')
monsters = { near }
noTarget.FrameCount = 1
assertUnchanged(noTarget, 'a stomp that has already chosen the native target should not be moved')

print('just-win3 shovel stomp tests passed')
