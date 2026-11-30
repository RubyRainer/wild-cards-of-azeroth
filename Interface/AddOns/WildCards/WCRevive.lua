-- Wild Cards of Azeroth: friend revive (a host option, on by default).
--
-- Stand next to a dead party or raid member's body and a Revive button comes
-- up; click it and stay still for 5 seconds (no fighting) to bring them back
-- at half health. The server checks the distance and the host's setting.

local UI = WC.UI
local TEX = UI.TEX
local CAST_TIME = 5
local SCAN_EVERY = 0.25

local revive = { target = nil, casting = false, off = false }

local function Members()
    local units = {}
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do tinsert(units, "raid" .. i) end
    else
        for i = 1, GetNumPartyMembers() do tinsert(units, "party" .. i) end
    end
    return units
end

-- The dead friend close enough to revive, if any.
local function DeadFriendNearby()
    for _, unit in ipairs(Members()) do
        if UnitExists(unit) and not UnitIsUnit(unit, "player") and UnitIsDeadOrGhost(unit)
            and UnitIsConnected(unit) and CheckInteractDistance(unit, 3) then
            return UnitName(unit)
        end
    end
end

-- ---------------------------------------------------------------------------
-- The button and the cast bar
-- ---------------------------------------------------------------------------

local button = CreateFrame("Button", "WildCardsReviveButton", UIParent)
button:SetWidth(220)
button:SetHeight(46)
button:SetPoint("CENTER", UIParent, "CENTER", 0, -170)
button:SetFrameStrata("HIGH")
button:SetBackdrop({
    bgFile = UI.WHITE,
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
button:SetBackdropColor(0.05, 0.04, 0.03, 0.9)
button:SetBackdropBorderColor(1, 0.82, 0.35, 1)
button:Hide()

button.glow = button:CreateTexture(nil, "BACKGROUND")
button.glow:SetTexture(TEX .. "SoftCircle")
button.glow:SetBlendMode("ADD")
button.glow:SetVertexColor(0.4, 1, 0.5)
button.glow:SetPoint("TOPLEFT", button, "TOPLEFT", -30, 20)
button.glow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 30, -20)

button.icon = button:CreateTexture(nil, "ARTWORK")
button.icon:SetTexture("Interface\\Icons\\Spell_Holy_Resurrection")
button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
button.icon:SetWidth(34)
button.icon:SetHeight(34)
button.icon:SetPoint("LEFT", button, "LEFT", 6, 0)
button.frame = button:CreateTexture(nil, "OVERLAY")
button.frame:SetTexture(TEX .. "IconFrame")
button.frame:SetWidth(42)
button.frame:SetHeight(42)
button.frame:SetPoint("CENTER", button.icon, "CENTER", 0, 0)

button.text = button:CreateFontString(nil, "OVERLAY")
UI.Font(button.text, 14, true)
button.text:SetTextColor(1, 0.86, 0.45)
button.text:SetPoint("TOPLEFT", button.icon, "TOPRIGHT", 10, -2)
button.sub = button:CreateFontString(nil, "OVERLAY")
UI.Font(button.sub, 10, false)
button.sub:SetTextColor(0.8, 0.8, 0.8)
button.sub:SetPoint("TOPLEFT", button.text, "BOTTOMLEFT", 0, -3)

local bar = CreateFrame("StatusBar", "WildCardsReviveBar", button)
bar:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 4, -4)
bar:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", -4, -4)
bar:SetHeight(12)
bar:SetStatusBarTexture(TEX .. "Bar")
bar:SetStatusBarColor(0.35, 1, 0.45)
bar:SetMinMaxValues(0, CAST_TIME)
bar.bg = bar:CreateTexture(nil, "BACKGROUND")
bar.bg:SetTexture(UI.WHITE)
bar.bg:SetAllPoints(bar)
bar.bg:SetVertexColor(0, 0, 0, 0.7)
bar:Hide()

local function Stop(message)
    revive.casting = false
    bar:Hide()
    if message then UIErrorsFrame:AddMessage(message, 1, 0.3, 0.3, 1, 3) end
end

button:SetScript("OnClick", function()
    if revive.casting or not revive.target then return end
    if UnitAffectingCombat("player") then
        UIErrorsFrame:AddMessage("You can't revive anyone in combat.", 1, 0.3, 0.3, 1, 3)
        return
    end
    revive.casting = true
    revive.elapsed = 0
    revive.x, revive.y = GetPlayerMapPosition("player")
    bar:SetValue(0)
    bar:Show()
    PlaySound("igQuestListOpen")
end)
button:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_TOP")
    GameTooltip:AddLine("Revive " .. (revive.target or ""), 1, 1, 1)
    GameTooltip:AddLine("Stay still for " .. CAST_TIME .. " seconds, out of combat.", 0.8, 0.8, 0.8, 1)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

local scanner = CreateFrame("Frame")
scanner:SetScript("OnUpdate", function()
    if revive.off then return end
    this.wait = (this.wait or 0) - arg1
    if revive.casting then
        revive.elapsed = revive.elapsed + arg1
        bar:SetValue(revive.elapsed)
        local x, y = GetPlayerMapPosition("player")
        if UnitAffectingCombat("player") then
            Stop("Revive interrupted: you're in combat.")
        elseif math.abs(x - revive.x) + math.abs(y - revive.y) > 0.0008 then
            Stop("Revive interrupted: you moved.")
        elseif revive.elapsed >= CAST_TIME then
            Stop()
            WC.Command("revive " .. revive.target)
        end
    end
    if this.wait > 0 then return end
    this.wait = SCAN_EVERY
    local name = DeadFriendNearby()
    if name and not UnitIsDeadOrGhost("player") then
        if name ~= revive.target then Stop() end
        revive.target = name
        button.text:SetText("Revive " .. name)
        button.sub:SetText(revive.casting and "Reviving..." or "Click and stay still")
        button.glow:SetAlpha(0.35 + 0.25 * math.sin(GetTime() * 4))
        button:Show()
    else
        if revive.casting then Stop() end
        revive.target = nil
        button:Hide()
    end
end)

-- The host turned it off: stop offering it this session.
WC.On("err", function(f)
    if f[2] and strfind(f[2], "friend revive turned off", 1, true) then
        revive.off = true
        button:Hide()
    end
end)
