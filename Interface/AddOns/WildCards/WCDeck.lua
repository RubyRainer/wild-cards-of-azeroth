-- Wild Cards of Azeroth: the "picks waiting" button and your deck.
--
-- A card button above the player frame shows how many picks are waiting and
-- glows when there is one; click it to open the pick screen, right-click it
-- (or type /wc deck) for the deck: every ability card you own and your stat
-- card totals.

local owned, ownedIncoming = {}, nil
local stats, statsIncoming = {}, nil

-- ---------------------------------------------------------------------------
-- Picks waiting button
-- ---------------------------------------------------------------------------

local button = CreateFrame("Button", "WildCardsPickButton", UIParent)
button:SetWidth(36)
button:SetHeight(36)
button:SetPoint("TOPLEFT", PlayerFrame, "TOPLEFT", 34, 6)
button:SetMovable(true)
button:SetClampedToScreen(true)
button:RegisterForDrag("LeftButton")
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:SetFrameStrata("MEDIUM")

button.icon = button:CreateTexture(nil, "ARTWORK")
button.icon:SetAllPoints(button)
button.icon:SetTexture("Interface\\Icons\\INV_Misc_Ticket_Darkmoon_01")
button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

button.glow = button:CreateTexture(nil, "OVERLAY")
button.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
button.glow:SetBlendMode("ADD")
button.glow:SetWidth(66)
button.glow:SetHeight(66)
button.glow:SetPoint("CENTER", button, "CENTER", 0, 0)
button.glow:SetVertexColor(1, 0.82, 0)

button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
button.count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)

button:SetScript("OnClick", function()
    if arg1 == "RightButton" then
        WC.ToggleDeck()
    else
        WC.ShowOffer()
    end
end)
button:SetScript("OnDragStart", function()
    if IsShiftKeyDown() then this:StartMoving() end
end)
button:SetScript("OnDragStop", function()
    this:StopMovingOrSizing()
    local point, _, relativePoint, x, y = this:GetPoint()
    WildCardsCharDB.button = { point = point, relativePoint = relativePoint, x = x, y = y }
end)
button:SetScript("OnEnter", function()
    local s = WC.state
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Wild Cards", 1, 0.82, 0)
    GameTooltip:AddLine(s.abilityPicks .. " ability and " .. s.statPicks .. " stat picks waiting", 1, 1, 1)
    GameTooltip:AddLine("Rerolls " .. s.rerolls .. "   Banishes " .. s.banishes, 0.8, 0.8, 0.8)
    if s.bankMax > 0 then
        GameTooltip:AddLine("Bonus pick: " .. s.bank .. " / " .. s.bankMax .. " XP", 0.6, 0.8, 1)
    end
    GameTooltip:AddLine("Click: pick a card   Right-click: your deck   Shift-drag: move", 0.5, 0.5, 0.5, 1)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)
button:SetScript("OnUpdate", function()
    if this.waiting then
        this.pulse = (this.pulse or 0) + arg1
        this.glow:SetAlpha(0.5 + 0.5 * math.sin(this.pulse * 4))
    end
end)

local function UpdateButton()
    local s = WC.state
    local waiting = s.abilityPicks + s.statPicks
    button.waiting = waiting > 0
    button.count:SetText(waiting > 0 and waiting or "")
    if waiting > 0 then
        button.glow:Show()
        button.icon:SetVertexColor(1, 1, 1)
    else
        button.glow:Hide()
        button.icon:SetVertexColor(0.6, 0.6, 0.6)
    end
end

local previousStateChanged = WC.OnStateChanged
WC.OnStateChanged = function()
    if previousStateChanged then previousStateChanged() end
    UpdateButton()
end

WC.AfterLoad(function()
    local saved = WildCardsCharDB.button
    if saved and saved.point then
        button:ClearAllPoints()
        button:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    end
    UpdateButton()
end)

-- ---------------------------------------------------------------------------
-- Deck window
-- ---------------------------------------------------------------------------

local ICON, ICON_GAP, PER_ROW = 30, 4, 10

local deck = CreateFrame("Frame", "WildCardsDeckFrame", UIParent)
deck:SetWidth(PER_ROW * (ICON + ICON_GAP) + 28)
deck:SetHeight(360)
deck:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
deck:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
deck:SetMovable(true)
deck:EnableMouse(true)
deck:RegisterForDrag("LeftButton")
deck:SetScript("OnDragStart", function() this:StartMoving() end)
deck:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
deck:SetFrameStrata("HIGH")
deck:Hide()
tinsert(UISpecialFrames, "WildCardsDeckFrame")

deck.title = deck:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
deck.title:SetPoint("TOP", deck, "TOP", 0, -18)
deck.title:SetText("Your Wild Cards")

deck.close = CreateFrame("Button", nil, deck, "UIPanelCloseButton")
deck.close:SetPoint("TOPRIGHT", deck, "TOPRIGHT", -6, -6)

deck.abilityLabel = deck:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
deck.abilityLabel:SetPoint("TOPLEFT", deck, "TOPLEFT", 18, -46)

deck.statLabel = deck:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
deck.statText = deck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
deck.statText:SetJustifyH("LEFT")
deck.statText:SetWidth(PER_ROW * (ICON + ICON_GAP))

local icons = {}

local function IconButton(index)
    local icon = CreateFrame("Button", nil, deck)
    icon:SetWidth(ICON)
    icon:SetHeight(ICON)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints(icon)
    icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon.rank = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    icon.rank:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0, 0)
    icon:SetScript("OnEnter", function()
        local card = owned[this.index]
        if not card then return end
        GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. card.spellId)
        if not ok or GameTooltip:NumLines() == 0 then
            GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
            GameTooltip:AddLine(card.name, 1, 1, 1)
            GameTooltip:AddLine("Rank " .. card.rank, 0.8, 0.8, 0.8)
        end
        local class = WC.CLASS[card.classId]
        if class then
            GameTooltip:AddLine("|cff" .. class.hex .. class.name .. "|r ability")
        end
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    icons[index] = icon
    return icon
end

local function RefreshDeck()
    local count = getn(owned)
    deck.abilityLabel:SetText("Abilities (" .. count .. ")")
    for index = 1, max(count, getn(icons)) do
        local card = owned[index]
        local icon = icons[index] or (card and IconButton(index))
        if card then
            local row = floor((index - 1) / PER_ROW)
            local column = mod(index - 1, PER_ROW)
            icon.index = index
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", deck, "TOPLEFT", 18 + column * (ICON + ICON_GAP), -66 - row * (ICON + ICON_GAP))
            icon.texture:SetTexture(WC.SpellIcon(card.iconId))
            icon.rank:SetText(card.rank > 1 and card.rank or "")
            icon:Show()
        elseif icon then
            icon:Hide()
        end
    end

    local rows = max(1, ceil(count / PER_ROW))
    local statsTop = -76 - rows * (ICON + ICON_GAP)
    deck.statLabel:ClearAllPoints()
    deck.statLabel:SetPoint("TOPLEFT", deck, "TOPLEFT", 18, statsTop)
    deck.statLabel:SetText("Stat cards")
    deck.statText:ClearAllPoints()
    deck.statText:SetPoint("TOPLEFT", deck.statLabel, "BOTTOMLEFT", 0, -6)
    local lines = {}
    for _, stat in ipairs(stats) do
        local value = tonumber(stat.total) or 0
        local color = value >= 0 and "|cff20ff20+" or "|cffff4040"
        tinsert(lines, color .. stat.total .. "%|r " .. stat.name .. "  |cff888888(" .. stat.cards .. " cards)|r")
    end
    deck.statText:SetText(getn(lines) > 0 and table.concat(lines, "\n") or "|cff888888None yet: you get a stat pick every few levels.|r")
    deck:SetHeight(max(200, -statsTop + 30 + max(1, getn(lines)) * 14 + 20))
end

function WC.ToggleDeck()
    if deck:IsShown() then
        deck:Hide()
    else
        RefreshDeck()
        deck:Show()
    end
end

-- ---------------------------------------------------------------------------
-- Protocol
-- ---------------------------------------------------------------------------

WC.On("cards", function(f)
    if f[2] == "begin" then
        ownedIncoming = {}
    elseif f[2] == "end" and ownedIncoming then
        owned = ownedIncoming
        ownedIncoming = nil
        if deck:IsShown() then RefreshDeck() end
    end
end)

WC.On("card", function(f)
    if ownedIncoming then
        tinsert(ownedIncoming, {
            cardId = tonumber(f[2]) or 0,
            spellId = tonumber(f[3]) or 0,
            rank = tonumber(f[4]) or 1,
            classId = tonumber(f[5]) or 0,
            iconId = tonumber(f[6]) or 0,
            name = f[7] or "?",
        })
    end
end)

WC.On("stats", function(f)
    if f[2] == "begin" then
        statsIncoming = {}
    elseif f[2] == "end" and statsIncoming then
        stats = statsIncoming
        statsIncoming = nil
        if deck:IsShown() then RefreshDeck() end
    end
end)

WC.On("stat", function(f)
    if statsIncoming then
        tinsert(statsIncoming, { statId = tonumber(f[2]) or 0, total = f[3] or "0", cards = tonumber(f[4]) or 0, name = f[5] or "?" })
    end
end)
