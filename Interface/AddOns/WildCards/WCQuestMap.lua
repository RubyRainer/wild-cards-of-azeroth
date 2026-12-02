-- Wild Cards of Azeroth: the world map as a window, with your quests on it.
--
-- M opens 1.12's world map as a window you can walk and fight with (it no longer
-- takes the keyboard or hides the game), drag by its title bar to a spot it keeps,
-- and size with the mouse wheel over the title. On it: a numbered badge for every
-- quest in your log where its objectives are, the areas they're in shaded blue, and a
-- ? where a finished quest is handed in, numbered as in the list on the right. Click
-- one to point the arrow at it. "Show Quest Objectives" turns them off; "Track Quest"
-- turns the arrow on and off.

if not WC_GetQuestLogQuestID or not WC_WorldToMap or not WorldMapFrame then
    return
end

local Q = WC.Quests
local UI = WC.UI
local map = WorldMapFrame

local MAP_W, MAP_H = 1002, 668     -- WorldMapDetailFrame
local EDGE = 12                    -- map units between the border and the map
local TITLE_UI, BAR_UI = 26, 30    -- the title and bottom bars, in interface units
local AREA_YARDS = 38              -- the shaded circle around each place
local MAX_AREAS = 500
local PIN = 30                     -- map units

-- ---- A window, not a full-screen panel ----------------------------------------------

-- ShowUIPanel just shows a frame it has no entry for (and HideUIPanel hides it), so M
-- still opens and closes it, without closing every other window and hiding the game.
UIPanelWindows["WorldMapFrame"] = nil
tinsert(UISpecialFrames, "WorldMapFrame")     -- Esc closes it

map:EnableKeyboard(false)
map:EnableMouse(true)
map:SetMovable(true)
map:SetClampedToScreen(true)
map:SetFrameStrata("HIGH")
WorldMapTooltip:SetFrameStrata("TOOLTIP")

-- Off with the full-screen dressing: the black cover, the border art, "World Map".
for _, region in ipairs({ map:GetRegions() }) do
    region:Hide()
end
WorldMapContinentDropDown:Hide()
WorldMapZoneDropDown:Hide()
WorldMapZoomOutButton:Hide()
WorldMapMagnifyingGlassButton:Hide()
WorldMapFrameCloseButton:Hide()

map:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})

WorldMapDetailFrame:ClearAllPoints()

-- The bars and their buttons sit on a frame at the interface's own size, whatever size
-- the map is.
local ui = CreateFrame("Frame", nil, map)
ui:SetAllPoints(map)

local function Scale()
    local saved = WildCardsDB and WildCardsDB.mapScale
    if saved then
        return saved
    end
    return math.max(0.4, math.min(1, 0.66 * GetScreenHeight() / (MAP_H + 2 * EDGE + 70)))
end

local function Place()
    map:ClearAllPoints()
    local at = WildCardsDB and WildCardsDB.mapAt
    if at then
        -- Kept in screen pixels, so a new size keeps the window's corner where it was.
        local s = map:GetEffectiveScale()
        map:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at.x / s, at.y / s)
    else
        map:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function Layout()
    map:SetScale(Scale())
    local k = UIParent:GetEffectiveScale() / map:GetEffectiveScale()   -- map units per interface unit
    ui:SetScale(k)
    local title, bar = TITLE_UI * k, BAR_UI * k
    map:SetWidth(MAP_W + 2 * EDGE)
    map:SetHeight(MAP_H + 2 * EDGE + title + bar)
    WorldMapDetailFrame:ClearAllPoints()
    WorldMapDetailFrame:SetPoint("TOPLEFT", map, "TOPLEFT", EDGE, -(EDGE + title))
    Place()
end

local function SavePlace()
    if not WildCardsDB then
        return
    end
    local s = map:GetEffectiveScale()
    WildCardsDB.mapAt = { x = map:GetLeft() * s, y = map:GetTop() * s }
end

-- ---- Title bar ---------------------------------------------------------------------

local titleBar = CreateFrame("Button", nil, ui)
titleBar:SetPoint("TOPLEFT", ui, "TOPLEFT", 8, -6)
titleBar:SetPoint("TOPRIGHT", ui, "TOPRIGHT", -30, -6)
titleBar:SetHeight(TITLE_UI)
titleBar:RegisterForDrag("LeftButton")
titleBar:EnableMouseWheel(true)
titleBar:SetScript("OnDragStart", function()
    map:StartMoving()
end)
titleBar:SetScript("OnDragStop", function()
    map:StopMovingOrSizing()
    SavePlace()
end)
titleBar:SetScript("OnMouseWheel", function()
    if not WildCardsDB then
        return
    end
    SavePlace()
    WildCardsDB.mapScale = math.max(0.35, math.min(1.1, Scale() + 0.05 * arg1))
    Layout()
    SavePlace()
end)
titleBar:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_TOP")
    GameTooltip:AddLine("World Map")
    GameTooltip:AddLine("Drag to move. Mouse wheel to size.", 1, 1, 1)
    GameTooltip:AddLine("On the map: left-click to zoom in, right-click to zoom out.", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
titleBar:SetScript("OnLeave", function() GameTooltip:Hide() end)

local titleText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
titleText:SetPoint("CENTER", titleBar, "CENTER", 15, 0)

local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", ui, "TOPRIGHT", -3, -3)
close:SetScript("OnClick", function() HideUIPanel(WorldMapFrame) end)

local function MapName()
    local continent, zone = GetCurrentMapContinent(), GetCurrentMapZone()
    if continent and continent > 0 and zone and zone > 0 then
        local zones = { GetMapZones(continent) }
        return zones[zone]
    elseif continent and continent > 0 then
        local continents = { GetMapContinents() }
        return continents[continent]
    end
    return WORLD_MAP or "World Map"
end

-- ---- Bottom bar --------------------------------------------------------------------

local function Check(name, label, tip, onClick)
    local check = CreateFrame("CheckButton", name, ui, "UICheckButtonTemplate")
    check:SetWidth(24)
    check:SetHeight(24)
    getglobal(name .. "Text"):SetFontObject(GameFontHighlightSmall)
    getglobal(name .. "Text"):SetText(label)
    check:SetScript("OnClick", function()
        PlaySound(this:GetChecked() and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
        onClick(this:GetChecked() and true or false)
    end)
    check:SetScript("OnEnter", function()
        GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip, 1, 1, 1, 1, 1)
    end)
    check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return check
end

local track = Check("WildCardsMapTrackQuest", "Track Quest",
    "The arrow to your quest: the one you click on the map or in the list, else the nearest.",
    function(on)
        if WildCardsDB then
            WildCardsDB.pointerOff = not on or nil
        end
        if WC.QuestPointer then
            WC.QuestPointer.Update()
        end
    end)
track:SetPoint("BOTTOMLEFT", ui, "BOTTOMLEFT", 14, 9)

local objectives = Check("WildCardsMapShowObjectives", "Show Quest Objectives",
    "Your quests on the map: numbers where to go, ? where to hand in.",
    function(on)
        if WildCardsDB then
            WildCardsDB.mapObjectivesOff = not on or nil
        end
        WC.QuestMap.Update()
    end)
objectives:SetPoint("LEFT", track, "RIGHT", 90, 0)

local zoomOut = UI.Button(ui, ZOOM_OUT or "Zoom Out", 100, function() WorldMapZoomOutButton_OnClick() end, 21)
zoomOut:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", -14, 11)

local function Refresh()
    titleText:SetText(MapName() or "")
    if GetCurrentMapContinent() == 0 then
        zoomOut:Disable()
    else
        zoomOut:Enable()
    end
    track:SetChecked(not (WildCardsDB and WildCardsDB.pointerOff))
    objectives:SetChecked(not (WildCardsDB and WildCardsDB.mapObjectivesOff))
end

-- ---- Quests on the map -------------------------------------------------------------

local areas, pins = {}, {}
local pinLayer = CreateFrame("Frame", nil, WorldMapButton)
pinLayer:SetAllPoints(WorldMapDetailFrame)

local function Area(n)
    local area = areas[n]
    if not area then
        area = WorldMapDetailFrame:CreateTexture(nil, "OVERLAY")
        area:SetTexture(UI.TEX .. "SoftCircle")
        areas[n] = area
    end
    return area
end

local function PinTooltip()
    local e = this.entry
    if not e then
        return
    end
    WorldMapTooltip:SetOwner(this, "ANCHOR_RIGHT")
    WorldMapTooltip:AddLine(e.title)
    for _, l in ipairs(e.lines) do
        if not l.done then
            WorldMapTooltip:AddLine("- " .. l.text, 1, 1, 1, 1)
        end
    end
    WorldMapTooltip:AddLine(" ")
    WorldMapTooltip:AddLine(Q.IsPicked(e) and "Click: point at the nearest quest again" or "Click: point the arrow here", 0, 1, 0)
    WorldMapTooltip:Show()
end

local function Pin(n)
    local pin = pins[n]
    if pin then
        return pin
    end
    pin = CreateFrame("Button", nil, pinLayer)
    pin:SetWidth(PIN)
    pin:SetHeight(PIN)
    pin:SetFrameLevel(WorldMapButton:GetFrameLevel() + 1)
    pin.glow = pin:CreateTexture(nil, "BACKGROUND")
    pin.glow:SetTexture(UI.TEX .. "SoftCircle")
    pin.glow:SetVertexColor(1, 0.82, 0.2)
    pin.glow:SetBlendMode("ADD")
    pin.glow:SetWidth(PIN * 1.9)
    pin.glow:SetHeight(PIN * 1.9)
    pin.glow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.badge = pin:CreateTexture(nil, "ARTWORK")
    pin.badge:SetTexture(UI.TEX .. "NumberBadge")
    pin.badge:SetAllPoints(pin)
    pin.text = pin:CreateFontString(nil, "OVERLAY")
    pin.text:SetFont(UI.BODY_FONT, 17, "OUTLINE")
    pin.text:SetTextColor(1, 0.85, 0.25)
    pin.text:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin:SetScript("OnEnter", PinTooltip)
    pin:SetScript("OnLeave", function() WorldMapTooltip:Hide() end)
    pin:SetScript("OnClick", function()
        local e = this.entry
        if e then
            Q.Pick(not Q.IsPicked(e) and e or nil)
            PlaySound("igMainMenuOptionCheckBoxOn")
            PinTooltip()
        end
    end)
    pins[n] = pin
    return pin
end

-- Where on the shown map a world point is, in its pixels; nil off it.
local function Spot(p)
    local u, v = WC_WorldToMap(p.m, p.x, p.y)
    if u and u >= 0 and u <= 1 and v >= 0 and v <= 1 then
        return u * MAP_W, v * MAP_H
    end
end

-- Map pixels per yard here (the map's scale differs from zone to zone).
local function PixelsPerYard(p)
    local u1, v1 = WC_WorldToMap(p.m, p.x, p.y)
    local u2, v2 = WC_WorldToMap(p.m, p.x + 100, p.y)
    if not u1 or not u2 then
        return nil
    end
    local du, dv = (u2 - u1) * MAP_W, (v2 - v1) * MAP_H
    return math.sqrt(du * du + dv * dv) / 100
end

WC.QuestMap = {}

function WC.QuestMap.Update()
    if not map:IsVisible() then
        return
    end
    Refresh()
    local nAreas, nPins = 0, 0
    if not (WildCardsDB and WildCardsDB.mapObjectivesOff) then
        local perYard
        for _, e in ipairs(Q.list) do
            local spots, sx, sy = {}, 0, 0
            for _, p in ipairs(e.points) do
                local x, y = Spot(p)
                if x then
                    tinsert(spots, { x = x, y = y, r = p.r })
                    sx, sy = sx + x, sy + y
                    perYard = perYard or PixelsPerYard(p)
                end
            end
            local count = table.getn(spots)
            if count > 0 then
                local picked = Q.IsPicked(e)
                -- The shaded areas where the objectives are.
                if not e.handIn and perYard then
                    for _, s in ipairs(spots) do
                        if nAreas >= MAX_AREAS then
                            break
                        end
                        nAreas = nAreas + 1
                        local area = Area(nAreas)
                        local size = math.max(10, 2 * (s.r or AREA_YARDS) * perYard)
                        area:SetWidth(size)
                        area:SetHeight(size)
                        area:ClearAllPoints()
                        area:SetPoint("CENTER", WorldMapDetailFrame, "TOPLEFT", s.x, -s.y)
                        if picked then
                            area:SetVertexColor(0.45, 0.75, 1, 0.55)
                        else
                            area:SetVertexColor(0.3, 0.55, 1, 0.3)
                        end
                        area:Show()
                    end
                end
                -- The badge goes on the place nearest the middle of them all.
                local cx, cy = sx / count, sy / count
                local best, bestD = spots[1], nil
                for _, s in ipairs(spots) do
                    local d = (s.x - cx) * (s.x - cx) + (s.y - cy) * (s.y - cy)
                    if not bestD or d < bestD then
                        best, bestD = s, d
                    end
                end
                nPins = nPins + 1
                local pin = Pin(nPins)
                pin.entry = e
                pin.text:SetText(Q.Badge(e))
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", pinLayer, "TOPLEFT", best.x, -best.y)
                if picked then
                    pin.glow:Show()
                else
                    pin.glow:Hide()
                end
                pin:Show()
            end
        end
    end
    for n = nAreas + 1, table.getn(areas) do
        areas[n]:Hide()
    end
    for n = nPins + 1, table.getn(pins) do
        pins[n]:Hide()
        pins[n].entry = nil
    end
end

Q.OnChange(WC.QuestMap.Update)

-- ---- Showing it --------------------------------------------------------------------

local stockOnShow = map:GetScript("OnShow")
map:SetScript("OnShow", function()
    if stockOnShow then
        stockOnShow()       -- the current zone, the sound, the ping (and a full-screen size)
    end
    Layout()
    WC.QuestMap.Update()
end)

local watcher = CreateFrame("Frame", nil, map)
watcher:RegisterEvent("WORLD_MAP_UPDATE")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
watcher:SetScript("OnEvent", function()
    if not map:IsVisible() then
        return
    end
    if event == "ZONE_CHANGED_NEW_AREA" then
        SetMapToCurrentZone()    -- the window follows you into the next zone
    end
    WC.QuestMap.Update()
end)

WC.AfterLoad(function()
    Layout()
end)
