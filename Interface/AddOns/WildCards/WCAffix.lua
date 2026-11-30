-- Wild Cards: monster affixes.
--
-- About 1 in 8 monsters out in the world has an affix (Molten, Vampiric,
-- Swift, Shielded, Frenzied or Armored). Each affix is an aura on the monster,
-- so its buff icon and tooltip say what it does; this writes the affix names,
-- in their colours, above the target's name.

local AFFIX_COLOR = {
    Molten   = "ff6a1f",
    Vampiric = "c060ff",
    Swift    = "50ff90",
    Shielded = "50b0ff",
    Frenzied = "ff3a3a",
    Armored  = "d0d0d0",
}

local scan = CreateFrame("GameTooltip", "WildCardsAffixTooltip", UIParent, "GameTooltipTemplate")

local label = TargetFrame:CreateFontString("WildCardsAffixLabel", "OVERLAY", "GameFontNormalSmall")
label:SetPoint("BOTTOM", TargetName, "TOP", 0, 4)
label:SetText("")

local function BuffName(index)
    scan:SetOwner(UIParent, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetUnitBuff("target", index)
    local line = getglobal("WildCardsAffixTooltipTextLeft1")
    local name = line and line:GetText()
    scan:Hide()
    return name
end

local function Update()
    local names = {}
    if UnitExists("target") and not UnitIsPlayer("target") then
        for index = 1, 16 do
            if not UnitBuff("target", index) then
                break
            end
            local name = BuffName(index)
            if name and AFFIX_COLOR[name] then
                tinsert(names, "|cff" .. AFFIX_COLOR[name] .. name .. "|r")
            end
        end
    end
    local text = ""
    for i, name in ipairs(names) do
        text = text .. (i > 1 and "  " or "") .. name
    end
    label:SetText(text)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UNIT_AURA")
events:SetScript("OnEvent", function()
    if event == "UNIT_AURA" and arg1 ~= "target" then
        return
    end
    Update()
end)
WC.UpdateAffixes = Update
