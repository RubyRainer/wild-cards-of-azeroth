-- Wild Cards of Azeroth: rage, mana and energy bars for every class.
--
-- Every character has all three resources, but the game's player frame only
-- shows the class's own one. These bars sit under the player frame (top left)
-- and show all three. "/wc bars unlock" lets you drag them anywhere; the
-- position is saved per character. The server sends the values in WC~pw lines.

local UI = WC.UI
local BAR_WIDTH, BAR_HEIGHT, BAR_GAP = 118, 10, 2
local TEXTURE = UI.TEX .. "Bar"

local holder = CreateFrame("Frame", "WildCardsPowerBars", UIParent)
holder:SetWidth(BAR_WIDTH + 12)
holder:SetHeight(3 * BAR_HEIGHT + 2 * BAR_GAP + 12)
holder:SetMovable(true)
holder:SetClampedToScreen(true)
holder:RegisterForDrag("LeftButton")
holder:SetBackdrop({
    bgFile = UI.WHITE,
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
})
holder:SetBackdropColor(0.03, 0.025, 0.02, 0.75)
holder:SetBackdropBorderColor(0.85, 0.68, 0.32, 0.9)
holder:Hide()

local POWERS = {
    { key = "mana",   label = "Mana",   r = 0.10, g = 0.50, b = 1.00, scale = 1 },
    { key = "rage",   label = "Rage",   r = 0.90, g = 0.12, b = 0.10, scale = 10 },
    { key = "energy", label = "Energy", r = 1.00, g = 0.82, b = 0.12, scale = 1 },
}

local bars = {}
for index, power in ipairs(POWERS) do
    local bar = CreateFrame("StatusBar", "WildCardsPowerBar" .. power.label, holder)
    bar:SetWidth(BAR_WIDTH)
    bar:SetHeight(BAR_HEIGHT)
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 6, -6 - (index - 1) * (BAR_HEIGHT + BAR_GAP))
    bar:SetStatusBarTexture(TEXTURE)
    bar:SetStatusBarColor(power.r, power.g, power.b)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:EnableMouse(false)

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints(bar)
    bar.bg:SetTexture(UI.WHITE)
    bar.bg:SetVertexColor(power.r * 0.18, power.g * 0.18, power.b * 0.18, 0.9)

    bar.text = bar:CreateFontString(nil, "OVERLAY")
    bar.text:SetFont(UI.BODY_FONT, 9, "OUTLINE")
    bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    bar.power = power
    bars[power.key] = bar
end

local function DefaultPosition()
    holder:ClearAllPoints()
    -- Under the health and power bars of the player frame.
    holder:SetPoint("TOPLEFT", PlayerFrame, "TOPLEFT", 100, -60)
end

local function SavePosition()
    local point, _, relativePoint, x, y = holder:GetPoint()
    WildCardsCharDB.bars = WildCardsCharDB.bars or {}
    WildCardsCharDB.bars.point = point
    WildCardsCharDB.bars.relativePoint = relativePoint
    WildCardsCharDB.bars.x = x
    WildCardsCharDB.bars.y = y
end

local function LoadPosition()
    local saved = WildCardsCharDB.bars
    if saved and saved.point then
        holder:ClearAllPoints()
        holder:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        DefaultPosition()
    end
end

function WC.SetBarsLocked(locked)
    WildCardsCharDB.barsLocked = locked
    holder:EnableMouse(not locked)
    if locked then
        holder:SetBackdropBorderColor(0.85, 0.68, 0.32, 0.9)
        WC.Print("Power bars locked.")
    else
        holder:SetBackdropBorderColor(0.3, 0.75, 1, 1)
        WC.Print("Power bars unlocked: drag them where you want, then type /wc bars lock.")
    end
end

function WC.ResetBars()
    if WildCardsCharDB then WildCardsCharDB.bars = nil end
    DefaultPosition()
    WC.Print("Power bars moved back under the player frame.")
end

function WC.ShowBars(show)
    WildCardsCharDB.barsHidden = not show
    if show then holder:Show() else holder:Hide() end
end

holder:SetScript("OnDragStart", function()
    if not WildCardsCharDB.barsLocked then
        this:StartMoving()
    end
end)
holder:SetScript("OnDragStop", function()
    this:StopMovingOrSizing()
    SavePosition()
end)

WC.AfterLoad(function()
    if WildCardsCharDB.barsLocked == nil then
        WildCardsCharDB.barsLocked = true
    end
    holder:EnableMouse(not WildCardsCharDB.barsLocked)
    LoadPosition()
end)

local function SetBar(bar, value, maximum)
    local scale = bar.power.scale
    value = floor(value / scale)
    maximum = floor(maximum / scale)
    bar:SetMinMaxValues(0, max(maximum, 1))
    bar:SetValue(value)
    if maximum > 0 then
        bar.text:SetText(bar.power.label .. " " .. value .. " / " .. maximum)
        bar:SetAlpha(1)
    else
        bar.text:SetText(bar.power.label)
        bar:SetAlpha(0.4)
    end
end

-- Wild Cards: Classes: each class has only its own resource there, which the
-- game's own bar shows.
WC.On("realm", function(f)
    WC.classRealm = f[2] == "classes"
    if WC.classRealm then
        holder:Hide()
    end
end)

WC.On("pw", function(f)
    SetBar(bars.mana,   tonumber(f[2]) or 0, tonumber(f[3]) or 0)
    SetBar(bars.rage,   tonumber(f[4]) or 0, tonumber(f[5]) or 0)
    SetBar(bars.energy, tonumber(f[6]) or 0, tonumber(f[7]) or 0)
    if not WildCardsCharDB.barsHidden and not holder:IsShown() then
        holder:Show()
    end
end)
