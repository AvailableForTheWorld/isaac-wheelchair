local loadPools = include("scripts/room-pools")
local C = CollectibleType
local pickupType = EntityType.ENTITY_PICKUP
local pedestalVariant = PickupVariant.PICKUP_COLLECTIBLE
local cycleFrames = 30
local nativeCycleFrames = 6
local crownChoices = 5
local certificateDimension = 2
local certificateOptionsGroup = 1
local flipUseFlags = UseFlag.USE_OWNED | UseFlag.USE_CARBATTERY

local function isOrdinary(itemId)
    local item = itemId > 0 and Isaac.GetItemConfig():GetCollectible(itemId)
    return item and not item.Hidden and not item:HasTags(ItemConfig.TAG_QUEST)
end

local function has(list, id)
    for index, item in ipairs(list) do
        if item == id then return index end
    end
end

local function setItem(pickup, id, touched)
    local price, shopSlot, autoPrice = pickup.Price, pickup.ShopItemId, pickup.AutoUpdatePrice
    local option, wait, timeout = pickup.OptionsPickupIndex, pickup.Wait, pickup.Timeout
    local charge = pickup.SubType == id and pickup.Charge or nil
    pickup:Morph(pickupType, pedestalVariant, id, true, true, true)
    pickup.Price, pickup.ShopItemId, pickup.AutoUpdatePrice = price, shopSlot, autoPrice
    pickup.OptionsPickupIndex, pickup.Wait, pickup.Timeout = option, wait, timeout
    pickup.Touched = touched
    if charge then pickup.Charge = charge end
    pickup:GetData().EID_DescribeOnFirstFrame = true
end

return function(mod, game, getRunState)
    local charactersFrame, hasCrown, hasFlip, hasOrb, hasChaos
    local observers = {}
    local flipBefore
    local certificatePickup

    local function inCertificate()
        local level = game:GetLevel()
        local desc = level:GetCurrentRoomDesc()
        -- Off-grid rooms such as Boss Rush resolve to the same descriptor in every dimension.
        if not desc or not desc.Data or desc.SafeGridIndex < 0 then return false end
        local certificate = level:GetRoomByIdx(desc.SafeGridIndex, certificateDimension)
        return certificate and certificate.Data and GetPtrHash(certificate) == GetPtrHash(desc)
    end

    local function playerHas(itemId)
        local frame = game:GetFrameCount()
        if charactersFrame ~= frame then
            charactersFrame = frame
            hasCrown, hasFlip, hasOrb, hasChaos = false, false, false, false
            for index = 0, game:GetNumPlayers() - 1 do
                local player = Isaac.GetPlayer(index)
                hasCrown = hasCrown or player:HasCollectible(C.COLLECTIBLE_GLITCHED_CROWN)
                hasFlip = hasFlip or player:HasCollectible(C.COLLECTIBLE_FLIP)
                    or player:GetActiveItem(ActiveSlot.SLOT_POCKET) == C.COLLECTIBLE_FLIP
                hasOrb = hasOrb or player:HasCollectible(C.COLLECTIBLE_SACRED_ORB)
                hasChaos = hasChaos or player:HasCollectible(C.COLLECTIBLE_CHAOS)
            end
        end
        if itemId == C.COLLECTIBLE_GLITCHED_CROWN then return hasCrown end
        if itemId == C.COLLECTIBLE_FLIP then return hasFlip end
        if itemId == C.COLLECTIBLE_SACRED_ORB then return hasOrb end
        return hasChaos
    end

    local rollRoomItem = loadPools(mod, game, getRunState, inCertificate, playerHas)
    include("scripts/shovel-crawlspace")(mod, game, getRunState, isOrdinary, setItem, rollRoomItem)

    local function roomState(pickup, create)
        local run = getRunState()
        local room = game:GetRoom()
        local roomKey = tostring(room:GetSpawnSeed())
        local pickupKey = pickup.InitSeed .. ":" .. room:GetGridIndex(pickup.Position)
        if not run.pedestals then
            if not create then return end
            run.pedestals = {}
        end
        local state = run.pedestals[roomKey]
        if not state then
            if not create then return end
            state = {}
            run.pedestals[roomKey] = state
        end
        local entry = state[pickupKey]
        if not entry then
            if not create then return end
            entry = {}
            state[pickupKey] = entry
        end
        return entry
    end

    local function separateCertificateExhibit(pickup)
        if pickup.OptionsPickupIndex ~= certificateOptionsGroup then return end
        if pickup.SubType > 0 then
            roomState(pickup, true).certificateExhibit = true
        end
        pickup.OptionsPickupIndex = 0
    end

    local function finishCertificatePickup()
        if not certificatePickup then return end
        local choice = certificatePickup
        certificatePickup = nil
        local entity = choice.pickup.Ref
        local pickup = entity and entity:ToPickup()
        if pickup and pickup:Exists() and pickup.OptionsPickupIndex == certificateOptionsGroup then
            -- A rejected collision leaves the group unchanged.
            pickup.OptionsPickupIndex = 0
        else
            -- Native selection consumes the group and schedules the return to the saved room.
            choice.entry.certificateExhibit = nil
            getRunState().certificateReturning = true
        end
    end

    local function spriteIsBlind(pickup)
        return (pickup.IsBlind and pickup:IsBlind())
            or (game:GetLevel():GetCurses() & LevelCurse.CURSE_OF_BLIND ~= 0 and not pickup.Touched)
    end

    local function showCycle(pickup, id)
        -- The morph detaches the native cycle once. Updating layer 1 subsequently
        -- preserves the pedestal's animation, shop price, and pickup timing.
        if pickup.SubType == id then return end
        if pickup.Charge > 0 then
            setItem(pickup, id, false)
            return
        end
        pickup.SubType = id
        pickup.Touched = false
        if not spriteIsBlind(pickup) then
            local sprite = pickup:GetSprite()
            sprite:ReplaceSpritesheet(1, Isaac.GetItemConfig():GetCollectible(id).GfxFileName)
            sprite:LoadGraphics()
        end
    end

    local function makeCycle(pickup, observed, entry, observer, frame)
        local list = {}
        for _, id in ipairs(observed) do
            if isOrdinary(id) and not has(list, id) then list[#list + 1] = id end
            if #list == crownChoices then break end
        end
        if #list < 2 then return false end
        local index = has(list, pickup.SubType) or 1
        if pickup.RemoveCollectibleCycle then pickup:RemoveCollectibleCycle() end
        entry.cycle = { list = list, index = index }
        observer.nextChange = frame + cycleFrames
        observer.list, observer.expires, observer.settledSubtype = nil, nil, nil
        setItem(pickup, list[index], pickup.Touched)
        return true
    end

    local function nearbyCollector(pickup, itemId)
        for index = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(index)
            local item = player.QueuedItem and player.QueuedItem.Item
            if item and item.ID == itemId and player.Position:Distance(pickup.Position) < 60 then return true end
        end
        return false
    end

    local function updateCrown(pickup, entry)
        local key, frame = GetPtrHash(pickup), game:GetFrameCount()
        local observer = observers[key]
        if not observer or observer.entry ~= entry then
            -- A reroll can reseed the pedestal or reuse the old entity address.
            observer = { entry = entry }
            observers[key] = observer
        end

        local cycle = entry.cycle
        if cycle then
            local id = cycle.list[cycle.index]
            if pickup.SubType ~= id then
                if nearbyCollector(pickup, id) then
                    entry.cycle, observer.nextChange, observer.settledSubtype = nil, nil, pickup.SubType
                    return
                end
                -- An unexpected subtype during a managed cycle belongs to the new roll,
                -- even when it also happened to be in the old list.
                if observer.nextChange or not has(cycle.list, pickup.SubType) then
                    entry.cycle, observer.nextChange, cycle = nil, nil, nil
                end
            end
        end
        if cycle then
            if not observer.nextChange then
                observer.nextChange = frame + cycleFrames
                if pickup.RemoveCollectibleCycle then pickup:RemoveCollectibleCycle() end
                setItem(pickup, cycle.list[cycle.index], pickup.Touched)
            elseif frame >= observer.nextChange then
                cycle.index = cycle.index % #cycle.list + 1
                observer.nextChange = frame + cycleFrames
            end
            showCycle(pickup, cycle.list[cycle.index])
            return
        end

        if observer.settledSubtype == pickup.SubType then return end
        if pickup.GetCollectibleCycle then
            local native = pickup:GetCollectibleCycle()
            if #native >= 2 and makeCycle(pickup, native, entry, observer, frame) then return end
        end
        if not observer.list then
            observer.list = {}
            observer.expires = frame + nativeCycleFrames * crownChoices + 2
            observer.settledSubtype = nil
        end
        if not has(observer.list, pickup.SubType) then observer.list[#observer.list + 1] = pickup.SubType end
        if #observer.list >= crownChoices or frame >= observer.expires then
            if not makeCycle(pickup, observer.list, entry, observer, frame) then
                observer.list, observer.expires, observer.settledSubtype = nil, nil, pickup.SubType
            end
        elseif #observer.list > 1 or pickup.Wait > 0 then
            pickup.Wait = math.max(pickup.Wait, 2)
        end
    end

    local function hasNativeFlipSide(pickup)
        if pickup.HasFlipData then return pickup:HasFlipData() end
        local id = EID and EID.getEntityData and EID:getEntityData(pickup, "EID_FlipItemID")
        return type(id) == "number" and id > 0
    end

    local function rememberNativeFlip(entry)
        entry.flipNative, entry.flip = true, nil
    end

    local function prepareFlipSide(pickup, entry, allowFallback)
        if entry.flipNative then return end
        if hasNativeFlipSide(pickup) then
            rememberNativeFlip(entry)
            return
        end
        if not pickup.HasFlipData and not allowFallback then return end
        if entry.flip == nil and not pickup.Touched and isOrdinary(pickup.SubType) then
            entry.flip = rollRoomItem(pickup.InitSeed, pickup.SubType) or 0
        end
        if pickup.HasFlipData and entry.flip and entry.flip > 0 and isOrdinary(pickup.SubType) then
            pickup:InitFlipState(entry.flip)
            if pickup:HasFlipData() then rememberNativeFlip(entry) end
        end
    end

    local function snapshotFlip(_, _, _, _, flags)
        if flags & flipUseFlags ~= UseFlag.USE_OWNED then return end
        flipBefore = {}
        for _, entity in ipairs(Isaac.FindByType(pickupType, pedestalVariant, -1, false, false)) do
            local pickup = entity:ToPickup()
            if pickup.SubType == 0 or isOrdinary(pickup.SubType) then
                local entry = roomState(pickup, true)
                prepareFlipSide(pickup, entry, false)
                flipBefore[#flipBefore + 1] = {
                    pickup = EntityPtr(pickup), id = pickup.SubType, seed = pickup.InitSeed, entry = entry,
                }
            end
        end
    end

    local function applyFlip(_, _, _, _, flags)
        if flags & flipUseFlags ~= UseFlag.USE_OWNED or not flipBefore then return end
        local before = flipBefore
        flipBefore = nil
        for _, original in ipairs(before) do
            local entity, entry = original.pickup.Ref, original.entry
            local pickup = entity and entity:ToPickup()
            if pickup and pickup:Exists() then
                if pickup.InitSeed ~= original.seed or pickup.SubType ~= original.id then
                    -- The engine can change the seed and clear its shadow when revealing
                    -- the last item. Keep native ownership on the resulting pedestal.
                    rememberNativeFlip(entry)
                    rememberNativeFlip(roomState(pickup, true))
                elseif not entry.flipNative then
                    if not pickup.HasFlipData then prepareFlipSide(pickup, entry, true) end
                    if not entry.flipNative and entry.flip and entry.flip > 0 then
                        local alternate = entry.flip
                        entry.flip = original.id
                        entry.cycle = nil
                        setItem(pickup, alternate, false)
                        observers[GetPtrHash(pickup)] = { entry = roomState(pickup, true), settledSubtype = pickup.SubType }
                    end
                end
            end
        end
    end

    local function updatePickup(_, pickup)
        local certificate = inCertificate()
        if certificate then
            finishCertificatePickup()
            separateCertificateExhibit(pickup)
        end
        if pickup.SubType <= 0 then return end
        local crown, flip = playerHas(C.COLLECTIBLE_GLITCHED_CROWN), playerHas(C.COLLECTIBLE_FLIP)
        if (not crown and not flip) or not isOrdinary(pickup.SubType) then return end
        local entry = roomState(pickup, true)
        if flip and pickup.FrameCount >= 1 then prepareFlipSide(pickup, entry, true) end
        if crown and not certificate then updateCrown(pickup, entry) end
    end

    local function beforePickup(_, pickup, collider)
        if not inCertificate() then return end
        finishCertificatePickup()
        separateCertificateExhibit(pickup)
        if pickup.SubType <= 0 or not collider:ToPlayer() then return end
        local entry = roomState(pickup, false)
        if not entry or not entry.certificateExhibit then return end
        if getRunState().certificateReturning then return true end

        -- Group 1 is the engine's return trigger. Give it only to the selected exhibit.
        for _, entity in ipairs(Isaac.FindByType(pickupType, pedestalVariant, -1, false, false)) do
            separateCertificateExhibit(entity:ToPickup())
        end
        pickup.OptionsPickupIndex = certificateOptionsGroup
        certificatePickup = { pickup = EntityPtr(pickup), entry = entry }
    end

    local function renderFlip(_, pickup, offset)
        if not playerHas(C.COLLECTIBLE_FLIP) or spriteIsBlind(pickup) or hasNativeFlipSide(pickup) then return end
        local entry = roomState(pickup, false)
        local id = entry and entry.flip
        if not id or id <= 0 or id == pickup.SubType then return end
        local item = Isaac.GetItemConfig():GetCollectible(id)
        if not item then return end
        local data = pickup:GetData()
        if not data.JustWin3FlipPreview or data.JustWin3FlipPreview.id ~= id then
            local sprite = Sprite()
            sprite:Load("gfx/005.100_collectible.anm2", true)
            sprite:ReplaceSpritesheet(1, item.GfxFileName)
            sprite:LoadGraphics()
            sprite.Color = Color(0.78, 0.9, 1, 0.52)
            sprite.Scale = Vector(0.65, 0.65)
            sprite:SetFrame("Idle", 0)
            data.JustWin3FlipPreview = { id = id, sprite = sprite }
        end
        data.JustWin3FlipPreview.sprite:RenderLayer(1, Isaac.WorldToScreen(pickup.Position) + offset + Vector(14, -7))
    end

    local function newRoom()
        charactersFrame = nil
        observers, flipBefore = {}, nil
        finishCertificatePickup()
        if inCertificate() then
            for _, entity in ipairs(Isaac.FindByType(pickupType, pedestalVariant, -1, false, false)) do
                separateCertificateExhibit(entity:ToPickup())
            end
        else
            getRunState().certificateReturning = nil
        end
    end

    mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, newRoom)
    mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, function()
        certificatePickup = nil
        newRoom()
    end)
    mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, finishCertificatePickup)
    mod:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, updatePickup, pedestalVariant)
    mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, beforePickup, pedestalVariant)
    mod:AddCallback(ModCallbacks.MC_POST_PICKUP_RENDER, renderFlip, pedestalVariant)
    mod:AddCallback(ModCallbacks.MC_PRE_USE_ITEM, snapshotFlip, C.COLLECTIBLE_FLIP)
    mod:AddCallback(ModCallbacks.MC_USE_ITEM, applyFlip, C.COLLECTIBLE_FLIP)
    mod:AddCallback(ModCallbacks.MC_POST_UPDATE, function()
        flipBefore = nil
        finishCertificatePickup()
    end)
end
