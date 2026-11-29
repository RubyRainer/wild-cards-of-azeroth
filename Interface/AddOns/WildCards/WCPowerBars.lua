-- Wild Cards of Azeroth: rage, mana and energy bars for every class.
--
-- Every character has all three resources, but the game's player frame only
-- shows the class's own one. These bars sit under the player frame (top left)
-- and show all three. "/wc bars unlock" lets you drag them anywhere; the
-- position is saved per character. The server sends the values in WC~pw lines.

local BAR_WIDTH, BAR_HEIGHT, BAR_GAP = 119, 10, 2
local TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local holder = CreateFrame("Frame", "WildCardsPowerBars", UIParent)
holder:SetWidth(BAR_WIDTH + 8)
holder:SetHeight(3 * BAR_HEIGHT + 2 * BAR_GAP + 8)
holder:SetMovable(true)
holder:SetClampedToScreen(true)
holder:RegisterForDrag("LeftButton")
holder:Hide()

holder.backdrop = holder:CreateTexture(nil, "BACKGROUND")
holder.backdrop:SetAllPoints(holder)
holder.backdrop:SetTexture(0, 0, 0, 0.45)

local POWERS = {
    { key = "mana",   label = "Mana",   r = 0.00, g = 0.55, b = 1.00, scale = 1 },
    { key = "rage",   label = "Rage",   r = 0.90, g = 0.10, b = 0.10, scale = 10 },
    { key = "energy", label = "Energy", r = 1.00, g = 0.85, b = 0.10, scale = 1 },
}

local bars = {}
for index, power in ipairs(POWERS) do
    local bar = CreateFrame("StatusBar", "WildCardsPowerBar" .. power.label, holder)
    bar:SetWidth(BAR_WIDTH)
    bar:SetHeight(BAR_HEIGHT)
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 4, -4 - (index - 1) * (BAR_HEIGHT + BAR_GAP))
    bar:SetStatusBarTexture(TEXTURE)
    bar:SetStatusBarColor(power.r, power.g, power.b)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:EnableMouse(false)

    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints(bar)
    bar.bg:SetTexture(TEXTURE)
    bar.bg:SetVertexColor(power.r * 0.25, power.g * 0.25, power.b * 0.25, 0.8)

    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    bar.text:SetTextHeight(9)
    bar.power = power
    bars[power.key] = bar
end

local function DefaultPosition()
    holder:ClearAllPoints()
    -- Under the health and power bars of the player frame.
    holder:SetPoint("TOPLEFT", PlayerFrame, "TOPLEFT", 102, -62)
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
        holder.backdrop:SetTexture(0, 0, 0, 0.45)
        WC.Print("Power bars locked.")
    else
        holder.backdrop:SetTexture(0.2, 0.6, 1, 0.45)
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

WC.On("pw", function(f)
    SetBar(bars.mana,   tonumber(f[2]) or 0, tonumber(f[3]) or 0)
    SetBar(bars.rage,   tonumber(f[4]) or 0, tonumber(f[5]) or 0)
    SetBar(bars.energy, tonumber(f[6]) or 0, tonumber(f[7]) or 0)
    if not WildCardsCharDB.barsHidden and not holder:IsShown() then
        holder:Show()
    end
end)
