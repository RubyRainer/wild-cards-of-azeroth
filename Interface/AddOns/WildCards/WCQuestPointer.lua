-- Wild Cards of Azeroth: the gold diamond that points the way to your quest, and your
-- quests' badges on the minimap.
--
-- The diamond turns toward the quest you clicked (in the list or on the map), or the
-- nearest quest until you do, and toward where it's handed in once it's done, with the
-- quest's name and how many yards away it is under it. Drag it anywhere on the screen
-- (it stays there); right-click hides it (Track Quest on the map, or /wc pointer, brings
-- it back). The minimap shows the badges of the quests around you.

if not WC_GetQuestLogQuestID or not WC_GetPlayerWorldPosition then
    return
end

local Q = WC.Quests
local UI = WC.UI

local SIZE = 50
local HALF = 0.3536     -- the half-width of the texture square shown: it fits in the circle the diamond turns in
local AIM_EVERY = 0.03
local PICK_EVERY = 0.5
local MINIMAP_EVERY = 0.2
local MINIMAP_PER_QUEST = 3
local MINIMAP_PINS = 30

-- ---- The diamond -------------------------------------------------------------------

local pointer = CreateFrame("Button", "WildCardsQuestPointer", UIParent)
pointer:SetWidth(SIZE)
pointer:SetHeight(SIZE)
pointer:SetFrameStrata("MEDIUM")
pointer:SetMovable(true)
pointer:SetClampedToScreen(true)
pointer:EnableMouse(true)
pointer:RegisterForDrag("LeftButton")
pointer:RegisterForClicks("RightButtonUp")
pointer:Hide()

local diamond = pointer:CreateTexture(nil, "ARTWORK")
diamond:SetTexture(UI.TEX .. "QuestPointer")
diamond:SetAllPoints(pointer)

local title = pointer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", pointer, "BOTTOM", 0, 4)
title:SetShadowOffset(1, -1)

local distance = pointer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
distance:SetPoint("TOP", title, "BOTTOM", 0, -2)
distance:SetShadowOffset(1, -1)

-- Turns the diamond `angle` radians anticlockwise.
local function Turn(angle)
    local c, s = math.cos(angle) * HALF, math.sin(angle) * HALF
    diamond:SetTexCoord(
        0.5 - c + s, 0.5 - s - c,    -- top left
        0.5 - c - s, 0.5 - s + c,    -- bottom left
        0.5 + c + s, 0.5 + s - c,    -- top right
        0.5 + c - s, 0.5 + s + c)    -- bottom right
end
Turn(0)

local function Place()
    pointer:ClearAllPoints()
    local at = WildCardsDB and WildCardsDB.pointerAt
    if at then
        pointer:SetPoint("CENTER", UIParent, "BOTTOMLEFT", at.x, at.y)
    else
        pointer:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end
end

pointer:SetScript("OnDragStart", function()
    this:StartMoving()
end)
pointer:SetScript("OnDragStop", function()
    this:StopMovingOrSizing()
    local x, y = this:GetCenter()
    local k = this:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if WildCardsDB and x then
        WildCardsDB.pointerAt = { x = x * k, y = y * k }
    end
    Place()
end)
pointer:SetScript("OnClick", function()
    WC.QuestPointer.Command("")
end)
pointer:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(this.entry and this.entry.title or "Quest pointer")
    GameTooltip:AddLine("Drag to move it. Right-click to hide it.", 1, 1, 1)
    GameTooltip:AddLine("Click a quest in the list or on the map to point here.", 0.8, 0.8, 0.8, 1)
    GameTooltip:Show()
end)
pointer:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- ---- Aiming it ---------------------------------------------------------------------

local target, point                -- the quest, and its place the diamond points at
local aimIn, pickIn = 0, 0

local function Off()
    return WildCardsDB and WildCardsDB.pointerOff
end

local function Choose()
    target, point = nil, nil
    local m, x, y = Q.Player()
    if not m then
        return
    end
    local e = Q.Target()
    if not e then
        return
    end
    local p, d = Q.Nearest(e, m, x, y)
    if p and d < 1e14 then
        target, point = e, p
    end
end

local function Aim()
    if not point then
        pointer:Hide()
        return
    end
    local m, x, y = Q.Player()
    if not m or m ~= point.m then
        pointer:Hide()
        return
    end
    local north, west = point.x - x, point.y - y
    local yards = math.sqrt(north * north + west * west)
    local facing = WC_GetPlayerFacing and WC_GetPlayerFacing()
    if facing then
        Turn(math.atan2(west, north) - facing)
    end
    pointer.entry = target
    title:SetText(target.handIn and (target.title .. " (hand in)") or target.title)
    if yards < 10 then
        distance:SetText("Here")
    else
        distance:SetText(math.floor(yards + 0.5) .. " yards")
    end
    pointer:Show()
end

WC.QuestPointer = {}

function WC.QuestPointer.Update()
    if Off() then
        pointer:Hide()
        target, point = nil, nil
        return
    end
    Choose()
    Aim()
end

-- /wc pointer: on or off; /wc pointer reset: back to the top of the screen.
function WC.QuestPointer.Command(rest)
    if not WildCardsDB then
        return
    end
    if rest == "reset" then
        WildCardsDB.pointerAt = nil
        WildCardsDB.pointerOff = nil
        Place()
    else
        WildCardsDB.pointerOff = not WildCardsDB.pointerOff or nil
        if WildCardsDB.pointerOff then
            WC.Print("quest pointer hidden: tick Track Quest on the map (M) or type /wc pointer to bring it back.")
        end
    end
    WC.QuestPointer.Update()
    if WC.QuestMap then
        WC.QuestMap.Update()
    end
end

-- ---- Badges on the minimap ---------------------------------------------------------

local minipins = {}

local function MiniPin(n)
    local pin = minipins[n]
    if pin then
        return pin
    end
    pin = CreateFrame("Button", nil, Minimap)
    pin:SetWidth(16)
    pin:SetHeight(16)
    pin:SetFrameLevel(Minimap:GetFrameLevel() + 3)
    pin.badge = pin:CreateTexture(nil, "ARTWORK")
    pin.badge:SetTexture(UI.TEX .. "NumberBadge")
    pin.badge:SetAllPoints(pin)
    pin.text = pin:CreateFontString(nil, "OVERLAY")
    pin.text:SetFont(UI.BODY_FONT, 9, "OUTLINE")
    pin.text:SetTextColor(1, 0.85, 0.25)
    pin.text:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin:SetScript("OnEnter", function()
        local e = this.entry
        if not e then
            return
        end
        GameTooltip:SetOwner(this, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.title)
        for _, l in ipairs(e.lines) do
            if not l.done then
                GameTooltip:AddLine("- " .. l.text, 1, 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    minipins[n] = pin
    return pin
end

local function UpdateMinimap()
    local used = 0
    local m, x, y = Q.Player()
    local radius = WC_GetMinimapRadius and WC_GetMinimapRadius()
    if m and radius and radius > 0 and Minimap:IsVisible() then
        local half = Minimap:GetWidth() / 2
        local perYard = half / radius
        local reach = (radius - 6) * (radius - 6)
        for _, e in ipairs(Q.list) do
            -- The few nearest of each quest's places on the minimap.
            local near = {}
            for _, p in ipairs(e.points) do
                local d = Q.Distance2(m, x, y, p)
                if d <= reach then
                    tinsert(near, { p = p, d = d })
                end
            end
            table.sort(near, function(a, b) return a.d < b.d end)
            for k = 1, math.min(MINIMAP_PER_QUEST, table.getn(near)) do
                if used >= MINIMAP_PINS then
                    break
                end
                local p = near[k].p
                used = used + 1
                local pin = MiniPin(used)
                pin.entry = e
                pin.text:SetText(Q.Badge(e))
                pin:ClearAllPoints()
                -- North is up and west is left on the 1.12 minimap.
                pin:SetPoint("CENTER", Minimap, "CENTER", -(p.y - y) * perYard, (p.x - x) * perYard)
                pin:SetAlpha(Q.IsPicked(e) and 1 or 0.85)
                pin:Show()
            end
        end
    end
    for n = used + 1, table.getn(minipins) do
        minipins[n]:Hide()
        minipins[n].entry = nil
    end
end

-- ---- Every frame -------------------------------------------------------------------

local miniIn = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function()
    if not WildCardsDB then
        return
    end
    local elapsed = arg1 or 0
    pickIn = pickIn - elapsed
    aimIn = aimIn - elapsed
    miniIn = miniIn - elapsed
    if pickIn <= 0 then
        pickIn = PICK_EVERY
        aimIn = 0
        if Off() then
            target, point = nil, nil
            pointer:Hide()
        else
            Choose()
        end
    end
    if aimIn <= 0 then
        aimIn = AIM_EVERY
        if not Off() then
            Aim()
        end
    end
    if miniIn <= 0 then
        miniIn = MINIMAP_EVERY
        UpdateMinimap()
    end
end)

Q.OnChange(function()
    pickIn = 0
end)

WC.AfterLoad(Place)
