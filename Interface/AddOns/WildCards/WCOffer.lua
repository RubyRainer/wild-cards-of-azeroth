-- Wild Cards of Azeroth: the card pick screen.
--
-- The server deals an offer (WC~offer, WC~opt lines, WC~offerend); this
-- shows it as big cards that flip in. Click a card or press its number to
-- pick it. Reroll re-deals, Banish removes a card from your pool for good,
-- Skip takes gold instead, and Later (or Escape) closes the screen and keeps
-- the pick waiting. In combat the screen waits until the fight is over.

local CARD_WIDTH, CARD_HEIGHT, CARD_GAP = 172, 258, 16
local FLIP_TIME, FLIP_STAGGER = 0.22, 0.07
-- A key or click this soon after the screen opens was meant for something
-- else (an action bar key pressed as the offer appeared): ignore it.
local INPUT_GRACE = 0.5
local WHITE = "Interface\\Buttons\\WHITE8X8"

local offer = { kind = nil, options = {}, skipGold = 0 }
local incoming
local picking = false
local banishing = false
local wanted = false    -- an offer is waiting to be shown (e.g. after combat)

local frame = CreateFrame("Frame", "WildCardsOfferFrame", UIParent)
frame:SetAllPoints(UIParent)
frame:SetFrameStrata("DIALOG")
frame:EnableMouse(true)
frame:EnableKeyboard(true)
frame:Hide()

frame.dim = frame:CreateTexture(nil, "BACKGROUND")
frame.dim:SetAllPoints(frame)
frame.dim:SetTexture(0, 0, 0, 0.6)

frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
frame.title:SetPoint("CENTER", frame, "CENTER", 0, 215)

frame.subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
frame.subtitle:SetPoint("TOP", frame.title, "BOTTOM", 0, -8)

frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
frame.hint:SetPoint("CENTER", frame, "CENTER", 0, -205)

local function Money(copper)
    local gold, silver, rest = floor(copper / 10000), mod(floor(copper / 100), 100), mod(copper, 100)
    local text = ""
    if gold > 0 then text = text .. gold .. "g " end
    if silver > 0 or gold > 0 then text = text .. silver .. "s " end
    return text .. rest .. "c"
end

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

local cards = {}

local function CardTooltip(card)
    local option = offer.options[card.index]
    if not option then
        return
    end
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    if option.kind == "a" then
        -- The game's own spell tooltip when the client supports enchant links.
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. option.spellId)
        if not ok or GameTooltip:NumLines() == 0 then
            GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
            GameTooltip:AddLine(option.name, 1, 1, 1)
            GameTooltip:AddLine(option.info, 0.8, 0.8, 0.8, 1)
        end
    else
        GameTooltip:AddLine(option.name, 1, 1, 1)
        GameTooltip:AddLine("Permanently raises " .. option.name .. " by " .. option.value .. "%.", 0.1, 1, 0.1, 1)
        if option.curseName ~= "" then
            GameTooltip:AddLine("Cursed: lowers " .. option.curseName .. " by " .. strsub(option.curseValue, 2) .. "%.", 1, 0.2, 0.2, 1)
        end
    end
    if banishing then
        GameTooltip:AddLine("Click to banish this card for good.", 1, 0.3, 0.3)
    end
    GameTooltip:Show()
end

local function PaintCard(card)
    local option = offer.options[card.index]
    local color = WC.RARITY[option and option.rarity or 0] or WC.RARITY[0]
    if banishing and option and option.kind == "a" then
        card:SetBackdropBorderColor(1, 0.2, 0.15)
        card.band:SetVertexColor(1, 0.2, 0.15, 0.85)
    elseif card.hover then
        card:SetBackdropBorderColor(1, 0.82, 0)
        card.band:SetVertexColor(color.r, color.g, color.b, 1)
    else
        card:SetBackdropBorderColor(color.r, color.g, color.b)
        card.band:SetVertexColor(color.r, color.g, color.b, 0.75)
    end
end

local function Choose(index)
    local option = offer.options[index]
    if not option or picking or GetTime() - (frame.shownAt or 0) < INPUT_GRACE then
        return
    end
    if banishing then
        if option.kind ~= "a" then
            return
        end
        banishing = false
        picking = true
        WC.Command("banish " .. index)
        return
    end
    picking = true
    PlaySound("igMainMenuOptionCheckBoxOn")
    WC.Command("pick " .. index)
end

local function NewCard(index)
    local card = CreateFrame("Button", "WildCardsOfferCard" .. index, frame)
    card.index = index
    card:SetWidth(CARD_WIDTH)
    card:SetHeight(CARD_HEIGHT)
    card:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    card:SetBackdropColor(0.07, 0.05, 0.04, 0.97)

    card.band = card:CreateTexture(nil, "BORDER")
    card.band:SetTexture(WHITE)
    card.band:SetPoint("TOPLEFT", card, "TOPLEFT", 5, -5)
    card.band:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -5)
    card.band:SetHeight(20)

    card.number = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.number:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -9)
    card.number:SetText(index)

    card.kind = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.kind:SetPoint("TOP", card, "TOP", 4, -9)

    card.iconBorder = card:CreateTexture(nil, "ARTWORK")
    card.iconBorder:SetTexture(WHITE)
    card.iconBorder:SetVertexColor(0, 0, 0, 1)
    card.iconBorder:SetWidth(60)
    card.iconBorder:SetHeight(60)
    card.iconBorder:SetPoint("TOP", card, "TOP", 0, -36)

    card.icon = card:CreateTexture(nil, "OVERLAY")
    card.icon:SetWidth(56)
    card.icon:SetHeight(56)
    card.icon:SetPoint("CENTER", card.iconBorder, "CENTER", 0, 0)
    card.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    card.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    card.name:SetPoint("TOP", card.iconBorder, "BOTTOM", 0, -10)
    card.name:SetWidth(CARD_WIDTH - 20)

    card.value = card:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    card.value:SetPoint("TOP", card.name, "BOTTOM", 0, -10)

    card.line1 = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.line1:SetPoint("TOP", card.name, "BOTTOM", 0, -8)
    card.line1:SetWidth(CARD_WIDTH - 20)

    card.line2 = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.line2:SetPoint("TOP", card.line1, "BOTTOM", 0, -6)
    card.line2:SetWidth(CARD_WIDTH - 20)

    card.curse = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.curse:SetPoint("BOTTOM", card, "BOTTOM", 0, 34)
    card.curse:SetWidth(CARD_WIDTH - 20)
    card.curse:SetTextColor(1, 0.25, 0.2)

    card.rarity = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.rarity:SetPoint("BOTTOM", card, "BOTTOM", 0, 12)

    card:RegisterForClicks("LeftButtonUp")
    card:SetScript("OnClick", function() Choose(this.index) end)
    card:SetScript("OnEnter", function()
        this.hover = true
        PaintCard(this)
        CardTooltip(this)
    end)
    card:SetScript("OnLeave", function()
        this.hover = false
        PaintCard(this)
        GameTooltip:Hide()
    end)
    cards[index] = card
    return card
end

local function FillCard(card, option)
    local color = WC.RARITY[option.rarity] or WC.RARITY[0]
    card.name:SetText(option.name)
    card.name:SetTextColor(color.r, color.g, color.b)
    card.rarity:SetText("|cff" .. color.hex .. color.name .. "|r")
    card.value:SetText("")
    card.line1:SetText("")
    card.line2:SetText("")
    card.curse:SetText("")

    if option.kind == "a" then
        card.icon:SetTexture(WC.SpellIcon(option.iconId))
        local class = WC.CLASS[option.classId]
        local owner = class and ("|cff" .. class.hex .. class.name .. "|r") or "Wild"
        if option.rankFrom > 0 then
            card.kind:SetText("|cff20ff20RANK UP|r")
            card.line1:SetText("Rank " .. option.rankFrom .. "  >  |cff20ff20Rank " .. option.rankTo .. "|r")
        else
            card.kind:SetText("|cff20ff20NEW|r  " .. owner)
            card.line1:SetText("Rank " .. option.rankTo)
        end
        card.line2:SetText(option.info)
    else
        card.icon:SetTexture(WC.STAT_ICON[option.statId] or WC.UNKNOWN_ICON)
        card.kind:SetText(option.curseName ~= "" and "|cffff4040CURSED|r" or "|cffffd100STAT CARD|r")
        card.value:SetText("|cff20ff20+" .. option.value .. "%|r")
        if option.curseName ~= "" then
            card.curse:SetText(option.curseValue .. "% " .. option.curseName)
        end
    end
    PaintCard(card)
end

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

local function Button(name, label, x, onClick)
    local button = CreateFrame("Button", "WildCardsOffer" .. name, frame, "UIPanelButtonTemplate")
    button:SetWidth(130)
    button:SetHeight(26)
    button:SetPoint("CENTER", frame, "CENTER", x, -175)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

local function Close()
    frame:Hide()
end

frame.reroll = Button("Reroll", "Reroll", -210, function()
    if picking then return end
    banishing = false
    picking = true
    WC.Command("reroll")
end)
frame.banish = Button("Banish", "Banish", -70, function()
    if picking then return end
    banishing = not banishing
    for index = 1, getn(offer.options) do
        PaintCard(cards[index])
    end
    WC.UpdateOfferButtons()
end)
frame.skip = Button("Skip", "Skip", 70, function()
    if picking then return end
    banishing = false
    picking = true
    WC.Command("skip")
end)
frame.later = Button("Later", "Later", 210, function()
    banishing = false
    wanted = false
    Close()
end)

function WC.UpdateOfferButtons()
    local s = WC.state
    frame.reroll:SetText("Reroll (" .. s.rerolls .. ")")
    if s.rerolls > 0 then frame.reroll:Enable() else frame.reroll:Disable() end
    frame.banish:SetText(banishing and "Cancel" or ("Banish (" .. s.banishes .. ")"))
    if offer.kind == "a" and (s.banishes > 0 or banishing) then frame.banish:Enable() else frame.banish:Disable() end
    frame.skip:SetText("Skip (+" .. Money(offer.skipGold) .. ")")
    local waiting = s.abilityPicks + s.statPicks
    if banishing then
        frame.hint:SetText("|cffff6060Click a card to banish it from your pool for good.|r")
    else
        frame.hint:SetText("Press 1-" .. getn(offer.options) .. " or click a card.  " .. (waiting > 1 and (waiting .. " picks waiting.") or ""))
    end
end

-- ---------------------------------------------------------------------------
-- Showing
-- ---------------------------------------------------------------------------

local function Layout()
    local count = getn(offer.options)
    local total = count * CARD_WIDTH + (count - 1) * CARD_GAP
    for index = 1, max(count, getn(cards)) do
        local card = cards[index] or (offer.options[index] and NewCard(index))
        if card then
            if offer.options[index] then
                card.x = -total / 2 + CARD_WIDTH / 2 + (index - 1) * (CARD_WIDTH + CARD_GAP)
                card.flip = -(index - 1) * FLIP_STAGGER
                card.hover = false
                FillCard(card, offer.options[index])
                card:SetAlpha(0)
                card:Show()
            else
                card:Hide()
            end
        end
    end
end

local function Show()
    if getn(offer.options) == 0 then
        return
    end
    if UnitAffectingCombat("player") then
        wanted = true   -- shown when the fight ends
        return
    end
    wanted = false
    if offer.kind == "a" then
        frame.title:SetText("Level Up!")
        frame.subtitle:SetText("Choose an ability card")
    else
        frame.title:SetText("Stat Card")
        frame.subtitle:SetText("Choose a permanent stat upgrade")
    end
    Layout()
    WC.UpdateOfferButtons()
    local best = 0
    for _, option in ipairs(offer.options) do
        best = max(best, option.rarity)
    end
    PlaySound(best >= 2 and "igQuestListComplete" or "igQuestListOpen")
    if not frame:IsShown() then
        frame.shownAt = GetTime()
    end
    frame:Show()
end

-- The flip: each card fades and grows into place, one after another.
frame:SetScript("OnUpdate", function()
    for index = 1, getn(offer.options) do
        local card = cards[index]
        if card and card.flip and card.flip < FLIP_TIME then
            card.flip = card.flip + arg1
            local t = max(0, min(1, card.flip / FLIP_TIME))
            local ease = 1 - (1 - t) * (1 - t)
            local scale = 0.6 + 0.4 * ease
            card:SetScale(scale)
            card:SetAlpha(ease)
            card:ClearAllPoints()
            card:SetPoint("CENTER", frame, "CENTER", card.x / scale, (20 - 30 * (1 - ease)) / scale)
        end
    end
end)

frame:SetScript("OnKeyDown", function()
    local key = arg1
    if key == "ESCAPE" then
        if banishing then
            banishing = false
            for index = 1, getn(offer.options) do PaintCard(cards[index]) end
            WC.UpdateOfferButtons()
        else
            wanted = false
            Close()
        end
        return
    end
    local number = tonumber(key)
    if number and number >= 1 and number <= getn(offer.options) then
        Choose(number)
    end
end)

frame:SetScript("OnHide", function()
    GameTooltip:Hide()
end)

local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function()
    if wanted then
        Show()
    end
end)

-- ---------------------------------------------------------------------------
-- Protocol
-- ---------------------------------------------------------------------------

WC.On("offer", function(f)
    incoming = { kind = f[2], options = {}, skipGold = tonumber(f[4]) or 0 }
end)

WC.On("opt", function(f)
    if not incoming then
        return
    end
    local index = tonumber(f[2]) or 0
    local option = { kind = f[3] }
    if f[3] == "a" then
        option.cardId = tonumber(f[4]) or 0
        option.spellId = tonumber(f[5]) or 0
        option.rankFrom = tonumber(f[6]) or 0
        option.rankTo = tonumber(f[7]) or 1
        option.rarity = tonumber(f[8]) or 0
        option.classId = tonumber(f[9]) or 0
        option.iconId = tonumber(f[10]) or 0
        local school = WC.SCHOOL[tonumber(f[11]) or 0] or ""
        local powerType = tonumber(f[12]) or 0
        local cost = tonumber(f[13]) or 0
        option.name = f[14] or "?"
        if powerType == 1 then cost = floor(cost / 10) end
        option.info = school .. (cost > 0 and ("  -  " .. cost .. " " .. (WC.POWER[powerType] or "")) or "")
    else
        option.statId = tonumber(f[4]) or 0
        option.rarity = tonumber(f[5]) or 0
        option.value = f[6] or "0"
        option.curseStat = tonumber(f[7]) or 0
        option.curseValue = f[8] or "0"
        option.name = f[9] or "?"
        option.curseName = f[10] or ""
    end
    incoming.options[index] = option
end)

WC.On("offerend", function()
    if not incoming then
        return
    end
    offer = incoming
    incoming = nil
    picking = false
    banishing = false
    Show()
end)

WC.On("closed", function()
    offer = { kind = nil, options = {}, skipGold = 0 }
    picking = false
    banishing = false
    wanted = false
    Close()
end)

WC.On("err", function()
    picking = false
    if frame:IsShown() then
        WC.UpdateOfferButtons()
    end
end)

function WC.OfferWaiting()
    return getn(offer.options) > 0
end

function WC.ShowOffer()
    if getn(offer.options) > 0 then
        Show()
    else
        WC.Command("open")
    end
end

local previousStateChanged = WC.OnStateChanged
WC.OnStateChanged = function()
    if previousStateChanged then previousStateChanged() end
    if frame:IsShown() then
        WC.UpdateOfferButtons()
    end
end
