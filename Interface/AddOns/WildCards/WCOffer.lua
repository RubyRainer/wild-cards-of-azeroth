-- Wild Cards of Azeroth: the card pick screen.
--
-- The server deals an offer (WC~offer, WC~opt lines, WC~offerend); this shows
-- it as big cards that land face down and flip over one after another, with a
-- glow in their rarity's colour. Rare and better cards catch the light, and a
-- Legendary sends out rays. Click a card or press its number to pick it.
-- Reroll re-deals, Banish removes a card from your pool for good, Skip takes
-- gold instead, and Later (or Escape) closes the screen and keeps the pick
-- waiting. In combat the screen waits until the fight is over.

local UI = WC.UI
local TEX = UI.TEX

local CARD_W, CARD_H, CARD_GAP = 190, 290, 22
-- The flip, per card: land face down, close, open face up, show the face.
local LAND, CLOSE, OPEN, FACE = 0.26, 0.11, 0.11, 0.18
local STAGGER = 0.13
local INPUT_GRACE = 0.6     -- a key or click this soon after the screen opens was meant for something else
local NEXT_OFFER_DELAY = 0.45

local RARITY_SOUND = { [0] = "igQuestListOpen", [1] = "igQuestListComplete", [2] = "QUESTCOMPLETED", [3] = "LEVELUP" }
local GLOW_ALPHA = { [0] = 0.30, [1] = 0.55, [2] = 0.75, [3] = 0.95 }

local offer = { kind = nil, options = {}, skipGold = 0 }
local incoming
local picking, pickedAt, pickedIndex = false, 0, nil
local banishing = false
local wanted = false        -- an offer is waiting to be shown (after combat, or after the pick animation)
local revealSoundPlayed = false

-- ---------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------

local frame = CreateFrame("Frame", "WildCardsOfferFrame", UIParent)
frame:SetAllPoints(UIParent)
frame:SetFrameStrata("DIALOG")
frame:EnableMouse(true)
frame:EnableKeyboard(true)
frame:Hide()

frame.dim = frame:CreateTexture(nil, "BACKGROUND")
frame.dim:SetAllPoints(frame)
frame.dim:SetTexture(0, 0, 0, 0.5)

frame.vignette = frame:CreateTexture(nil, "BACKGROUND")
frame.vignette:SetAllPoints(frame)
frame.vignette:SetTexture(TEX .. "Vignette")

frame.banner = frame:CreateTexture(nil, "ARTWORK")
frame.banner:SetTexture(TEX .. "TitleBanner")
frame.banner:SetWidth(440)
frame.banner:SetHeight(110)
frame.banner:SetPoint("CENTER", frame, "CENTER", 0, 238)

frame.title = frame:CreateFontString(nil, "OVERLAY")
UI.Font(frame.title, 30, true, "")
frame.title:SetTextColor(1, 0.84, 0.40)
frame.title:SetShadowOffset(2, -2)
frame.title:SetShadowColor(0, 0, 0, 1)
frame.title:SetPoint("CENTER", frame.banner, "CENTER", 0, 3)

frame.subtitle = frame:CreateFontString(nil, "OVERLAY")
UI.Font(frame.subtitle, 14, false)
frame.subtitle:SetTextColor(0.92, 0.88, 0.78)
frame.subtitle:SetShadowOffset(1, -1)
frame.subtitle:SetPoint("TOP", frame.banner, "BOTTOM", 0, 10)

frame.waiting = frame:CreateFontString(nil, "OVERLAY")
UI.Font(frame.waiting, 12, false)
frame.waiting:SetTextColor(0.55, 0.85, 1)
frame.waiting:SetPoint("TOP", frame.subtitle, "BOTTOM", 0, -4)

frame.hint = frame:CreateFontString(nil, "OVERLAY")
UI.Font(frame.hint, 12, false)
frame.hint:SetTextColor(0.75, 0.72, 0.65)
frame.hint:SetPoint("CENTER", frame, "CENTER", 0, -CARD_H / 2 - 76)

local function Money(copper)
    local gold, silver, rest = floor(copper / 10000), mod(floor(copper / 100), 100), mod(copper, 100)
    local text = ""
    if gold > 0 then text = text .. gold .. "|cffffd100g|r " end
    if silver > 0 or gold > 0 then text = text .. silver .. "|cffc7c7cfs|r " end
    return text .. rest .. "|cffeda55fc|r"
end

local function Ease(t) return 1 - (1 - t) * (1 - t) end
local function EaseBack(t)
    local c = 1.7
    t = t - 1
    return 1 + (c + 1) * t * t * t + c * t * t
end

-- ---------------------------------------------------------------------------
-- Cards
-- ---------------------------------------------------------------------------

local cards = {}

local function CardTooltip(card)
    local option = offer.options[card.index]
    if not option or not card.revealed then
        return
    end
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    if option.kind ~= "s" then
        UI.SpellTooltip(card, option.spellId, option.name, option.info)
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

local function GlowColor(card)
    local option = offer.options[card.index]
    if banishing and option and option.kind ~= "s" then
        return 1, 0.15, 0.1, 0.9
    end
    local color = WC.RARITY[option and option.rarity or 0] or WC.RARITY[0]
    local r, g, b = color.r, color.g, color.b
    if option and option.rarity == 0 then
        r, g, b = 0.95, 0.80, 0.45      -- commons glow a soft gold
    end
    local alpha = GLOW_ALPHA[option and option.rarity or 0] or 0.3
    if card.hover then
        alpha = min(1, alpha + 0.35)
    end
    return r, g, b, alpha
end

local function Choose(index)
    local option = offer.options[index]
    local card = cards[index]
    if not option or picking or not card or not card.revealed or GetTime() - (frame.shownAt or 0) < INPUT_GRACE then
        return
    end
    if banishing then
        if option.kind == "s" then
            return
        end
        banishing = false
        picking = true
        PlaySound("igQuestFailed")
        WC.Command("banish " .. index)
        return
    end
    picking, pickedAt, pickedIndex = true, GetTime(), index
    card.pickT = 0
    PlaySound(option.rarity >= 3 and "LEVELUP" or "igMainMenuOptionCheckBoxOn")
    WC.Command("pick " .. index)
end

local function NewCard(index)
    local card = CreateFrame("Button", "WildCardsOfferCard" .. index, frame)
    card.index = index
    card:SetWidth(CARD_W)
    card:SetHeight(CARD_H)

    -- Behind the card: rays (Legendary) and the rarity glow.
    card.rays = card:CreateTexture(nil, "BACKGROUND")
    card.rays:SetTexture(TEX .. "Rays")
    card.rays:SetBlendMode("ADD")
    card.rays:SetWidth(470)
    card.rays:SetHeight(470)
    card.rays:SetPoint("CENTER", card, "CENTER", 0, 0)
    card.rays:Hide()

    card.glow = card:CreateTexture(nil, "BACKGROUND")
    card.glow:SetTexture(TEX .. "CardGlow")
    card.glow:SetBlendMode("ADD")
    card.glow:SetWidth(270)
    card.glow:SetHeight(540)
    card.glow:SetPoint("CENTER", card, "CENTER", 0, -64)

    card.back = card:CreateTexture(nil, "BORDER")
    card.back:SetTexture(TEX .. "CardBack")
    card.back:SetTexCoord(0, 1, 0, UI.CARD_V)
    card.back:SetAllPoints(card)

    card.front = card:CreateTexture(nil, "BORDER")
    card.front:SetTexture(TEX .. "CardFront")
    card.front:SetTexCoord(0, 1, 0, UI.CARD_V)
    card.front:SetAllPoints(card)

    card.tint = card:CreateTexture(nil, "ARTWORK")
    card.tint:SetTexture(TEX .. "CardTint")
    card.tint:SetTexCoord(0, 1, 0, UI.CARD_V)
    card.tint:SetAllPoints(card)
    card.tint:SetBlendMode("ADD")

    card.shine = card:CreateTexture(nil, "OVERLAY")
    card.shine:SetTexture(TEX .. "Shine")
    card.shine:SetBlendMode("ADD")
    card.shine:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -8)
    card.shine:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 8)
    card.shine:Hide()

    card.flash = card:CreateTexture(nil, "OVERLAY")
    card.flash:SetTexture(TEX .. "CardFlash")
    card.flash:SetTexCoord(0, 1, 0, UI.CARD_V)
    card.flash:SetBlendMode("ADD")
    card.flash:SetAllPoints(card)
    card.flash:SetAlpha(0)

    -- The face: everything printed on the card, hidden while it flips.
    local face = CreateFrame("Frame", nil, card)
    face:SetAllPoints(card)
    card.face = face

    card.ribbon = face:CreateTexture(nil, "ARTWORK")
    card.ribbon:SetTexture(TEX .. "Ribbon")
    card.ribbon:SetWidth(132)
    card.ribbon:SetHeight(33)
    card.ribbon:SetPoint("TOP", card, "TOP", 0, 5)
    card.rarity = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.rarity, 10, false, "OUTLINE")
    card.rarity:SetPoint("CENTER", card.ribbon, "CENTER", 0, 0)

    card.badge = face:CreateTexture(nil, "ARTWORK")
    card.badge:SetTexture(TEX .. "NumberBadge")
    card.badge:SetWidth(30)
    card.badge:SetHeight(30)
    card.badge:SetPoint("TOPLEFT", card, "TOPLEFT", -6, 6)
    card.number = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.number, 14, true)
    card.number:SetTextColor(1, 0.86, 0.45)
    card.number:SetPoint("CENTER", card.badge, "CENTER", 0, 0)
    card.number:SetText(index)

    card.icon = face:CreateTexture(nil, "ARTWORK")
    card.icon:SetWidth(58)
    card.icon:SetHeight(58)
    card.icon:SetPoint("TOP", card, "TOP", 0, -42)
    card.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    card.iconFrame = face:CreateTexture(nil, "OVERLAY")
    card.iconFrame:SetTexture(TEX .. "IconFrame")
    card.iconFrame:SetWidth(74)
    card.iconFrame:SetHeight(74)
    card.iconFrame:SetPoint("CENTER", card.icon, "CENTER", 0, 0)

    card.classIcon = face:CreateTexture(nil, "OVERLAY")
    card.classIcon:SetWidth(14)
    card.classIcon:SetHeight(14)
    card.kind = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.kind, 10, false)
    card.kind:SetPoint("TOP", card, "TOP", 7, -116)
    card.classIcon:SetPoint("RIGHT", card.kind, "LEFT", -3, 0)

    card.name = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.name, 15, false)
    card.name:SetShadowOffset(1, -1)
    card.name:SetWidth(CARD_W - 26)
    card.name:SetPoint("TOP", card, "TOP", 0, -134)

    card.divider = face:CreateTexture(nil, "ARTWORK")
    card.divider:SetTexture(TEX .. "Divider")
    card.divider:SetWidth(150)
    card.divider:SetHeight(10)
    card.divider:SetPoint("TOP", card, "TOP", 0, -172)

    card.value = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.value, 28, true)
    card.value:SetShadowOffset(1, -1)
    card.value:SetPoint("TOP", card, "TOP", 0, -184)

    card.line1 = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.line1, 12, false)
    card.line1:SetWidth(CARD_W - 28)
    card.line1:SetPoint("TOP", card, "TOP", 0, -183)

    card.line2 = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.line2, 11, false)
    card.line2:SetTextColor(0.80, 0.76, 0.68)
    card.line2:SetWidth(CARD_W - 28)
    card.line2:SetPoint("TOP", card.line1, "BOTTOM", 0, -4)

    -- What the spell does, as its tooltip says it.
    card.desc = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.desc, 10, false)
    card.desc:SetTextColor(1, 0.86, 0.45)
    card.desc:SetWidth(CARD_W - 30)
    card.desc:SetHeight(52)
    card.desc:SetJustifyV("TOP")
    card.desc:SetPoint("TOP", card.line2, "BOTTOM", 0, -7)

    card.skull = face:CreateTexture(nil, "OVERLAY")
    card.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    card.skull:SetWidth(16)
    card.skull:SetHeight(16)
    card.curse = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.curse, 12, false)
    card.curse:SetTextColor(1, 0.3, 0.25)
    card.curse:SetPoint("BOTTOM", card, "BOTTOM", 8, 40)
    card.skull:SetPoint("RIGHT", card.curse, "LEFT", -4, 0)

    card.footer = face:CreateFontString(nil, "OVERLAY")
    UI.Font(card.footer, 10, false)
    card.footer:SetTextColor(0.55, 0.52, 0.46)
    card.footer:SetPoint("BOTTOM", card, "BOTTOM", 0, 18)

    card:RegisterForClicks("LeftButtonUp")
    card:SetScript("OnClick", function() Choose(this.index) end)
    card:SetScript("OnEnter", function()
        this.hover = true
        if this.revealed then PlaySound("igMainMenuOptionCheckBoxOff") end
        CardTooltip(this)
    end)
    card:SetScript("OnLeave", function()
        this.hover = false
        GameTooltip:Hide()
    end)
    cards[index] = card
    return card
end

local function FillCard(card, option)
    local color = WC.RARITY[option.rarity] or WC.RARITY[0]
    card.name:SetText(option.name)
    card.name:SetTextColor(color.r, color.g, color.b)
    if option.rarity == 0 then card.name:SetTextColor(1, 0.95, 0.85) end
    card.rarity:SetText(strupper(color.name))
    card.ribbon:SetVertexColor(color.r * 0.55 + 0.1, color.g * 0.55 + 0.1, color.b * 0.55 + 0.1)
    if option.rarity == 0 then card.ribbon:SetVertexColor(0.45, 0.38, 0.28) end
    card.tint:SetVertexColor(color.r, color.g, color.b)
    card.tint:SetAlpha(option.rarity == 0 and 0.10 or 0.28)
    card.value:SetText("")
    card.line1:SetText("")
    card.line2:SetText("")
    card.curse:SetText("")
    card.skull:Hide()
    card.footer:SetText("Click or press " .. card.index)

    if option.kind == "a" or option.kind == "t" then
        card.icon:SetTexture(WC.SpellIcon(option.iconId))
        local class = WC.CLASS[option.classId]
        UI.ClassIcon(card.classIcon, option.classId)
        local owner = class and ("|cff" .. class.hex .. class.name .. "|r") or "|cffffd100Wild|r"
        local what = option.talent and "|cffc080ffTALENT|r  " or ""
        local new = "|cff40ff40NEW|r  "
        if option.cardKind == "e" then
            -- Short enough for the card's width; the description names the two cards.
            what = "|cffff8000EVOLUTION|r  "
            new = ""
            owner = "|cffccccccfuses 2 cards|r"
        elseif option.cardKind == "c" then
            owner = "|cffffd100Wild Card|r"
        elseif option.cardKind == "k" then
            -- Wild Cards: Classes: one of your class's brand-new spells.
            what = "|cffffd100CLASS SPELL|r  "
        elseif option.cardKind == "x" then
            what = "|cffff8000ULTIMATE|r  "
        elseif option.cardKind == "r" then
            owner = "|cffffd100Racial|r"
        end
        local of = (option.talent and option.maxRank > 0) and ("/" .. option.maxRank) or ""
        if option.rankFrom > 0 then
            card.kind:SetText(what .. "|cff40ff40RANK UP|r  " .. owner)
            card.line1:SetText("|cffaaaaaaRank " .. option.rankFrom .. of .. "|r  >  |cff40ff40Rank " .. option.rankTo .. of .. "|r")
        else
            card.kind:SetText(what .. new .. owner)
            card.line1:SetText("|cffffffffRank " .. option.rankTo .. of .. "|r")
        end
        card.line2:SetText(option.info)
        card.descSpell = option.spellId
        card.desc:SetText(UI.Shorten(UI.SpellDescription(option.spellId), 96) or "")
    else
        card.descSpell = nil
        card.desc:SetText("")
        card.icon:SetTexture(WC.STAT_ICON[option.statId] or WC.UNKNOWN_ICON)
        card.classIcon:Hide()
        card.kind:SetText(option.curseName ~= "" and "|cffff4040CURSED STAT CARD|r" or "|cffffd100STAT CARD|r")
        card.value:SetText("|cff40ff40+" .. option.value .. "%|r")
        local now = WC.statTotals[option.statId] or 0
        local after = now + (tonumber(option.value) or 0)
        card.line1:SetText("")
        card.line2:SetPoint("TOP", card.value, "BOTTOM", 0, -6)
        card.line2:SetText(option.name .. "  |cffaaaaaa" .. WC.Num(now) .. "%|r > |cff40ff40" .. WC.Num(after) .. "%|r")
        if option.curseName ~= "" then
            card.curse:SetText(option.curseValue .. "% " .. option.curseName)
            card.skull:Show()
        end
    end
    if option.kind ~= "s" then
        card.line2:SetPoint("TOP", card.line1, "BOTTOM", 0, -4)
    end
end

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

local function Close()
    frame:Hide()
end

local function Button(label, x, tooltip, onClick)
    local button = UI.Button(frame, label, 150, onClick, 26)
    button:SetPoint("CENTER", frame, "CENTER", x, -CARD_H / 2 - 44)
    button:SetScript("OnEnter", function()
        GameTooltip:SetOwner(this, "ANCHOR_TOP")
        GameTooltip:AddLine(tooltip, 1, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

frame.reroll = Button("Reroll", -240, "Deal a new set of cards.", function()
    if picking then return end
    banishing = false
    picking = true
    WC.Command("reroll")
end)
frame.banish = Button("Banish", -80, "Remove a card from your pool for good: it is never dealt again.", function()
    if picking then return end
    banishing = not banishing
    PlaySound(banishing and "igQuestLogOpen" or "igQuestLogClose")
    WC.UpdateOfferButtons()
end)
frame.skip = Button("Skip", 80, "Take gold instead of a card.", function()
    if picking then return end
    banishing = false
    picking = true
    WC.Command("skip")
end)
frame.later = Button("Later", 240, "Close this and keep the pick waiting (the card button above your portrait opens it again).", function()
    banishing = false
    wanted = false
    Close()
end)

function WC.UpdateOfferButtons()
    local s = WC.state
    frame.reroll:SetText("Reroll (" .. s.rerolls .. ")")
    if s.rerolls > 0 then frame.reroll:Enable() else frame.reroll:Disable() end
    frame.banish:SetText(banishing and "Cancel" or ("Banish (" .. s.banishes .. ")"))
    if offer.kind ~= "s" and (s.banishes > 0 or banishing) then frame.banish:Enable() else frame.banish:Disable() end
    frame.skip:SetText("Skip  " .. Money(offer.skipGold))
    local waiting = s.abilityPicks + s.statPicks + (s.otherPicks or 0) - 1
    frame.waiting:SetText(waiting > 0 and (waiting .. " more " .. (waiting == 1 and "pick" or "picks") .. " waiting after this") or "")
    if banishing then
        frame.hint:SetText("|cffff6060Click a card to banish it from your pool for good.|r")
    else
        frame.hint:SetText("Press 1-" .. getn(offer.options) .. " or click a card")
    end
end

-- ---------------------------------------------------------------------------
-- Showing and animating
-- ---------------------------------------------------------------------------

local function Layout()
    local count = getn(offer.options)
    local total = count * CARD_W + (count - 1) * CARD_GAP
    for index = 1, max(count, getn(cards)) do
        local card = cards[index] or (offer.options[index] and NewCard(index))
        if card then
            local option = offer.options[index]
            if option then
                card.x = -total / 2 + CARD_W / 2 + (index - 1) * (CARD_W + CARD_GAP)
                card.t = -(index - 1) * STAGGER
                card.hover, card.revealed, card.lift, card.pickT = false, false, 0, nil
                card.shineT, card.shineWait = nil, 0.6 + index * 0.35
                card.spin = 0
                FillCard(card, option)
                card.back:Show()
                card.front:Hide()
                card.tint:Hide()
                card.face:Hide()
                card.glow:SetAlpha(0)
                card.flash:SetAlpha(0)
                card.shine:Hide()
                card.rays:Hide()
                card:SetWidth(CARD_W)
                card:SetAlpha(0)
                card:Show()
                if option.kind ~= "s" then WC.MarkSeen(option.cardId) end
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
    if picking and GetTime() - pickedAt < NEXT_OFFER_DELAY then
        wanted = true   -- let the pick animation finish first
        return
    end
    wanted = false
    picking, pickedIndex = false, nil
    banishing = false
    revealSoundPlayed = false
    if offer.kind == "a" then
        frame.title:SetText("Level " .. UnitLevel("player"))
        frame.subtitle:SetText(WC.classRealm and "Choose a new spell for your class" or "Choose an ability card")
    elseif offer.kind == "t" then
        frame.title:SetText("Talent")
        frame.subtitle:SetText(WC.classRealm and "Choose a talent from your class's trees" or "Choose a talent from any class's trees")
    elseif offer.kind == "u" then
        frame.title:SetText("Ultimate!")
        frame.subtitle:SetText("Level " .. UnitLevel("player") .. (WC.classRealm and ": choose your class's ultimate or a top talent" or ": choose one of the most powerful cards"))
    elseif offer.kind == "m" then
        frame.title:SetText("Team Card")
        frame.subtitle:SetText("A party member levelled up: choose a card")
    elseif offer.kind == "c" or offer.kind == "r" or offer.kind == "e" then
        local tier = ({ c = "Common", r = "|cff4080ffRare|r", e = "|cffa335eeEpic|r" })[offer.kind]
        frame.title:SetText("Sealed Card Pack")
        frame.subtitle:SetText(tier .. " pack: choose a card")
    else
        frame.title:SetText("Stat Card")
        frame.subtitle:SetText("Choose a permanent upgrade")
    end
    Layout()
    WC.UpdateOfferButtons()
    if not frame:IsShown() then
        frame.shownAt = GetTime()
        PlaySound("igSpellBookOpen")
    else
        frame.shownAt = GetTime() - INPUT_GRACE + 0.25
    end
    frame:Show()
end

local function Place(card, scale, yOffset)
    card:SetScale(scale)
    card:ClearAllPoints()
    card:SetPoint("CENTER", frame, "CENTER", card.x / scale, (14 + yOffset) / scale)
end

local function Reveal(card, option)
    card.revealed = true
    card.back:Hide()
    card.front:Show()
    card.tint:Show()
    if option.rarity >= 3 then card.rays:Show() end
    if option.rarity >= 1 then card.flash:SetAlpha(0.7) end
end

local function AnimateCard(card, option, elapsed)
    card.t = card.t + elapsed
    local t = card.t
    if t < 0 then
        card:SetAlpha(0)
        return
    end
    local r, g, b, glowAlpha = GlowColor(card)
    card.glow:SetVertexColor(r, g, b)

    if t < LAND then
        local e = EaseBack(t / LAND)
        card:SetAlpha(min(1, t / (LAND * 0.6)))
        Place(card, 0.82 + 0.18 * e, 46 * (1 - e))
        card.glow:SetAlpha(0)
        return
    end
    local tFlip = t - LAND
    if tFlip < CLOSE then
        card:SetAlpha(1)
        Place(card, 1, 0)
        card:SetWidth(max(2, CARD_W * math.cos(tFlip / CLOSE * math.pi / 2)))
        return
    end
    if not card.revealed then
        Reveal(card, option)
        PlaySoundFile("Sound\\Interface\\iAbilitiesTurnPageA.wav")
    end
    tFlip = tFlip - CLOSE
    if tFlip < OPEN then
        card:SetWidth(max(2, CARD_W * math.sin(tFlip / OPEN * math.pi / 2)))
        card.glow:SetAlpha(glowAlpha * tFlip / OPEN)
        return
    end
    card:SetWidth(CARD_W)
    tFlip = tFlip - OPEN
    if tFlip < FACE then
        card.face:Show()
        card.face:SetAlpha(tFlip / FACE)
    else
        card.face:SetAlpha(1)
        card.face:Show()
    end

    -- The description, once the client has it.
    if card.descSpell and card.desc:GetText() == "" then
        card.descWait = (card.descWait or 0) - elapsed
        if card.descWait <= 0 then
            card.descWait = 0.3
            card.desc:SetText(UI.Shorten(UI.SpellDescription(card.descSpell), 96) or "")
        end
    end

    -- Idle: hover lift, glow pulse, flash fade, shine and rays.
    local liftTo = card.hover and 12 or 0
    card.lift = card.lift + (liftTo - card.lift) * min(1, elapsed * 14)
    local pulse = option.rarity >= 2 and (0.85 + 0.15 * math.sin(GetTime() * 3 + card.index)) or 1
    card.glow:SetAlpha(glowAlpha * pulse)

    if card.pickT then
        card.pickT = card.pickT + elapsed
        local p = min(1, card.pickT / 0.35)
        card.flash:SetAlpha(1 - p)
        Place(card, 1 + 0.06 * Ease(p), card.lift + 8 * p)
    else
        card.flash:SetAlpha(max(0, card.flash:GetAlpha() - elapsed * 2.5))
        local dim = pickedIndex and pickedIndex ~= card.index
        if dim then
            card:SetAlpha(max(0.25, card:GetAlpha() - elapsed * 4))
            Place(card, 1, card.lift - 10)
        else
            Place(card, 1, card.lift)
        end
    end

    if option.rarity >= 1 then
        if card.shineT then
            card.shineT = card.shineT + elapsed
            local p = card.shineT / 0.7
            if p >= 1 then
                card.shineT = nil
                card.shine:Hide()
                card.shineWait = option.rarity >= 2 and 2.2 or 4
            else
                local u = 0.5 * (1 - p)
                card.shine:SetTexCoord(u, u + 0.5, 0.12, 0.88)
                card.shine:SetAlpha(0.55 * math.sin(p * math.pi))
                card.shine:Show()
            end
        else
            card.shineWait = card.shineWait - elapsed
            if card.shineWait <= 0 then card.shineT = 0 end
        end
    end

    if option.rarity >= 3 then
        card.spin = card.spin + elapsed * 0.25
        local c, s = math.cos(card.spin), math.sin(card.spin)
        -- Rotate the ray sheet about its centre (the 8-number SetTexCoord).
        local function corner(x, y) return 0.5 + (x * c - y * s), 0.5 + (x * s + y * c) end
        local ulx, uly = corner(-0.5, -0.5)
        local llx, lly = corner(-0.5, 0.5)
        local urx, ury = corner(0.5, -0.5)
        local lrx, lry = corner(0.5, 0.5)
        card.rays:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
        local rc = WC.RARITY[3]
        card.rays:SetVertexColor(rc.r, rc.g, rc.b)
        card.rays:SetAlpha(0.55 + 0.2 * math.sin(GetTime() * 2))
    end
end

frame:SetScript("OnUpdate", function()
    local elapsed = arg1
    local allRevealed, best = true, 0
    for index = 1, getn(offer.options) do
        local card, option = cards[index], offer.options[index]
        if card and option then
            AnimateCard(card, option, elapsed)
            if not card.revealed then allRevealed = false end
            best = max(best, option.rarity)
        end
    end
    if allRevealed and not revealSoundPlayed and getn(offer.options) > 0 then
        revealSoundPlayed = true
        PlaySound(RARITY_SOUND[best] or "igQuestListOpen")
    end
    if wanted and picking and GetTime() - pickedAt >= NEXT_OFFER_DELAY then
        Show()
    end
end)

frame:SetScript("OnKeyDown", function()
    local key = arg1
    if key == "ESCAPE" then
        if banishing then
            banishing = false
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
    if f[3] == "a" or f[3] == "t" then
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
        option.maxRank = tonumber(f[15]) or 0
        option.talent = f[3] == "t"
        option.cardKind = f[16] or "a"      -- a ability, c Wild Card, e evolution, r racial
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
    Show()
end)

WC.On("closed", function()
    offer = { kind = nil, options = {}, skipGold = 0 }
    picking, pickedIndex = false, nil
    banishing = false
    wanted = false
    -- Let the chosen card's flash play before the screen goes.
    if frame:IsShown() and GetTime() - pickedAt < NEXT_OFFER_DELAY then
        frame.closeAt = pickedAt + NEXT_OFFER_DELAY
    else
        Close()
    end
end)

local closer = CreateFrame("Frame")
closer:SetScript("OnUpdate", function()
    if frame.closeAt and GetTime() >= frame.closeAt then
        frame.closeAt = nil
        if getn(offer.options) == 0 then Close() end
    end
end)

WC.On("err", function()
    picking, pickedIndex = false, nil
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
