-- Wild Cards of Azeroth: the picks button, the minimap button and the Wild
-- Cards window (your deck, the card book and your stat totals).
--
-- The card button above the player frame shows how many picks are waiting and
-- glows when there is one: click it to pick, right-click it (or /wc deck) for
-- the window. The minimap button opens the window (left) or, for the host and
-- co-hosts, the GM menu (right).
-- The card book lists every card in the game; cards you haven't been dealt or
-- owned yet show as dark silhouettes.

local UI = WC.UI
local TEX = UI.TEX

local book = { cards = {}, incoming = nil, asked = false, class = 0, search = "", page = 1 }

-- ---------------------------------------------------------------------------
-- Picks waiting button
-- ---------------------------------------------------------------------------

local button = CreateFrame("Button", "WildCardsPickButton", UIParent)
button:SetWidth(38)
button:SetHeight(38)
button:SetPoint("TOPLEFT", PlayerFrame, "TOPLEFT", 32, 8)
button:SetMovable(true)
button:SetClampedToScreen(true)
button:RegisterForDrag("LeftButton")
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:SetFrameStrata("MEDIUM")

button.glow = button:CreateTexture(nil, "BACKGROUND")
button.glow:SetTexture(TEX .. "SoftCircle")
button.glow:SetBlendMode("ADD")
button.glow:SetWidth(84)
button.glow:SetHeight(84)
button.glow:SetPoint("CENTER", button, "CENTER", 0, 0)
button.glow:SetVertexColor(1, 0.78, 0.25)

button.icon = button:CreateTexture(nil, "ARTWORK")
button.icon:SetPoint("TOPLEFT", button, "TOPLEFT", 4, -4)
button.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 4)
button.icon:SetTexture("Interface\\Icons\\INV_Misc_Ticket_Darkmoon_01")
button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

button.frame = button:CreateTexture(nil, "OVERLAY")
button.frame:SetTexture(TEX .. "IconFrame")
button.frame:SetAllPoints(button)

button.badge = button:CreateTexture(nil, "OVERLAY")
button.badge:SetTexture(TEX .. "NumberBadge")
button.badge:SetWidth(22)
button.badge:SetHeight(22)
button.badge:SetPoint("CENTER", button, "BOTTOMRIGHT", -3, 3)

button.count = button:CreateFontString(nil, "OVERLAY")
UI.Font(button.count, 12, true)
button.count:SetTextColor(1, 0.86, 0.45)
button.count:SetPoint("CENTER", button.badge, "CENTER", 0, 0)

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
    if (s.otherPicks or 0) > 0 then
        GameTooltip:AddLine(s.otherPicks .. " more: talent, team or pack cards", 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("Rerolls " .. s.rerolls .. "   Banishes " .. s.banishes, 0.8, 0.8, 0.8)
    if s.bankMax > 0 then
        GameTooltip:AddLine("Bonus pick: " .. s.bank .. " / " .. s.bankMax .. " XP", 0.6, 0.8, 1)
    end
    GameTooltip:AddLine("Click: pick a card   Right-click: your cards   Shift-drag: move", 0.5, 0.5, 0.5, 1)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)
button:SetScript("OnUpdate", function()
    if this.waiting then
        this.pulse = (this.pulse or 0) + arg1
        this.glow:SetAlpha(0.45 + 0.4 * math.sin(this.pulse * 3.5))
    end
end)

local function UpdateButton()
    local s = WC.state
    local waiting = s.abilityPicks + s.statPicks + (s.otherPicks or 0)
    button.waiting = waiting > 0
    button.count:SetText(waiting > 0 and waiting or "")
    if waiting > 0 then
        button.glow:Show()
        button.badge:Show()
        button.icon:SetVertexColor(1, 1, 1)
    else
        button.glow:Hide()
        button.badge:Hide()
        button.icon:SetVertexColor(0.55, 0.55, 0.55)
    end
end

-- ---------------------------------------------------------------------------
-- At the level cap, the experience bar fills towards a bonus card pick.
-- ---------------------------------------------------------------------------

local bonusBar = CreateFrame("StatusBar", "WildCardsBonusBar", MainMenuBar)
bonusBar:SetPoint("TOPLEFT", MainMenuExpBar, "TOPLEFT", 0, 0)
bonusBar:SetPoint("BOTTOMRIGHT", MainMenuExpBar, "BOTTOMRIGHT", 0, 0)
bonusBar:SetFrameLevel(MainMenuExpBar:GetFrameLevel() + 2)
bonusBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
bonusBar:SetStatusBarColor(0.95, 0.72, 0.2)
bonusBar.bg = bonusBar:CreateTexture(nil, "BACKGROUND")
bonusBar.bg:SetAllPoints(bonusBar)
bonusBar.bg:SetTexture(0.08, 0.05, 0.02, 0.85)
bonusBar.text = bonusBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
bonusBar.text:SetPoint("CENTER", bonusBar, "CENTER", 0, 1)
bonusBar.text:Hide()
bonusBar:EnableMouse(true)
bonusBar:SetScript("OnEnter", function()
    local s = WC.state
    this.text:SetText("Bonus card pick: " .. s.bank .. " / " .. s.bankMax)
    this.text:Show()
    GameTooltip:SetOwner(this, "ANCHOR_TOP")
    GameTooltip:AddLine("Bonus card pick", 1, 0.82, 0)
    GameTooltip:AddLine("At the level cap your experience fills this bar. Every full bar deals a bonus card: abilities and stats in turn.", 1, 1, 1, 1)
    GameTooltip:Show()
end)
bonusBar:SetScript("OnLeave", function()
    this.text:Hide()
    GameTooltip:Hide()
end)
bonusBar:Hide()

local function UpdateBonusBar()
    local s = WC.state
    if s.bankMax and s.bankMax > 0 then
        bonusBar:SetMinMaxValues(0, s.bankMax)
        bonusBar:SetValue(s.bank)
        bonusBar:Show()
    else
        bonusBar:Hide()
    end
end

local previousStateChanged = WC.OnStateChanged
WC.OnStateChanged = function()
    if previousStateChanged then previousStateChanged() end
    UpdateButton()
    UpdateBonusBar()
end

-- ---------------------------------------------------------------------------
-- Minimap button
-- ---------------------------------------------------------------------------

local minimap = CreateFrame("Button", "WildCardsMinimapButton", Minimap)
minimap:SetWidth(31)
minimap:SetHeight(31)
minimap:SetFrameStrata("MEDIUM")
minimap:SetFrameLevel(8)
minimap:RegisterForClicks("LeftButtonUp", "RightButtonUp")
minimap:RegisterForDrag("LeftButton")
minimap.icon = minimap:CreateTexture(nil, "BACKGROUND")
minimap.icon:SetTexture("Interface\\Icons\\INV_Misc_Ticket_Darkmoon_01")
minimap.icon:SetWidth(20)
minimap.icon:SetHeight(20)
minimap.icon:SetPoint("TOPLEFT", minimap, "TOPLEFT", 7, -5)
minimap.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
minimap.border = minimap:CreateTexture(nil, "OVERLAY")
minimap.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
minimap.border:SetWidth(53)
minimap.border:SetHeight(53)
minimap.border:SetPoint("TOPLEFT", minimap, "TOPLEFT", 0, 0)
minimap:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local function PlaceMinimapButton()
    local angle = math.rad(WildCardsDB and WildCardsDB.minimapAngle or 200)
    minimap:ClearAllPoints()
    minimap:SetPoint("CENTER", Minimap, "CENTER", 80 * math.cos(angle), 80 * math.sin(angle))
end

minimap:SetScript("OnClick", function()
    if arg1 == "RightButton" then
        if WC.ToggleLobby then WC.ToggleLobby() end
    else
        WC.ToggleDeck()
    end
end)
minimap:SetScript("OnDragStart", function() this.dragging = true end)
minimap:SetScript("OnDragStop", function() this.dragging = false end)
minimap:SetScript("OnUpdate", function()
    if not this.dragging then return end
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = Minimap:GetCenter()
    WildCardsDB.minimapAngle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
    PlaceMinimapButton()
end)
minimap:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_LEFT")
    GameTooltip:AddLine("Wild Cards of Azeroth", 1, 0.82, 0)
    GameTooltip:AddLine("Click: your cards and the card book", 1, 1, 1)
    if WC.role and WC.role ~= "" then
        GameTooltip:AddLine("Right-click: GM menu", 1, 1, 1)
    end
    GameTooltip:AddLine("Drag: move around the minimap", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end)
minimap:SetScript("OnLeave", function() GameTooltip:Hide() end)

WC.AfterLoad(function()
    local saved = WildCardsCharDB.button
    if saved and saved.point then
        button:ClearAllPoints()
        button:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    end
    PlaceMinimapButton()
    UpdateButton()
end)

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local window = UI.Window("WildCardsBookFrame", 660, 500, "Wild Cards")
local tabs = UI.Tabs(window)
local Refresh = {}

local function IconTile(parent, size)
    local tile = CreateFrame("Button", nil, parent)
    tile:SetWidth(size)
    tile:SetHeight(size)
    tile.icon = tile:CreateTexture(nil, "ARTWORK")
    tile.icon:SetPoint("TOPLEFT", tile, "TOPLEFT", 3, -3)
    tile.icon:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -3, 3)
    tile.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    tile.frame = tile:CreateTexture(nil, "OVERLAY")
    tile.frame:SetTexture(TEX .. "IconFrame")
    tile.frame:SetAllPoints(tile)
    tile.rank = tile:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    tile.rank:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -2, 2)
    tile.hover = tile:CreateTexture(nil, "OVERLAY")
    tile.hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    tile.hover:SetBlendMode("ADD")
    tile.hover:SetPoint("TOPLEFT", tile, "TOPLEFT", 3, -3)
    tile.hover:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -3, 3)
    tile.hover:Hide()
    tile:SetScript("OnLeave", function()
        this.hover:Hide()
        GameTooltip:Hide()
    end)
    return tile
end

-- ---------------------------------------------------------------------------
-- Deck: your abilities by class
-- ---------------------------------------------------------------------------

local deckPage = tabs:Add("deck", "Your Deck", function() Refresh.Deck() end)
local DECK_ICON, DECK_GAP, DECK_PER_ROW, DECK_ROWS = 40, 6, 13, 9
local deck = { tiles = {}, headers = {}, offset = 0 }

deck.summary = UI.Label(deckPage, "", "GameFontHighlight")
deck.summary:SetPoint("TOPLEFT", deckPage, "TOPLEFT", 4, -4)
deck.sets = UI.Label(deckPage, "", "GameFontHighlightSmall")
deck.sets:SetPoint("TOPRIGHT", deckPage, "TOPRIGHT", -4, -5)
deck.sets:SetJustifyH("RIGHT")
deck.sets:SetWidth(330)
deck.reader = CreateFrame("Frame", nil, deckPage)
deck.reader:SetPoint("TOPLEFT", deckPage, "TOPLEFT", 0, -20)
deck.reader:SetPoint("RIGHT", deckPage, "RIGHT", 0, 0)
deck.reader:SetHeight(30)
deck.reader.bg = deck.reader:CreateTexture(nil, "BACKGROUND")
deck.reader.bg:SetTexture(UI.WHITE)
deck.reader.bg:SetAllPoints(deck.reader)
deck.reader.bg:SetGradientAlpha("HORIZONTAL", 0.5, 0.25, 0.7, 0.55, 0.5, 0.25, 0.7, 0.05)
deck.reader.icon = deck.reader:CreateTexture(nil, "ARTWORK")
deck.reader.icon:SetTexture("Interface\\Icons\\INV_Misc_Ticket_Tarot_Portal_01")
deck.reader.icon:SetWidth(24)
deck.reader.icon:SetHeight(24)
deck.reader.icon:SetPoint("LEFT", deck.reader, "LEFT", 4, 0)
deck.reader.text = UI.Label(deck.reader, "", "GameFontHighlight")
deck.reader.text:SetPoint("LEFT", deck.reader.icon, "RIGHT", 8, 0)
deck.reader:Hide()
deck.inset = UI.Inset(deckPage)
deck.inset:SetPoint("TOPLEFT", deckPage, "TOPLEFT", 0, -24)
deck.inset:SetPoint("BOTTOMRIGHT", deckPage, "BOTTOMRIGHT", 0, 10)
deck.inset:EnableMouseWheel(true)
deck.inset:SetScript("OnMouseWheel", function()
    deck.offset = max(0, deck.offset - arg1)
    Refresh.Deck()
end)
deck.empty = UI.Label(deck.inset, "No ability cards yet: every level up deals you a pick.", "GameFontDisable")
deck.empty:SetPoint("CENTER", deck.inset, "CENTER", 0, 0)

local function DeckTile(index)
    local tile = deck.tiles[index]
    if tile then return tile end
    tile = IconTile(deck.inset, DECK_ICON)
    tile:SetScript("OnEnter", function()
        this.hover:Show()
        local card = this.card
        if not card then return end
        UI.SpellTooltip(this, card.spellId, card.name, "Rank " .. card.rank)
        local class = WC.CLASS[card.classId]
        local what = card.talent and ("talent, rank " .. card.rank .. "/" .. card.maxRank) or "card"
        GameTooltip:AddLine((class and ("|cff" .. class.hex .. class.name .. "|r ") or "Wild ") .. what)
        if WC.readerPrice then
            GameTooltip:AddLine("Click: the Card Reader unlearns it for " .. WC.MoneyText(WC.readerPrice) .. " (you get the pick back)", 0.8, 0.5, 1, 1)
        end
        GameTooltip:Show()
    end)
    tile:SetScript("OnClick", function()
        if WC.readerPrice and this.card then WC.AskUnlearn(this.card) end
    end)
    deck.tiles[index] = tile
    return tile
end

local function DeckHeader(index)
    local header = deck.headers[index]
    if header then return header end
    header = CreateFrame("Frame", nil, deck.inset)
    header:SetWidth(560)
    header:SetHeight(DECK_ICON)
    header.icon = header:CreateTexture(nil, "ARTWORK")
    header.icon:SetWidth(18)
    header.icon:SetHeight(18)
    header.icon:SetPoint("LEFT", header, "LEFT", 4, -6)
    header.text = header:CreateFontString(nil, "OVERLAY")
    UI.Font(header.text, 14, true)
    header.text:SetPoint("LEFT", header.icon, "RIGHT", 6, 0)
    header.line = header:CreateTexture(nil, "ARTWORK")
    header.line:SetTexture(UI.WHITE)
    header.line:SetHeight(1)
    header.line:SetPoint("LEFT", header.text, "RIGHT", 8, 0)
    header.line:SetPoint("RIGHT", header, "RIGHT", 0, -6)
    deck.headers[index] = header
    return header
end

function Refresh.Deck()
    -- Rows: a header per class, then its icons, DECK_PER_ROW to a row.
    local byClass, classes = {}, {}
    local talents = {}
    for _, card in ipairs(WC.owned) do
        if card.talent then
            tinsert(talents, card)
        else
            local class = WC.CLASS[card.classId] and card.classId or 0
            if not byClass[class] then
                byClass[class] = {}
                tinsert(classes, class)
            end
            tinsert(byClass[class], card)
        end
    end
    local myClass = 0
    for id, class in pairs(WC.CLASS) do
        if class.name == UnitClass("player") then myClass = id end
    end
    table.sort(classes, function(a, b)
        if a == myClass then return true end
        if b == myClass then return false end
        local na, nb = WC.CLASS[a] and WC.CLASS[a].name or "Wild", WC.CLASS[b] and WC.CLASS[b].name or "Wild"
        return na < nb
    end)
    local rows = {}
    for _, class in ipairs(classes) do
        local list = byClass[class]
        table.sort(list, function(a, b) return a.name < b.name end)
        tinsert(rows, { header = class, count = getn(list) })
        for start = 1, getn(list), DECK_PER_ROW do
            local row = { cards = {} }
            for i = start, min(start + DECK_PER_ROW - 1, getn(list)) do tinsert(row.cards, list[i]) end
            tinsert(rows, row)
        end
    end
    if getn(talents) > 0 then
        table.sort(talents, function(a, b)
            if a.classId ~= b.classId then return a.classId < b.classId end
            return a.name < b.name
        end)
        tinsert(rows, { header = -1, count = getn(talents) })
        for start = 1, getn(talents), DECK_PER_ROW do
            local row = { cards = {} }
            for i = start, min(start + DECK_PER_ROW - 1, getn(talents)) do tinsert(row.cards, talents[i]) end
            tinsert(rows, row)
        end
    end
    deck.offset = max(0, min(deck.offset, getn(rows) - DECK_ROWS))
    local ranks = 0
    for _, card in ipairs(WC.owned) do ranks = ranks + card.rank end
    deck.summary:SetText((getn(WC.owned) - getn(talents)) .. " abilities from " .. getn(classes) .. (getn(classes) == 1 and " class" or " classes")
        .. ", " .. getn(talents) .. " talents   |cff888888(" .. ranks .. " ranks in all)|r")
    local chips = {}
    for _, set in ipairs(WC.sets) do
        if set.bonus > 0 then
            tinsert(chips, "|cffffd100" .. set.name .. "|r " .. set.cards .. " |cff40ff40+" .. set.bonus .. "%|r")
        elseif set.nextAt > 0 then
            tinsert(chips, "|cff999999" .. set.name .. " " .. set.cards .. "/" .. set.nextAt .. "|r")
        end
    end
    deck.sets:SetText(getn(chips) > 0 and ("Sets: " .. table.concat(chips, "   ")) or "")
    if WC.readerPrice then
        deck.reader.text:SetText("Card Reader: click a card to unlearn it for " .. WC.MoneyText(WC.readerPrice) .. ". You get its pick back.")
        deck.reader:Show()
        deck.inset:SetPoint("TOPLEFT", deckPage, "TOPLEFT", 0, -54)
    else
        deck.reader:Hide()
        deck.inset:SetPoint("TOPLEFT", deckPage, "TOPLEFT", 0, -24)
    end
    if getn(WC.owned) == 0 then deck.empty:Show() else deck.empty:Hide() end

    local usedTiles, usedHeaders = 0, 0
    for visible = 1, DECK_ROWS do
        local row = rows[deck.offset + visible]
        if not row then break end
        local y = -8 - (visible - 1) * (DECK_ICON + DECK_GAP)
        if row.header then
            usedHeaders = usedHeaders + 1
            local header = DeckHeader(usedHeaders)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", deck.inset, "TOPLEFT", 10, y)
            local class = WC.CLASS[row.header]
            if row.header == -1 then
                header.icon:SetTexture("Interface\\Icons\\Ability_Marksmanship")
                header.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                header.icon:Show()
                header.text:SetText("|cffc080ffTalents|r  |cff888888" .. row.count .. "|r")
            else
                UI.ClassIcon(header.icon, row.header)
                if row.header == 0 then
                    header.icon:SetTexture("Interface\\Icons\\INV_Misc_Ticket_Darkmoon_01")
                    header.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                    header.icon:Show()
                end
                header.text:SetText((class and ("|cff" .. class.hex .. class.name .. "|r") or "|cffffd100Wild and racial|r") .. "  |cff888888" .. row.count .. "|r")
            end
            header.line:SetGradientAlpha("HORIZONTAL", 0.9, 0.7, 0.3, 0.6, 0.9, 0.7, 0.3, 0)
            header:Show()
        else
            for i, card in ipairs(row.cards) do
                usedTiles = usedTiles + 1
                local tile = DeckTile(usedTiles)
                tile.card = card
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", deck.inset, "TOPLEFT", 12 + (i - 1) * (DECK_ICON + DECK_GAP), y)
                tile.icon:SetTexture(WC.SpellIcon(card.iconId))
                tile.icon:SetVertexColor(1, 1, 1)
                if card.talent then
                    tile.rank:SetText(card.rank .. "/" .. card.maxRank)
                    local class = WC.CLASS[card.classId]
                    tile.frame:SetVertexColor(0.8, 0.6, 1)
                else
                    tile.rank:SetText(card.rank > 1 and card.rank or "")
                    tile.frame:SetVertexColor(1, 1, 1)
                end
                tile:Show()
            end
        end
    end
    for i = usedTiles + 1, getn(deck.tiles) do deck.tiles[i]:Hide() end
    for i = usedHeaders + 1, getn(deck.headers) do deck.headers[i]:Hide() end
end

-- ---------------------------------------------------------------------------
-- Card book: every card, silhouettes for the ones not found yet
-- ---------------------------------------------------------------------------

local bookPage = tabs:Add("book", "Card Book", function()
    if not book.asked then
        book.asked = true
        WC.Command("book")
    end
    Refresh.Book()
end)
local BOOK_COLS, BOOK_ROWS = 5, 3
local CELL_W, CELL_H = 100, 112
local bookUI = { cells = {}, classButtons = {} }

-- Class filter down the left side.
local FILTERS = { 0, 1, 2, 3, 4, 5, 7, 8, 9, 11 }
for index, classId in ipairs(FILTERS) do
    local id = classId
    local b = CreateFrame("Button", nil, bookPage)
    b:SetWidth(30)
    b:SetHeight(30)
    b:SetPoint("TOPLEFT", bookPage, "TOPLEFT", 0, -(index - 1) * 34)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
    if id == 0 then
        b.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    else
        UI.ClassIcon(b.icon, id)
    end
    b.frame = b:CreateTexture(nil, "OVERLAY")
    b.frame:SetTexture(TEX .. "IconFrame")
    b.frame:SetAllPoints(b)
    b:SetScript("OnClick", function()
        PlaySound("igMainMenuOptionCheckBoxOn")
        book.class = id
        book.page = 1
        Refresh.Book()
    end)
    b:SetScript("OnEnter", function()
        GameTooltip:SetOwner(this, "ANCHOR_LEFT")
        GameTooltip:AddLine(id == 0 and "All cards" or WC.CLASS[id].name, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.classId = id
    bookUI.classButtons[index] = b
end

bookUI.search = UI.EditBox(bookPage, 200)
bookUI.search:SetPoint("TOPLEFT", bookPage, "TOPLEFT", 44, 0)
bookUI.search:SetScript("OnTextChanged", function()
    book.search = strlower(this:GetText() or "")
    book.page = 1
    Refresh.Book()
end)
bookUI.searchHint = UI.Label(bookPage, "Search", "GameFontDisableSmall")
bookUI.searchHint:SetPoint("LEFT", bookUI.search, "RIGHT", 6, 0)
bookUI.progress = UI.Label(bookPage, "", "GameFontHighlight")
bookUI.progress:SetPoint("TOPRIGHT", bookPage, "TOPRIGHT", -4, -5)
bookUI.progress:SetJustifyH("RIGHT")

bookUI.grid = UI.Inset(bookPage)
bookUI.grid:SetPoint("TOPLEFT", bookPage, "TOPLEFT", 44, -30)
bookUI.grid:SetPoint("BOTTOMRIGHT", bookPage, "BOTTOMRIGHT", 0, 34)
bookUI.grid:EnableMouseWheel(true)
bookUI.grid:SetScript("OnMouseWheel", function()
    book.page = book.page - arg1
    Refresh.Book()
end)

local function BookCell(index)
    local cell = CreateFrame("Button", nil, bookUI.grid)
    cell:SetWidth(CELL_W)
    cell:SetHeight(CELL_H)
    local column, row = mod(index - 1, BOOK_COLS), floor((index - 1) / BOOK_COLS)
    cell:SetPoint("TOPLEFT", bookUI.grid, "TOPLEFT", 14 + column * (CELL_W + 14), -10 - row * (CELL_H + 6))
    cell.bg = cell:CreateTexture(nil, "BACKGROUND")
    cell.bg:SetTexture(TEX .. "CardFront")
    cell.bg:SetTexCoord(0, 1, 0, UI.CARD_V)
    cell.bg:SetAllPoints(cell)
    cell.tint = cell:CreateTexture(nil, "BORDER")
    cell.tint:SetTexture(TEX .. "CardTint")
    cell.tint:SetTexCoord(0, 1, 0, UI.CARD_V)
    cell.tint:SetBlendMode("ADD")
    cell.tint:SetAllPoints(cell)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetWidth(36)
    cell.icon:SetHeight(36)
    cell.icon:SetPoint("TOP", cell, "TOP", 0, -14)
    cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    cell.iconFrame = cell:CreateTexture(nil, "OVERLAY")
    cell.iconFrame:SetTexture(TEX .. "IconFrame")
    cell.iconFrame:SetWidth(46)
    cell.iconFrame:SetHeight(46)
    cell.iconFrame:SetPoint("CENTER", cell.icon, "CENTER", 0, 0)
    cell.name = cell:CreateFontString(nil, "OVERLAY")
    UI.Font(cell.name, 10, false)
    cell.name:SetWidth(CELL_W - 12)
    cell.name:SetHeight(26)
    cell.name:SetPoint("TOP", cell.icon, "BOTTOM", 0, -6)
    cell.info = cell:CreateFontString(nil, "OVERLAY")
    UI.Font(cell.info, 9, false)
    cell.info:SetPoint("BOTTOM", cell, "BOTTOM", 0, 10)
    cell.check = cell:CreateTexture(nil, "OVERLAY")
    cell.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    cell.check:SetWidth(20)
    cell.check:SetHeight(20)
    cell.check:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -2, -2)
    cell.hover = cell:CreateTexture(nil, "OVERLAY")
    cell.hover:SetTexture(TEX .. "CardFlash")
    cell.hover:SetTexCoord(0, 1, 0, UI.CARD_V)
    cell.hover:SetBlendMode("ADD")
    cell.hover:SetAllPoints(cell)
    cell.hover:SetAlpha(0.12)
    cell.hover:Hide()
    cell:SetScript("OnEnter", function()
        this.hover:Show()
        local card = this.card
        if not card then return end
        if card.seen then
            UI.SpellTooltip(this, card.spellId, card.name)
        else
            GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Undiscovered card", 0.6, 0.6, 0.6)
        end
        local class = WC.CLASS[card.classId]
        local rarity = WC.RARITY[card.rarity] or WC.RARITY[0]
        local kinds = { t = "talent", r = "racial card", a = "card", c = "Wild Card ability", e = "evolution (fuses two cards)",
            k = "class spell", x = "ultimate" }
        GameTooltip:AddLine("|cff" .. rarity.hex .. rarity.name .. "|r" .. (class and (" |cff" .. class.hex .. class.name .. "|r") or "")
            .. " " .. (kinds[card.kind] or "card") .. ", from level " .. card.minLevel, 1, 1, 1)
        local owned = WC.ownedById[card.cardId]
        if owned then GameTooltip:AddLine("In your deck: rank " .. owned.rank, 0.25, 1, 0.25) end
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function()
        this.hover:Hide()
        GameTooltip:Hide()
    end)
    bookUI.cells[index] = cell
    return cell
end
for index = 1, BOOK_COLS * BOOK_ROWS do BookCell(index) end

bookUI.prev = UI.Button(bookPage, "<", 32, function() book.page = book.page - 1 Refresh.Book() end)
bookUI.prev:SetPoint("BOTTOMLEFT", bookPage, "BOTTOMLEFT", 44, 4)
bookUI.next = UI.Button(bookPage, ">", 32, function() book.page = book.page + 1 Refresh.Book() end)
bookUI.next:SetPoint("BOTTOMRIGHT", bookPage, "BOTTOMRIGHT", 0, 4)
bookUI.pageText = UI.Label(bookPage, "", "GameFontNormal")
bookUI.pageText:SetPoint("BOTTOM", bookPage, "BOTTOM", 22, 9)

function Refresh.Book()
    for _, b in ipairs(bookUI.classButtons) do
        if b.classId == book.class then b.frame:SetVertexColor(1, 1, 1) b.icon:SetAlpha(1)
        else b.frame:SetVertexColor(0.5, 0.45, 0.4) b.icon:SetAlpha(0.6) end
    end
    local shown, seenCount = {}, 0
    for _, card in ipairs(book.cards) do
        card.seen = WC.Seen(card.cardId) or WC.ownedById[card.cardId] ~= nil
        if card.seen then seenCount = seenCount + 1 end
        if (book.class == 0 or card.classId == book.class)
            and (book.search == "" or (card.seen and strfind(strlower(card.name), book.search, 1, true))) then
            tinsert(shown, card)
        end
    end
    bookUI.progress:SetText("Discovered |cffffd100" .. seenCount .. "|r / " .. getn(book.cards))
    local perPage = BOOK_COLS * BOOK_ROWS
    local pages = max(1, ceil(getn(shown) / perPage))
    book.page = max(1, min(book.page, pages))
    bookUI.pageText:SetText(getn(book.cards) == 0 and "Loading the card book..." or ("Page " .. book.page .. " / " .. pages))
    if book.page > 1 then bookUI.prev:Enable() else bookUI.prev:Disable() end
    if book.page < pages then bookUI.next:Enable() else bookUI.next:Disable() end
    for index = 1, perPage do
        local cell, card = bookUI.cells[index], shown[(book.page - 1) * perPage + index]
        cell.card = card
        if card then
            local rarity = WC.RARITY[card.rarity] or WC.RARITY[0]
            local owned = WC.ownedById[card.cardId]
            cell.icon:SetTexture(WC.SpellIcon(card.iconId))
            if card.seen then
                cell.icon:SetVertexColor(1, 1, 1)
                cell.name:SetText(card.name)
                cell.name:SetTextColor(rarity.r, rarity.g, rarity.b)
                if card.rarity == 0 then cell.name:SetTextColor(1, 0.95, 0.85) end
                cell.tint:SetVertexColor(rarity.r, rarity.g, rarity.b)
                cell.tint:SetAlpha(card.rarity == 0 and 0.08 or 0.3)
                cell.bg:SetVertexColor(1, 1, 1)
                cell.iconFrame:SetVertexColor(1, 1, 1)
            else
                cell.icon:SetTexture(WC.UNKNOWN_ICON)    -- not found yet
                cell.icon:SetVertexColor(0.3, 0.27, 0.24)
                cell.name:SetText("? ? ?")
                cell.name:SetTextColor(0.45, 0.42, 0.38)
                cell.tint:SetAlpha(0)
                cell.bg:SetVertexColor(0.55, 0.55, 0.55)
                cell.iconFrame:SetVertexColor(0.45, 0.45, 0.45)
            end
            local class = WC.CLASS[card.classId]
            local tags = { t = "|cffc080ffTalent|r ", r = "|cffffd100Racial|r ", c = "|cffffd100Wild Card|r ", e = "|cffff8000Evolution|r ",
                k = "|cffffd100Class Spell|r ", x = "|cffff8000Ultimate|r " }
            local tag = tags[card.kind] or ""
            cell.info:SetText(tag .. (class and ("|cff" .. class.hex .. class.name .. "|r") or ((card.kind == "a") and "|cffffd100Wild|r" or "")) .. "  |cff888888L" .. card.minLevel .. "|r")
            if owned then cell.check:Show() else cell.check:Hide() end
            cell:Show()
        else
            cell:Hide()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Stats: your stat card totals
-- ---------------------------------------------------------------------------

local statsPage = tabs:Add("stats", "Stat Cards", function() Refresh.Stats() end)
local statsUI = { rows = {} }
statsUI.summary = UI.Label(statsPage, "", "GameFontHighlight")
statsUI.summary:SetPoint("TOPLEFT", statsPage, "TOPLEFT", 4, -4)
statsUI.inset = UI.Inset(statsPage)
statsUI.inset:SetPoint("TOPLEFT", statsPage, "TOPLEFT", 0, -24)
statsUI.inset:SetPoint("BOTTOMRIGHT", statsPage, "BOTTOMRIGHT", 0, 10)
statsUI.empty = UI.Label(statsUI.inset, "No stat cards yet: you get a stat pick every few levels.", "GameFontDisable")
statsUI.empty:SetPoint("CENTER", statsUI.inset, "CENTER", 0, 0)

local function StatRow(index)
    local row = statsUI.rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, statsUI.inset)
    row:SetWidth(290)
    row:SetHeight(36)
    local column, line = mod(index - 1, 2), floor((index - 1) / 2)
    row:SetPoint("TOPLEFT", statsUI.inset, "TOPLEFT", 14 + column * 302, -12 - line * 42)
    row.tile = IconTile(row, 34)
    row.tile:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name = row:CreateFontString(nil, "OVERLAY")
    UI.Font(row.name, 13, false)
    row.name:SetPoint("TOPLEFT", row.tile, "TOPRIGHT", 8, -2)
    row.value = row:CreateFontString(nil, "OVERLAY")
    UI.Font(row.value, 16, true)
    row.value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -1)
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetTexture(TEX .. "Bar")
    row.bar:SetHeight(6)
    row.bar:SetPoint("BOTTOMLEFT", row.tile, "BOTTOMRIGHT", 8, 3)
    row.track = row:CreateTexture(nil, "BORDER")
    row.track:SetTexture(UI.WHITE)
    row.track:SetVertexColor(0, 0, 0, 0.6)
    row.track:SetHeight(6)
    row.track:SetPoint("BOTTOMLEFT", row.tile, "BOTTOMRIGHT", 8, 3)
    row.track:SetWidth(240)
    row.cards = row:CreateFontString(nil, "OVERLAY")
    UI.Font(row.cards, 9, false)
    row.cards:SetTextColor(0.6, 0.6, 0.6)
    row.cards:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 10)
    statsUI.rows[index] = row
    return row
end

function Refresh.Stats()
    local cards = 0
    for index, stat in ipairs(WC.stats) do
        local row = StatRow(index)
        local value = tonumber(stat.total) or 0
        row.tile.icon:SetTexture(WC.STAT_ICON[stat.statId] or WC.UNKNOWN_ICON)
        row.name:SetText(stat.name)
        row.value:SetText((value >= 0 and "|cff40ff40+" or "|cffff4040") .. WC.Num(value) .. "%|r")
        row.cards:SetText(stat.cards .. (stat.cards == 1 and " card" or " cards"))
        row.bar:SetWidth(max(1, min(240, 240 * math.abs(value) / 100)))
        if value >= 0 then row.bar:SetVertexColor(0.3, 0.9, 0.35) else row.bar:SetVertexColor(0.95, 0.25, 0.2) end
        row:Show()
        cards = cards + stat.cards
    end
    for index = getn(WC.stats) + 1, getn(statsUI.rows) do statsUI.rows[index]:Hide() end
    statsUI.summary:SetText(cards .. " stat cards picked")
    if getn(WC.stats) == 0 then statsUI.empty:Show() else statsUI.empty:Hide() end
end

-- ---------------------------------------------------------------------------
-- Opening, refreshing, protocol
-- ---------------------------------------------------------------------------

function WC.ToggleDeck(tab)
    if window:IsShown() and not tab then
        window:Hide()
    else
        window:Show()
        tabs:Select(tab or tabs.selected or "deck")
    end
end

function WC.MoneyText(copper)
    local gold, silver = floor(copper / 10000), mod(floor(copper / 100), 100)
    return (gold > 0 and (gold .. "|cffffd100g|r ") or "") .. silver .. "|cffc7c7cfs|r"
end

-- At a Card Reader the deck becomes the unlearn list (WC~reader~<price>).
function WC.AskUnlearn(card)
    StaticPopupDialogs["WILDCARDS_UNLEARN"] = {
        text = "Unlearn " .. card.name .. "? The Card Reader takes " .. WC.MoneyText(WC.readerPrice)
            .. " and gives you a new " .. (card.talent and "talent" or "ability") .. " pick instead.",
        button1 = YES, button2 = NO,
        OnAccept = function() WC.Command("unlearn " .. card.cardId) end,
        timeout = 0, whileDead = 1, hideOnEscape = 1,
    }
    StaticPopup_Show("WILDCARDS_UNLEARN")
end

WC.On("reader", function(f)
    WC.readerPrice = tonumber(f[2])
    WC.ToggleDeck("deck")
    if tabs.selected == "deck" then Refresh.Deck() end
end)

local gossipWatch = CreateFrame("Frame")
gossipWatch:RegisterEvent("GOSSIP_SHOW")
gossipWatch:RegisterEvent("GOSSIP_CLOSED")
gossipWatch:SetScript("OnEvent", function()
    if event == "GOSSIP_SHOW" and UnitName("npc") == "Card Reader" then
        if GossipFrame then HideUIPanel(GossipFrame) end
        WC.Command("reader")
    end
end)

window:SetScript("OnHide", function()
    PlaySound("igCharacterInfoClose")
    if WC.readerPrice then
        WC.readerPrice = nil
        if CloseGossip then CloseGossip() end
    end
end)

function WC.ShowBook()
    WC.ToggleDeck("book")
end

tinsert(WC.OnCardsChanged, function()
    if not window:IsShown() then return end
    if tabs.selected == "deck" then Refresh.Deck()
    elseif tabs.selected == "book" then Refresh.Book()
    elseif tabs.selected == "stats" then Refresh.Stats() end
end)

WC.On("book", function(f)
    if f[2] == "begin" then
        book.incoming = {}
    elseif f[2] == "end" and book.incoming then
        book.cards = book.incoming
        book.incoming = nil
        table.sort(book.cards, function(a, b)
            if a.classId ~= b.classId then return a.classId < b.classId end
            if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
            return a.name < b.name
        end)
        if window:IsShown() and tabs.selected == "book" then Refresh.Book() end
    end
end)

WC.On("bk", function(f)
    if book.incoming then
        tinsert(book.incoming, {
            cardId = tonumber(f[2]) or 0,
            spellId = tonumber(f[3]) or 0,
            classId = tonumber(f[4]) or 0,
            iconId = tonumber(f[5]) or 0,
            rarity = tonumber(f[6]) or 0,
            minLevel = tonumber(f[7]) or 1,
            name = f[8] or "?",
            kind = f[9] or "a",
        })
    end
end)
