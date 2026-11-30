-- Wild Cards: the Card Vendor.
--
-- A Card Vendor stands beside the Card Reader in every capital's inn. Talking
-- to one opens this window: Common, Rare and Epic Sealed Card Packs at prices
-- for your level (WC~vendor~<common>~<rare>~<epic>). Buying sends
-- `.wc buy <1-3>`; the pack goes into your bags, and opening it deals four
-- ability cards, at least one of the pack's rarity. Packs can be traded and
-- mailed.

local UI = WC.UI

local PACKS = {
    { name = "Common Pack", color = { 0.85, 0.85, 0.85 }, hex = "ffffff",
      text = "Four ability cards." },
    { name = "Rare Pack", color = { 0.25, 0.55, 1.0 }, hex = "4080ff",
      text = "Four ability cards, at least one of them Rare." },
    { name = "Epic Pack", color = { 0.70, 0.30, 1.0 }, hex = "a335ee",
      text = "Four ability cards, at least one of them Epic." },
}

local CARD_W, CARD_H = 120, 183

local window = UI.Window("WildCardsVendorFrame", 470, 380, "Card Vendor")
local intro = UI.Label(window.content, "Sealed Card Packs. Open one from your bags to be dealt its cards. Packs can be traded and mailed to friends.",
    "GameFontHighlightSmall")
intro:SetPoint("TOPLEFT", window.content, "TOPLEFT", 4, -4)
intro:SetWidth(418)

local slots = {}
for index, pack in ipairs(PACKS) do
    local slot = CreateFrame("Frame", nil, window.content)
    slot:SetWidth(CARD_W)
    slot:SetHeight(CARD_H + 74)
    slot:SetPoint("TOPLEFT", window.content, "TOPLEFT", 12 + (index - 1) * (CARD_W + 18), -38)

    slot.glow = slot:CreateTexture(nil, "BACKGROUND")
    slot.glow:SetTexture(UI.TEX .. "CardGlow")
    slot.glow:SetWidth(CARD_W / 0.7)
    slot.glow:SetHeight(CARD_H / 0.7)
    slot.glow:SetPoint("CENTER", slot, "TOP", 0, -CARD_H / 2)
    slot.glow:SetVertexColor(pack.color[1], pack.color[2], pack.color[3])
    slot.glow:SetAlpha(index == 1 and 0.25 or 0.6)
    slot.glow:SetBlendMode("ADD")

    slot.card = slot:CreateTexture(nil, "ARTWORK")
    slot.card:SetTexture(UI.TEX .. "CardBack")
    slot.card:SetTexCoord(0, 1, 0, UI.CARD_V)
    slot.card:SetWidth(CARD_W)
    slot.card:SetHeight(CARD_H)
    slot.card:SetPoint("TOP", slot, "TOP", 0, 0)

    slot.name = slot:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    UI.Font(slot.name, 14, true)
    slot.name:SetPoint("TOP", slot.card, "BOTTOM", 0, -6)
    slot.name:SetText("|cff" .. pack.hex .. pack.name .. "|r")

    slot.text = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    slot.text:SetPoint("TOP", slot.name, "BOTTOM", 0, -3)
    slot.text:SetWidth(CARD_W + 10)
    slot.text:SetText(pack.text)

    local tier = index      -- a local per pack: the loop variable isn't kept for the click
    slot.buy = UI.Button(slot, "Buy", CARD_W - 10, function() WC.Command("buy " .. tier) end, 22)
    slot.buy:SetPoint("BOTTOM", slot, "BOTTOM", 0, -6)
    slots[index] = slot
end

local function SetPrices(prices)
    for index, slot in ipairs(slots) do
        local price = prices[index] or 0
        slot.buy:SetText("Buy  " .. WC.MoneyText(price))
        if GetMoney() >= price then slot.buy:Enable() else slot.buy:Disable() end
    end
end

local prices = {}
WC.On("vendor", function(f)
    prices = { tonumber(f[2]) or 0, tonumber(f[3]) or 0, tonumber(f[4]) or 0 }
    SetPrices(prices)
    window:Status("")
    window:Show()
end)

WC.On("bought", function(f)
    PlaySound("LOOTWINDOWCOINSOUND")
    window:Status("Bought a " .. (f[2] or "") .. " Sealed Card Pack. Right-click it in your bags to open it.", 0.4, 1, 0.4)
    SetPrices(prices)
end)

local watch = CreateFrame("Frame")
watch:RegisterEvent("GOSSIP_SHOW")
watch:RegisterEvent("PLAYER_MONEY")
watch:SetScript("OnEvent", function()
    if event == "GOSSIP_SHOW" and UnitName("npc") == "Card Vendor" then
        if GossipFrame then HideUIPanel(GossipFrame) end
        WC.Command("vendor")
    elseif event == "PLAYER_MONEY" and window:IsShown() then
        SetPrices(prices)
    end
end)

window:SetScript("OnHide", function()
    PlaySound("igCharacterInfoClose")
    if CloseGossip then CloseGossip() end
end)
